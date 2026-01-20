/**
 * CalendarSyncService - Service for automated calendar sync
 *
 * Handles:
 * - Fetching calendar events from Microsoft Graph OR Google Calendar
 * - Auto-detecting which provider the user has configured
 * - Importing events into Salesforce Event records
 * - Running as a specific user context for OAuth credentials
 * - Creating sync logs for visibility
 *
 * Called by AIUserSyncQueueable during scheduled sync runs.
 */
public with sharing class AICalendarSyncService {

    /**
     * NEW: Entry point for workspace-based sync (with access token).
     * Used by AIWorkspaceSyncQueueable when syncing via stored refresh tokens.
     * Does NOT rely on Named Credentials or user context.
     * 
     * @param userId The user whose calendar should be synced
     * @param provider 'Outlook' or 'Gmail' (from AI_Workspace_User__c.Provider__c)
     * @param accessToken Fresh access token from OAuth refresh
     */
    public static void syncUserCalendarWithToken(Id userId, String provider, String accessToken) {
        DateTime startTime = DateTime.now();
        AI_Email_Sync_Settings__mdt settings = AI_Email_Sync_Settings__mdt.getInstance('Default');
        
        if (settings == null || !settings.Calendar_Sync_Enabled__c) {
            System.debug('Calendar sync is disabled');
            return;
        }
        
        SyncResult result = new SyncResult();
        result.userId = userId;
        result.syncType = 'Scheduled';
        result.providerType = provider == 'Outlook' ? 'MICROSOFT_GRAPH' : 'GOOGLE_CALENDAR';
        
        try {
            // Calculate date range from settings
            Integer lookbackDays = settings.Calendar_Lookback_Days__c != null ?
                (Integer) settings.Calendar_Lookback_Days__c : 7;
            Integer lookaheadDays = settings.Calendar_Lookahead_Days__c != null ?
                (Integer) settings.Calendar_Lookahead_Days__c : 30;
            Integer maxEvents = settings.Max_Calendar_Events_Per_User__c != null ?
                (Integer) settings.Max_Calendar_Events_Per_User__c : 50;
            
            DateTime startDate = DateTime.now().addDays(-lookbackDays);
            DateTime endDate = DateTime.now().addDays(lookaheadDays);
            
            System.debug('Fetching calendar events for user ' + userId + ' using token-based auth');
            System.debug('Date range: ' + startDate + ' to ' + endDate);
            
            // Fetch events using token-based fetch service
            List<Map<String, Object>> rawEvents;
            if (provider == 'Outlook') {
                rawEvents = AIOutlookFetchService.fetchCalendarEvents(accessToken, startDate, endDate, maxEvents);
            } else {
                rawEvents = AIGmailFetchService.fetchCalendarEvents(accessToken, startDate, endDate, maxEvents);
            }
            
            result.eventsFetched = rawEvents != null ? rawEvents.size() : 0;
            System.debug('Fetched ' + result.eventsFetched + ' events');
            
            if (rawEvents == null || rawEvents.isEmpty()) {
                result.status = 'Success';
                result.eventsImported = 0;
                createSyncLog(result, startTime);
                return;
            }
            
            // Convert raw events to CalendarEvent objects
            List<AIMicrosoftCalendarService.CalendarEvent> events = convertToCalendarEvents(rawEvents, provider, result.providerType);
            
            // Filter out already imported events
            Set<String> calendarIds = new Set<String>();
            for (AIMicrosoftCalendarService.CalendarEvent evt : events) {
                if (String.isNotBlank(evt.iCalUID)) {
                    calendarIds.add(evt.iCalUID);
                }
            }
            
            Map<String, Id> alreadyImported = AICalendarEventCreator.getImportedEventsMap(calendarIds);
            
            List<AIMicrosoftCalendarService.CalendarEvent> newEvents = new List<AIMicrosoftCalendarService.CalendarEvent>();
            for (AIMicrosoftCalendarService.CalendarEvent evt : events) {
                if (!alreadyImported.containsKey(evt.iCalUID)) {
                    newEvents.add(evt);
                }
            }
            
            result.eventsDuplicate = events.size() - newEvents.size();
            System.debug('New events to import: ' + newEvents.size() + ' (skipped ' + result.eventsDuplicate + ' duplicates)');
            
            if (newEvents.isEmpty()) {
                result.status = 'Success';
                result.eventsImported = 0;
                createSyncLog(result, startTime);
                return;
            }
            
            // Import the new events
            AICalendarEventCreator.ImportResult importResult =
                AICalendarEventCreator.importEvents(newEvents, result.providerType);
            
            result.eventsImported = importResult.successCount;
            result.eventsMatched = importResult.matchedCount;
            result.eventsFailed = importResult.failedCount;
            result.status = importResult.errors.isEmpty() ? 'Success' : 'Partial';
            
            if (!importResult.errors.isEmpty()) {
                result.errorMessage = String.join(importResult.errors, '; ');
            }
            
            System.debug('Calendar sync complete: ' + result.eventsImported + ' imported, ' +
                result.eventsMatched + ' matched to CRM records');
            
        } catch (Exception e) {
            result.status = 'Failed';
            result.errorMessage = e.getMessage();
            System.debug(LoggingLevel.ERROR, 'Calendar sync error: ' + e.getMessage() + '\n' + e.getStackTraceString());
        }
        
        createSyncLog(result, startTime);
    }
    
    /**
     * Convert raw event maps to CalendarEvent objects
     * @param rawEvents List of event data maps from fetch service
     * @param provider 'Outlook' or 'Gmail'
     * @param providerType 'MICROSOFT_GRAPH' or 'GOOGLE_CALENDAR'
     * @return List of CalendarEvent objects
     */
    private static List<AIMicrosoftCalendarService.CalendarEvent> convertToCalendarEvents(
        List<Map<String, Object>> rawEvents, 
        String provider,
        String providerType
    ) {
        List<AIMicrosoftCalendarService.CalendarEvent> events = new List<AIMicrosoftCalendarService.CalendarEvent>();
        
        for (Map<String, Object> eventMap : rawEvents) {
            try {
                AIMicrosoftCalendarService.CalendarEvent evt = new AIMicrosoftCalendarService.CalendarEvent();
                
                if (provider == 'Outlook') {
                    // Microsoft Graph format
                    evt.eventId = (String) eventMap.get('id');
                    evt.iCalUID = (String) eventMap.get('iCalUId');
                    evt.subject = (String) eventMap.get('subject');
                    evt.isAllDay = eventMap.get('isAllDay') == true;
                    
                    // Parse start/end times
                    Map<String, Object> startMap = (Map<String, Object>) eventMap.get('start');
                    Map<String, Object> endMap = (Map<String, Object>) eventMap.get('end');
                    
                    if (startMap != null) {
                        evt.startDateTime = parseGraphDateTime((String) startMap.get('dateTime'), evt.isAllDay);
                    }
                    if (endMap != null) {
                        evt.endDateTime = parseGraphDateTime((String) endMap.get('dateTime'), evt.isAllDay);
                    }
                    
                    // Location
                    Map<String, Object> locMap = (Map<String, Object>) eventMap.get('location');
                    if (locMap != null) {
                        evt.location = (String) locMap.get('displayName');
                    }
                    
                    // Body/Description
                    Map<String, Object> bodyMap = (Map<String, Object>) eventMap.get('body');
                    if (bodyMap != null) {
                        String content = (String) bodyMap.get('content');
                        if (String.isNotBlank(content)) {
                            evt.description = content.stripHtmlTags();
                        }
                    }
                    if (String.isBlank(evt.description)) {
                        evt.description = (String) eventMap.get('bodyPreview');
                    }
                    
                    // Online meeting link
                    Map<String, Object> onlineMeeting = (Map<String, Object>) eventMap.get('onlineMeeting');
                    if (onlineMeeting != null) {
                        evt.meetingLink = (String) onlineMeeting.get('joinUrl');
                    }
                    
                    // Organizer
                    Map<String, Object> organizer = (Map<String, Object>) eventMap.get('organizer');
                    if (organizer != null) {
                        Map<String, Object> emailAddr = (Map<String, Object>) organizer.get('emailAddress');
                        if (emailAddr != null) {
                            evt.organizerEmail = (String) emailAddr.get('address');
                            evt.organizerName = (String) emailAddr.get('name');
                        }
                    }
                    
                    // Attendees
                    evt.attendees = new List<AIMicrosoftCalendarService.Attendee>();
                    List<Object> attendeeList = (List<Object>) eventMap.get('attendees');
                    if (attendeeList != null) {
                        for (Object attObj : attendeeList) {
                            Map<String, Object> attData = (Map<String, Object>) attObj;
                            AIMicrosoftCalendarService.Attendee att = new AIMicrosoftCalendarService.Attendee();
                            Map<String, Object> emailAddr = (Map<String, Object>) attData.get('emailAddress');
                            if (emailAddr != null) {
                                att.email = (String) emailAddr.get('address');
                                att.name = (String) emailAddr.get('name');
                            }
                            evt.attendees.add(att);
                        }
                    }
                    
                } else {
                    // Google Calendar format
                    evt.eventId = (String) eventMap.get('id');
                    evt.iCalUID = (String) eventMap.get('iCalUID');
                    evt.subject = (String) eventMap.get('summary');
                    evt.description = (String) eventMap.get('description');
                    evt.location = (String) eventMap.get('location');
                    
                    // Parse start/end times
                    Map<String, Object> startMap = (Map<String, Object>) eventMap.get('start');
                    Map<String, Object> endMap = (Map<String, Object>) eventMap.get('end');
                    
                    if (startMap != null) {
                        if (startMap.containsKey('date')) {
                            evt.isAllDay = true;
                            evt.startDateTime = parseGoogleDate((String) startMap.get('date'));
                        } else {
                            evt.startDateTime = parseGoogleDateTime((String) startMap.get('dateTime'));
                        }
                    }
                    if (endMap != null) {
                        if (endMap.containsKey('date')) {
                            evt.endDateTime = parseGoogleDate((String) endMap.get('date'));
                        } else {
                            evt.endDateTime = parseGoogleDateTime((String) endMap.get('dateTime'));
                        }
                    }
                    
                    // Organizer
                    Map<String, Object> organizer = (Map<String, Object>) eventMap.get('organizer');
                    if (organizer != null) {
                        evt.organizerEmail = (String) organizer.get('email');
                        evt.organizerName = (String) organizer.get('displayName');
                    }
                    
                    // Meeting link
                    evt.meetingLink = (String) eventMap.get('hangoutLink');
                    
                    // Attendees
                    evt.attendees = new List<AIMicrosoftCalendarService.Attendee>();
                    List<Object> attendeeList = (List<Object>) eventMap.get('attendees');
                    if (attendeeList != null) {
                        for (Object attObj : attendeeList) {
                            Map<String, Object> attData = (Map<String, Object>) attObj;
                            AIMicrosoftCalendarService.Attendee att = new AIMicrosoftCalendarService.Attendee();
                            att.email = (String) attData.get('email');
                            att.name = (String) attData.get('displayName');
                            att.responseStatus = (String) attData.get('responseStatus');
                            evt.attendees.add(att);
                        }
                    }
                }
                
                evt.provider = providerType;
                events.add(evt);
                
            } catch (Exception e) {
                System.debug('Error converting event: ' + e.getMessage());
                // Continue with other events
            }
        }
        
        return events;
    }
    
    /**
     * Parse Microsoft Graph datetime string
     */
    private static DateTime parseGraphDateTime(String dateTimeStr, Boolean isAllDay) {
        if (String.isBlank(dateTimeStr)) {
            return null;
        }
        
        try {
            if (dateTimeStr.contains('.')) {
                dateTimeStr = dateTimeStr.substringBefore('.');
            }
            
            if (isAllDay) {
                Date d = Date.valueOf(dateTimeStr.substring(0, 10));
                return DateTime.newInstance(d, Time.newInstance(0, 0, 0, 0));
            } else {
                return DateTime.valueOfGmt(dateTimeStr.replace('T', ' '));
            }
        } catch (Exception e) {
            System.debug('Error parsing datetime: ' + dateTimeStr);
            return null;
        }
    }
    
    /**
     * Parse Google Calendar datetime string (RFC 3339)
     */
    private static DateTime parseGoogleDateTime(String dateTimeStr) {
        if (String.isBlank(dateTimeStr)) {
            return null;
        }
        
        try {
            // Handle timezone offset
            if (dateTimeStr.contains('+')) {
                dateTimeStr = dateTimeStr.substringBefore('+');
            } else if (dateTimeStr.endsWith('Z')) {
                dateTimeStr = dateTimeStr.removeEnd('Z');
            }
            
            return DateTime.valueOfGmt(dateTimeStr.replace('T', ' '));
        } catch (Exception e) {
            System.debug('Error parsing datetime: ' + dateTimeStr);
            return null;
        }
    }
    
    /**
     * Parse Google Calendar date string (for all-day events)
     */
    private static DateTime parseGoogleDate(String dateStr) {
        if (String.isBlank(dateStr)) {
            return null;
        }
        
        try {
            Date d = Date.valueOf(dateStr);
            return DateTime.newInstance(d, Time.newInstance(0, 0, 0, 0));
        } catch (Exception e) {
            System.debug('Error parsing date: ' + dateStr);
            return null;
        }
    }

    /**
     * Sync calendar events for the current user.
     * Auto-detects which calendar provider is available (Microsoft or Google).
     * Uses OAuth credentials from the user's Named Credential principal.
     */
    public static void syncUserCalendar(Id userId) {
        DateTime startTime = DateTime.now();
        AI_Email_Sync_Settings__mdt settings = AI_Email_Sync_Settings__mdt.getInstance('Default');

        if (settings == null || !settings.Calendar_Sync_Enabled__c) {
            System.debug('Calendar sync is disabled');
            return;
        }

        SyncResult result = new SyncResult();
        result.userId = userId;
        result.syncType = 'Scheduled';

        try {
            // Detect which calendar provider is available
            String provider = detectCalendarProvider();
            result.providerType = provider;

            if (String.isBlank(provider)) {
                System.debug('No calendar provider accessible for user ' + userId);
                result.status = 'Skipped';
                result.errorMessage = 'No calendar provider accessible - OAuth may not be configured for Microsoft or Google';
                createSyncLog(result, startTime);
                return;
            }

            System.debug('Using calendar provider: ' + provider);

            // Calculate date range from settings
            Integer lookbackDays = settings.Calendar_Lookback_Days__c != null ?
                (Integer) settings.Calendar_Lookback_Days__c : 7;
            Integer lookaheadDays = settings.Calendar_Lookahead_Days__c != null ?
                (Integer) settings.Calendar_Lookahead_Days__c : 30;
            Integer maxEvents = settings.Max_Calendar_Events_Per_User__c != null ?
                (Integer) settings.Max_Calendar_Events_Per_User__c : 50;

            DateTime startDate = DateTime.now().addDays(-lookbackDays);
            DateTime endDate = DateTime.now().addDays(lookaheadDays);

            System.debug('Fetching calendar events for user ' + userId);
            System.debug('Date range: ' + startDate + ' to ' + endDate);

            // Fetch events from the appropriate provider
            List<AIMicrosoftCalendarService.CalendarEvent> events;
            if (provider == 'GOOGLE_CALENDAR') {
                events = AIGoogleCalendarService.getEvents(startDate, endDate, maxEvents, null);
            } else {
                events = AIMicrosoftCalendarService.getEvents(startDate, endDate, maxEvents, null);
            }

            result.eventsFetched = events.size();
            System.debug('Fetched ' + events.size() + ' calendar events from ' + provider);

            if (events.isEmpty()) {
                result.status = 'Success';
                result.eventsImported = 0;
                createSyncLog(result, startTime);
                return;
            }

            // Filter out already imported events
            Set<String> calendarIds = new Set<String>();
            for (AIMicrosoftCalendarService.CalendarEvent evt : events) {
                if (String.isNotBlank(evt.iCalUID)) {
                    calendarIds.add(evt.iCalUID);
                }
            }

            Map<String, Id> alreadyImported = AICalendarEventCreator.getImportedEventsMap(calendarIds);

            List<AIMicrosoftCalendarService.CalendarEvent> newEvents = new List<AIMicrosoftCalendarService.CalendarEvent>();
            for (AIMicrosoftCalendarService.CalendarEvent evt : events) {
                if (!alreadyImported.containsKey(evt.iCalUID)) {
                    newEvents.add(evt);
                }
            }

            result.eventsDuplicate = events.size() - newEvents.size();
            System.debug('New events to import: ' + newEvents.size() + ' (skipped ' + result.eventsDuplicate + ' duplicates)');

            if (newEvents.isEmpty()) {
                result.status = 'Success';
                result.eventsImported = 0;
                createSyncLog(result, startTime);
                return;
            }

            // Import the new events
            AICalendarEventCreator.ImportResult importResult =
                AICalendarEventCreator.importEvents(newEvents, provider);

            result.eventsImported = importResult.successCount;
            result.eventsMatched = importResult.matchedCount;
            result.eventsFailed = importResult.failedCount;
            result.status = importResult.errors.isEmpty() ? 'Success' : 'Partial';

            if (!importResult.errors.isEmpty()) {
                result.errorMessage = String.join(importResult.errors, '; ');
            }

            System.debug('Calendar sync complete: ' + result.eventsImported + ' imported, ' +
                result.eventsMatched + ' matched to CRM records');

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Calendar sync error: ' + e.getMessage() + '\n' + e.getStackTraceString());
            result.status = 'Failed';
            result.errorMessage = e.getMessage();
        }

        createSyncLog(result, startTime);
    }

    /**
     * Processes a batch of raw events from Microsoft Graph (Delta Sync)
     */
    public static void processDeltaEvents(List<Object> rawEvents, Id userId) {
        if (rawEvents == null || rawEvents.isEmpty()) return;
        
        DateTime startTime = DateTime.now();
        SyncResult result = new SyncResult();
        result.userId = userId;
        result.syncType = 'Delta';
        result.providerType = 'MICROSOFT_GRAPH';

        try {
            // Convert to CalendarEvent objects
            // Simple manual mapping since JSON.deserialize might fail on generic Object list elements
            List<AIMicrosoftCalendarService.CalendarEvent> events = new List<AIMicrosoftCalendarService.CalendarEvent>();
            
            for (Object obj : rawEvents) {
                Map<String, Object> eventMap = (Map<String, Object>) obj;
                // Basic mapping required for import logic
                AIMicrosoftCalendarService.CalendarEvent evt = new AIMicrosoftCalendarService.CalendarEvent();
                evt.eventId = (String) eventMap.get('id');
                evt.iCalUID = (String) eventMap.get('iCalUId');
                evt.subject = (String) eventMap.get('subject');
                
                // Start/End
                Map<String, Object> startMap = (Map<String, Object>) eventMap.get('start');
                Map<String, Object> endMap = (Map<String, Object>) eventMap.get('end');
                
                if (startMap != null) evt.startDateTime = (DateTime) JSON.deserialize('"' + (String)startMap.get('dateTime') + '"', DateTime.class);
                if (endMap != null) evt.endDateTime = (DateTime) JSON.deserialize('"' + (String)endMap.get('dateTime') + '"', DateTime.class);
                
                evt.isAllDay = (Boolean) eventMap.get('isAllDay');
                
                // Location
                Map<String, Object> locMap = (Map<String, Object>) eventMap.get('location');
                if (locMap != null) evt.location = (String) locMap.get('displayName');
                
                // Body
                Map<String, Object> bodyMap = (Map<String, Object>) eventMap.get('body');
                if (bodyMap != null) evt.description = (String) bodyMap.get('content');
                
                evt.meetingLink = (String) eventMap.get('webLink'); // Map webLink to meetingLink or ignore if strictly meeting link

                
                events.add(evt);
            }
            
            result.eventsFetched = events.size();

            // Deduplicate (Reusing existing logic logic but adapted)
            Set<String> calendarIds = new Set<String>();
            for (AIMicrosoftCalendarService.CalendarEvent evt : events) {
                if (String.isNotBlank(evt.iCalUID)) calendarIds.add(evt.iCalUID);
            }
            Map<String, Id> alreadyImported = AICalendarEventCreator.getImportedEventsMap(calendarIds);
            
            List<AIMicrosoftCalendarService.CalendarEvent> newEvents = new List<AIMicrosoftCalendarService.CalendarEvent>();
            for (AIMicrosoftCalendarService.CalendarEvent evt : events) {
                // For delta sync, "Deduplication" might actually mean "Update if exists"
                // But for MVP, let's just stick to "Insert only" or "Ignore if exists" to avoid complexity
                // Or: if it exists, update it? AICalendarEventCreator.importEvents currently only does Insert (dedupes internally?)
                // Looking at AICalendarSyncService.syncUserCalendar, it filters newEvents.
                if (!alreadyImported.containsKey(evt.iCalUID)) {
                    newEvents.add(evt);
                }
            }
            result.eventsDuplicate = events.size() - newEvents.size();
            
            if (!newEvents.isEmpty()) {
                AICalendarEventCreator.ImportResult importResult = AICalendarEventCreator.importEvents(newEvents, 'MICROSOFT_GRAPH');
                result.eventsImported = importResult.successCount;
                result.eventsFailed = importResult.failedCount;
                if (!importResult.errors.isEmpty()) result.errorMessage = String.join(importResult.errors, '; ');
            }
            
            result.status = String.isBlank(result.errorMessage) ? 'Success' : 'Partial';

        } catch (Exception e) {
            result.status = 'Failed';
            result.errorMessage = e.getMessage();
        } finally {
            createSyncLog(result, startTime);
        }
    }

    /**
     * Detect which calendar provider is available for the current user.
     * Tries Microsoft first, then Google.
     * @return Provider name ('MICROSOFT_GRAPH', 'GOOGLE_CALENDAR') or null if none available
     */
    private static String detectCalendarProvider() {
        // Try Microsoft first
        try {
            if (AIMicrosoftCalendarService.isCalendarAccessible()) {
                return 'MICROSOFT_GRAPH';
            }
        } catch (Exception e) {
            System.debug('Microsoft Calendar not accessible: ' + e.getMessage());
        }

        // Try Google Calendar
        try {
            if (AIGoogleCalendarService.isCalendarAccessible()) {
                return 'GOOGLE_CALENDAR';
            }
        } catch (Exception e) {
            System.debug('Google Calendar not accessible: ' + e.getMessage());
        }

        return null;
    }

    /**
     * Create a sync log entry for visibility
     */
    private static void createSyncLog(SyncResult result, DateTime startTime) {
        try {
            if (!Schema.sObjectType.AI_Workspace_Sync_Log__c.isCreateable()) {
                return;
            }

            AI_Workspace_Sync_Log__c log = new AI_Workspace_Sync_Log__c(
                User__c = result.userId,
                Sync_Type__c = result.syncType,
                Provider_Type__c = String.isNotBlank(result.providerType) ? result.providerType : 'MICROSOFT_GRAPH',
                Record_Type__c = 'Calendar',
                Status__c = result.status,
                Start_Time__c = startTime,
                End_Time__c = DateTime.now(),
                Emails_Fetched__c = result.eventsFetched,
                Emails_Imported__c = result.eventsImported,
                Emails_Duplicate__c = result.eventsDuplicate,
                Emails_Matched__c = result.eventsMatched,
                Events_Imported__c = result.eventsImported,
                Events_Duplicate__c = result.eventsDuplicate,
                Events_Failed__c = result.eventsFailed,
                Error_Message__c = AIExchangeEmailHelper.truncateField(result.errorMessage, 32000)
            );

            // Calculate processing time
            Long processingMs = DateTime.now().getTime() - startTime.getTime();
            log.Processing_Time_Seconds__c = processingMs / 1000.0;

            insert log;
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Failed to create calendar sync log: ' + e.getMessage());
        }
    }

    /**
     * Wrapper class for sync result
     */
    public class SyncResult {
        public Id userId;
        public String syncType;
        public String providerType;
        public String status;
        public Integer eventsFetched = 0;
        public Integer eventsImported = 0;
        public Integer eventsDuplicate = 0;
        public Integer eventsMatched = 0;
        public Integer eventsFailed = 0;
        public String errorMessage;
    }
}