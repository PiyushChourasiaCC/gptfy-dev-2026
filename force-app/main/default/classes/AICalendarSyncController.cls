/**
 * CalendarSyncController
 * Apex controller for calendar sync LWC functionality
 *
 * Provides methods for:
 * - Fetching calendar events from Microsoft Graph
 * - Importing events into Salesforce
 * - Checking which events are already imported
 */
public with sharing class AICalendarSyncController {

    /**
     * Response wrapper for calendar events
     */
    public class CalendarEventsResponse {
        @AuraEnabled public List<AIMicrosoftCalendarService.CalendarEvent> events;
        @AuraEnabled public Map<String, Id> importedEvents;
        @AuraEnabled public Map<String, ImportedEventInfo> importedEventDetails;
        @AuraEnabled public String error;
        @AuraEnabled public Boolean isCalendarAccessible;

        public CalendarEventsResponse() {
            this.events = new List<AIMicrosoftCalendarService.CalendarEvent>();
            this.importedEvents = new Map<String, Id>();
            this.importedEventDetails = new Map<String, ImportedEventInfo>();
            this.isCalendarAccessible = false;
        }
    }

    /**
     * Details about an imported event including associations
     */
    public class ImportedEventInfo {
        @AuraEnabled public Id eventId;
        @AuraEnabled public Id whoId;
        @AuraEnabled public String whoName;
        @AuraEnabled public String whoType;
        @AuraEnabled public Id whatId;
        @AuraEnabled public String whatName;
        @AuraEnabled public String whatType;
    }

    /**
     * Get calendar events for a date range
     * @param startDate Start of date range (ISO string)
     * @param endDate End of date range (ISO string)
     * @param maxResults Maximum events to return
     * @param provider 'GOOGLE_CALENDAR' or 'MICROSOFT_GRAPH' (optional, defaults to MICROSOFT_GRAPH)
     * @return CalendarEventsResponse with events and import status
     */
    /**
     * Get calendar events for a date range
     * @param startDate Start of date range (ISO string)
     * @param endDate End of date range (ISO string)
     * @param maxResults Maximum events to return
     * @param provider 'GOOGLE_CALENDAR' or 'MICROSOFT_GRAPH' (optional, defaults to MICROSOFT_GRAPH)
     * @param searchTerm Optional search term
     * @return CalendarEventsResponse with events and import status
     */
    @AuraEnabled(cacheable=false)
    public static CalendarEventsResponse getCalendarEvents(
        String startDate,
        String endDate,
        Integer maxResults,
        String provider,
        String searchTerm
    ) {
        CalendarEventsResponse response = new CalendarEventsResponse();

        // Default to Microsoft Graph if not specified
        if (String.isBlank(provider)) {
            provider = 'MICROSOFT_GRAPH';
        }

        try {
            // Parse dates
            DateTime startDt = parseISODateTime(startDate);
            DateTime endDt = parseISODateTime(endDate);

            if (startDt == null || endDt == null) {
                response.error = 'Invalid date range provided';
                return response;
            }

            // Check calendar access based on provider
            if (provider == 'GOOGLE_CALENDAR') {
                response.isCalendarAccessible = AIGoogleCalendarService.isCalendarAccessible();
            } else {
                response.isCalendarAccessible = AIMicrosoftCalendarService.isCalendarAccessible();
            }

            if (!response.isCalendarAccessible) {
                response.error = provider == 'GOOGLE_CALENDAR'
                    ? 'Google Calendar access not available. Please ensure calendar.readonly scope is granted.'
                    : 'Outlook Calendar access not available. Please ensure Calendars.Read permission is granted.';
                return response;
            }

            // Fetch events based on provider
            List<AIMicrosoftCalendarService.CalendarEvent> events;
            if (provider == 'GOOGLE_CALENDAR') {
                events = AIGoogleCalendarService.getEvents(startDt, endDt, maxResults, searchTerm);
            } else {
                events = AIMicrosoftCalendarService.getEvents(startDt, endDt, maxResults, searchTerm);
            }

            response.events = events;

            // Check which events are already imported
            Set<String> calendarIds = new Set<String>();
            for (AIMicrosoftCalendarService.CalendarEvent evt : events) {
                if (String.isNotBlank(evt.iCalUID)) {
                    calendarIds.add(evt.iCalUID);
                }
            }

            if (!calendarIds.isEmpty()) {
                response.importedEvents = AICalendarEventCreator.getImportedEventsMap(calendarIds);

                // Get detailed info including associations
                response.importedEventDetails = getImportedEventDetails(calendarIds);

                // Mark events as imported and add association info
                for (AIMicrosoftCalendarService.CalendarEvent evt : response.events) {
                    evt.isImported = response.importedEvents.containsKey(evt.iCalUID);
                    if (evt.isImported && response.importedEventDetails.containsKey(evt.iCalUID)) {
                        ImportedEventInfo info = response.importedEventDetails.get(evt.iCalUID);
                        evt.linkedRecordId = info.whoId != null ? info.whoId : info.whatId;
                        evt.linkedRecordName = info.whoName != null ? info.whoName : info.whatName;
                        evt.linkedRecordType = info.whoType != null ? info.whoType : info.whatType;
                    }
                }
            }

        } catch (Exception e) {
            response.error = 'Error fetching calendar events: ' + e.getMessage();
            System.debug('AICalendarSyncController.getCalendarEvents error: ' + e.getMessage() + '\n' + e.getStackTraceString());
        }

        return response;
    }

    /**
     * Get calendar events for common date ranges
     * @param rangeType 'thisWeek', 'nextWeek', 'thisMonth', 'next30Days'
     * @param provider 'GOOGLE_CALENDAR' or 'MICROSOFT_GRAPH'
     * @return CalendarEventsResponse with events
     */
    /**
     * Get calendar events for common date ranges
     * @param rangeType 'thisWeek', 'nextWeek', 'thisMonth', 'next30Days'
     * @param provider 'GOOGLE_CALENDAR' or 'MICROSOFT_GRAPH'
     * @param searchTerm Optional search term
     * @return CalendarEventsResponse with events
     */
    @AuraEnabled(cacheable=false)
    public static CalendarEventsResponse getCalendarEventsByRange(String rangeType, String provider, String searchTerm) {
        DateTime startDt;
        DateTime endDt;

        Date today = Date.today();

        switch on rangeType {
            when 'thisWeek' {
                // Start of current week (Monday) to end of week (Sunday)
                startDt = DateTime.newInstance(today.toStartOfWeek(), Time.newInstance(0, 0, 0, 0));
                endDt = startDt.addDays(7);
            }
            when 'nextWeek' {
                Date nextWeekStart = today.toStartOfWeek().addDays(7);
                startDt = DateTime.newInstance(nextWeekStart, Time.newInstance(0, 0, 0, 0));
                endDt = startDt.addDays(7);
            }
            when 'thisMonth' {
                startDt = DateTime.newInstance(today.toStartOfMonth(), Time.newInstance(0, 0, 0, 0));
                endDt = DateTime.newInstance(today.addMonths(1).toStartOfMonth(), Time.newInstance(0, 0, 0, 0));
            }
            when 'next30Days' {
                startDt = DateTime.now();
                endDt = startDt.addDays(30);
            }
            when 'past7Days' {
                endDt = DateTime.now();
                startDt = endDt.addDays(-7);
            }
            when else {
                // Default to this week
                startDt = DateTime.newInstance(today.toStartOfWeek(), Time.newInstance(0, 0, 0, 0));
                endDt = startDt.addDays(7);
            }
        }

        return getCalendarEvents(
            startDt.formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\''),
            endDt.formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\''),
            50,
            provider,
            searchTerm
        );
    }

    /**
     * Import selected calendar events
     * @param eventIds List of calendar event IDs to import
     * @param provider 'GOOGLE_CALENDAR' or 'MICROSOFT_GRAPH' (optional, defaults to MICROSOFT_GRAPH)
     * @return ImportResult with success/failure details
     */
    @AuraEnabled
    public static AICalendarEventCreator.ImportResult importCalendarEvents(List<String> eventIds, String provider) {
        AICalendarEventCreator.ImportResult result = new AICalendarEventCreator.ImportResult();

        if (eventIds == null || eventIds.isEmpty()) {
            result.errors.add('No events selected for import');
            return result;
        }

        // Default to Microsoft Graph if not specified
        if (String.isBlank(provider)) {
            provider = 'MICROSOFT_GRAPH';
        }

        try {
            // Fetch full event details for each ID based on provider
            List<AIMicrosoftCalendarService.CalendarEvent> events = new List<AIMicrosoftCalendarService.CalendarEvent>();

            for (String eventId : eventIds) {
                try {
                    AIMicrosoftCalendarService.CalendarEvent evt;
                    if (provider == 'GOOGLE_CALENDAR') {
                        evt = AIGoogleCalendarService.getEvent(eventId);
                    } else {
                        evt = AIMicrosoftCalendarService.getEvent(eventId);
                    }
                    if (evt != null) {
                        events.add(evt);
                    }
                } catch (Exception e) {
                    result.errors.add('Failed to fetch event ' + eventId + ': ' + e.getMessage());
                }
            }

            // Import the events
            if (!events.isEmpty()) {
                AICalendarEventCreator.ImportResult importResult =
                    AICalendarEventCreator.importEvents(events, provider);

                result.successCount = importResult.successCount;
                result.failedCount = importResult.failedCount;
                result.duplicateCount = importResult.duplicateCount;
                result.matchedCount = importResult.matchedCount;
                result.eventIds = importResult.eventIds;
                result.matchedEvents = importResult.matchedEvents;
                result.errors.addAll(importResult.errors);
            }

        } catch (Exception e) {
            result.errors.add('Error importing events: ' + e.getMessage());
            System.debug('AICalendarSyncController.importCalendarEvents error: ' + e.getMessage());
        }

        return result;
    }

    /**
     * Import a single calendar event
     * @param eventId The calendar event ID to import
     * @return The created Salesforce Event Id
     */
    @AuraEnabled
    public static Id importSingleEvent(String eventId) {
        try {
            AIMicrosoftCalendarService.CalendarEvent calEvent =
                AIMicrosoftCalendarService.getEvent(eventId);

            if (calEvent != null) {
                return AICalendarEventCreator.importSingleEvent(calEvent, 'MICROSOFT_GRAPH');
            }

            return null;
        } catch (Exception e) {
            throw new AuraHandledException('Failed to import event: ' + e.getMessage());
        }
    }

    /**
     * Check if calendar sync is available for current user
     * @param provider Optional provider to check ('GOOGLE_CALENDAR' or 'MICROSOFT_GRAPH'). If null, auto-detects.
     * @return Map with access status and any error message
     */
    @AuraEnabled(cacheable=false)
    public static Map<String, Object> checkCalendarAccess(String provider) {
        Map<String, Object> result = new Map<String, Object>();

        try {
            // If no provider specified, try to auto-detect
            if (String.isBlank(provider)) {
                // Try Microsoft first, then Google
                if (AIMicrosoftCalendarService.isCalendarAccessible()) {
                    provider = 'MICROSOFT_GRAPH';
                } else if (AIGoogleCalendarService.isCalendarAccessible()) {
                    provider = 'GOOGLE_CALENDAR';
                }
            }

            Boolean isAccessible = false;
            Map<String, String> calendarInfo = new Map<String, String>();

            if (provider == 'GOOGLE_CALENDAR') {
                isAccessible = AIGoogleCalendarService.isCalendarAccessible();
                if (isAccessible) {
                    calendarInfo = AIGoogleCalendarService.getCalendarInfo();
                }
            } else if (provider == 'MICROSOFT_GRAPH') {
                isAccessible = AIMicrosoftCalendarService.isCalendarAccessible();
                if (isAccessible) {
                    calendarInfo = AIMicrosoftCalendarService.getCalendarInfo();
                }
            }

            result.put('isAccessible', isAccessible);
            result.put('provider', provider);

            if (isAccessible) {
                result.put('calendarName', calendarInfo.get('name'));
                result.put('ownerEmail', calendarInfo.get('ownerEmail'));
            } else {
                String errorMsg = provider == 'GOOGLE_CALENDAR'
                    ? 'Google Calendar access not available. Please ensure calendar.readonly scope is granted.'
                    : 'Outlook Calendar access not available. Please ensure Calendars.Read permission is granted.';
                result.put('error', errorMsg);
            }
        } catch (Exception e) {
            result.put('isAccessible', false);
            result.put('error', 'Error checking calendar access: ' + e.getMessage());
        }

        return result;
    }

    /**
     * Get calendar info for display
     * @return Map with calendar details
     */
    @AuraEnabled(cacheable=true)
    public static Map<String, String> getCalendarInfo() {
        try {
            return AIMicrosoftCalendarService.getCalendarInfo();
        } catch (Exception e) {
            throw new AuraHandledException('Failed to get calendar info: ' + e.getMessage());
        }
    }

    /**
     * Get detailed info for imported events including associations
     */
    private static Map<String, ImportedEventInfo> getImportedEventDetails(Set<String> calendarIds) {
        Map<String, ImportedEventInfo> details = new Map<String, ImportedEventInfo>();

        if (calendarIds == null || calendarIds.isEmpty()) {
            return details;
        }

        try {
            // Removed USER_MODE for namespace compatibility - OwnerId filter ensures proper scoping
            List<Event> events = [
                SELECT Id, Calendar_Event_Id__c, WhoId, Who.Name, WhatId, What.Name
                FROM Event
                WHERE Calendar_Event_Id__c IN :calendarIds
                AND OwnerId = :UserInfo.getUserId()
            ];

            for (Event evt : events) {
                ImportedEventInfo info = new ImportedEventInfo();
                info.eventId = evt.Id;

                if (evt.WhoId != null) {
                    info.whoId = evt.WhoId;
                    info.whoName = evt.Who.Name;
                    // Determine type from ID prefix
                    String prefix = String.valueOf(evt.WhoId).substring(0, 3);
                    info.whoType = prefix == '003' ? 'Contact' : 'Lead';
                }

                if (evt.WhatId != null) {
                    info.whatId = evt.WhatId;
                    info.whatName = evt.What.Name;
                    String prefix = String.valueOf(evt.WhatId).substring(0, 3);
                    if (prefix == '001') {
                        info.whatType = 'Account';
                    } else if (prefix == '006') {
                        info.whatType = 'Opportunity';
                    } else {
                        info.whatType = 'Record';
                    }
                }

                details.put(evt.Calendar_Event_Id__c, info);
            }
        } catch (Exception e) {
            System.debug('Error getting imported event details: ' + e.getMessage());
        }

        return details;
    }

    /**
     * Parse ISO 8601 datetime string
     */
    private static DateTime parseISODateTime(String isoString) {
        if (String.isBlank(isoString)) {
            return null;
        }

        try {
            // Handle various ISO formats
            String normalized = isoString
                .replace('T', ' ')
                .replace('Z', '')
                .substringBefore('.');

            // If it's just a date, add time
            if (!normalized.contains(' ')) {
                normalized += ' 00:00:00';
            }

            return DateTime.valueOfGmt(normalized);
        } catch (Exception e) {
            System.debug('Failed to parse datetime: ' + isoString);
            return null;
        }
    }
    
    /**
     * Get the total count of imported calendar events for the CURRENT USER
     * Only counts events imported through this app (manual import, scheduler, or Run Now)
     * Excludes manually created events or pre-existing events in the org
     * @return Total count of imported Event records for current user
     */
    @AuraEnabled(cacheable=false)
    public static Integer getTotalImportedEventCount() {
        Integer totalCount = 0;
        Id currentUserId = UserInfo.getUserId();
        
        // Count Event records imported through this app by current user
        // Calendar_Import_Date__c is set only when events are imported through this app
        Map<String, Schema.SObjectField> eventFields = Schema.SObjectType.Event.fields.getMap();
        if (eventFields.containsKey('calendar_import_date__c')) {
            totalCount = [
                SELECT COUNT()
                FROM Event
                WHERE Calendar_Import_Date__c != null
                AND OwnerId = :currentUserId
            ];
        }
        
        return totalCount;
    }
}