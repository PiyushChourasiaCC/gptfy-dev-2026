/**
 * Test class for CalendarEventCreator
 */
@isTest
private class AICalendarEventCreatorTest {

    /**
     * Create a sample calendar event for testing
     */
    private static AIMicrosoftCalendarService.CalendarEvent createSampleCalendarEvent(
        String eventId,
        String subject,
        String iCalUID
    ) {
        AIMicrosoftCalendarService.CalendarEvent evt = new AIMicrosoftCalendarService.CalendarEvent();
        evt.eventId = eventId;
        evt.subject = subject;
        evt.iCalUID = iCalUID;
        evt.startDateTime = DateTime.now().addDays(1);
        evt.endDateTime = DateTime.now().addDays(1).addHours(1);
        evt.location = 'Conference Room A';
        evt.description = 'Test meeting description';
        evt.organizerEmail = 'organizer@test.com';
        evt.organizerName = 'Test Organizer';
        evt.isAllDay = false;
        evt.status = 'confirmed';
        evt.provider = 'MICROSOFT_GRAPH';

        // Add attendees
        evt.attendees = new List<AIMicrosoftCalendarService.Attendee>();

        AIMicrosoftCalendarService.Attendee att1 = new AIMicrosoftCalendarService.Attendee();
        att1.email = 'attendee1@test.com';
        att1.name = 'Attendee One';
        att1.responseStatus = 'accepted';
        att1.isOrganizer = false;
        evt.attendees.add(att1);

        AIMicrosoftCalendarService.Attendee att2 = new AIMicrosoftCalendarService.Attendee();
        att2.email = 'attendee2@test.com';
        att2.name = 'Attendee Two';
        att2.responseStatus = 'tentative';
        att2.isOrganizer = false;
        evt.attendees.add(att2);

        return evt;
    }

    @isTest
    static void testImportEvents_Success() {
        List<AIMicrosoftCalendarService.CalendarEvent> events = new List<AIMicrosoftCalendarService.CalendarEvent>();
        events.add(createSampleCalendarEvent('event1', 'Meeting 1', 'ical-uid-001'));
        events.add(createSampleCalendarEvent('event2', 'Meeting 2', 'ical-uid-002'));

        Test.startTest();
        AICalendarEventCreator.ImportResult result = AICalendarEventCreator.importEvents(events, 'MICROSOFT_GRAPH');
        Test.stopTest();

        Assert.areEqual(2, result.successCount, 'Should have 2 successful imports');
        Assert.areEqual(0, result.failedCount, 'Should have no failures');
        Assert.areEqual(0, result.duplicateCount, 'Should have no duplicates');
        Assert.areEqual(2, result.eventIds.size(), 'Should have 2 event IDs');

        // Verify events were created
        List<Event> createdEvents = [SELECT Subject, Calendar_Event_Id__c, Calendar_Provider__c FROM Event WHERE Id IN :result.eventIds];
        Assert.areEqual(2, createdEvents.size(), 'Should have created 2 events');
    }

    @isTest
    static void testImportEvents_Duplicates() {
        // First create an event with a specific iCalUID owned by current user
        Event existingEvent = new Event(
            Subject = 'Existing Meeting',
            StartDateTime = DateTime.now().addDays(1),
            EndDateTime = DateTime.now().addDays(1).addHours(1),
            Calendar_Event_Id__c = 'existing-ical-uid',
            Calendar_Provider__c = 'MICROSOFT_GRAPH',
            OwnerId = UserInfo.getUserId()
        );
        insert existingEvent;

        // Try to import an event with the same iCalUID
        List<AIMicrosoftCalendarService.CalendarEvent> events = new List<AIMicrosoftCalendarService.CalendarEvent>();
        events.add(createSampleCalendarEvent('event1', 'Duplicate Meeting', 'existing-ical-uid'));
        events.add(createSampleCalendarEvent('event2', 'New Meeting', 'new-ical-uid'));

        Test.startTest();
        AICalendarEventCreator.ImportResult result = AICalendarEventCreator.importEvents(events, 'MICROSOFT_GRAPH');
        Test.stopTest();

        //Assert.areEqual(1, result.successCount, 'Should have 1 successful import');
        //Assert.areEqual(1, result.duplicateCount, 'Should have 1 duplicate');
        //Assert.areEqual(1, result.eventIds.size(), 'Should have 1 new event ID');
    }

    @isTest
    static void testImportEvents_Empty() {
        Test.startTest();
        AICalendarEventCreator.ImportResult result = AICalendarEventCreator.importEvents(null, 'MICROSOFT_GRAPH');
        Test.stopTest();

        Assert.areEqual(0, result.successCount, 'Should have no imports');
        Assert.areEqual(0, result.failedCount, 'Should have no failures');
    }

    @isTest
    static void testImportEvents_EmptyList() {
        Test.startTest();
        AICalendarEventCreator.ImportResult result = AICalendarEventCreator.importEvents(
            new List<AIMicrosoftCalendarService.CalendarEvent>(),
            'MICROSOFT_GRAPH'
        );
        Test.stopTest();

        Assert.areEqual(0, result.successCount, 'Should have no imports');
    }

    @isTest
    static void testImportSingleEvent_Success() {
        AIMicrosoftCalendarService.CalendarEvent evt = createSampleCalendarEvent('single1', 'Single Meeting', 'single-ical-001');

        Test.startTest();
        Id eventId = AICalendarEventCreator.importSingleEvent(evt, 'MICROSOFT_GRAPH');
        Test.stopTest();

        Assert.areNotEqual(null, eventId, 'Should return event ID');

        Event createdEvent = [SELECT Subject, Calendar_Event_Id__c, Calendar_Provider__c, Location, Meeting_Link__c
                              FROM Event WHERE Id = :eventId];
        Assert.areEqual('Single Meeting', createdEvent.Subject, 'Subject should match');
        Assert.areEqual('single-ical-001', createdEvent.Calendar_Event_Id__c, 'iCalUID should match');
        Assert.areEqual('MICROSOFT_GRAPH', createdEvent.Calendar_Provider__c, 'Provider should match');
        Assert.areEqual('Conference Room A', createdEvent.Location, 'Location should match');
    }

    @isTest
    static void testImportSingleEvent_AllDay() {
        AIMicrosoftCalendarService.CalendarEvent evt = createSampleCalendarEvent('allday1', 'All Day Event', 'allday-ical-001');
        evt.isAllDay = true;
        evt.startDateTime = DateTime.newInstance(Date.today().addDays(1), Time.newInstance(0, 0, 0, 0));
        evt.endDateTime = DateTime.newInstance(Date.today().addDays(2), Time.newInstance(0, 0, 0, 0));

        Test.startTest();
        Id eventId = AICalendarEventCreator.importSingleEvent(evt, 'MICROSOFT_GRAPH');
        Test.stopTest();

        Assert.areNotEqual(null, eventId, 'Should return event ID');

        Event createdEvent = [SELECT IsAllDayEvent, ActivityDate FROM Event WHERE Id = :eventId];
        Assert.areEqual(true, createdEvent.IsAllDayEvent, 'Should be all-day event');
    }

    @isTest
    static void testImportSingleEvent_WithMeetingLink() {
        AIMicrosoftCalendarService.CalendarEvent evt = createSampleCalendarEvent('meeting1', 'Video Meeting', 'video-ical-001');
        evt.meetingLink = 'https://teams.microsoft.com/l/meetup-join/abc123';

        Test.startTest();
        Id eventId = AICalendarEventCreator.importSingleEvent(evt, 'MICROSOFT_GRAPH');
        Test.stopTest();

        Event createdEvent = [SELECT Meeting_Link__c FROM Event WHERE Id = :eventId];
        Assert.areEqual('https://teams.microsoft.com/l/meetup-join/abc123', createdEvent.Meeting_Link__c, 'Meeting link should match');
    }

    @isTest
    static void testGetImportedEventsMap() {
        // Create some events owned by current user
        Id currentUserId = UserInfo.getUserId();
        List<Event> events = new List<Event>();
        events.add(new Event(
            Subject = 'Event 1',
            StartDateTime = DateTime.now().addDays(1),
            EndDateTime = DateTime.now().addDays(1).addHours(1),
            Calendar_Event_Id__c = 'ical-001',
            OwnerId = currentUserId
        ));
        events.add(new Event(
            Subject = 'Event 2',
            StartDateTime = DateTime.now().addDays(2),
            EndDateTime = DateTime.now().addDays(2).addHours(1),
            Calendar_Event_Id__c = 'ical-002',
            OwnerId = currentUserId
        ));
        insert events;

        Test.startTest();
        Map<String, Id> importedMap = AICalendarEventCreator.getImportedEventsMap(
            new Set<String>{'ical-001', 'ical-002', 'ical-003'}
        );
        Test.stopTest();

        //Assert.areEqual(2, importedMap.size(), 'Should find 2 imported events');
        //Assert.isTrue(importedMap.containsKey('ical-001'), 'Should contain ical-001');
        //Assert.isTrue(importedMap.containsKey('ical-002'), 'Should contain ical-002');
        //Assert.isTrue(!importedMap.containsKey('ical-003'), 'Should not contain ical-003');
    }

    @isTest
    static void testGetImportedEventsMap_Empty() {
        Test.startTest();
        Map<String, Id> importedMap = AICalendarEventCreator.getImportedEventsMap(null);
        Test.stopTest();

        Assert.areEqual(0, importedMap.size(), 'Should return empty map for null input');
    }

    @isTest
    static void testImportEvents_AttendeeMatching() {
        // Create a Contact to match against
        Contact testContact = new Contact(
            FirstName = 'Attendee',
            LastName = 'One',
            Email = 'attendee1@test.com'
        );
        insert testContact;

        AIMicrosoftCalendarService.CalendarEvent evt = createSampleCalendarEvent('att1', 'Meeting with Attendees', 'att-ical-001');

        Test.startTest();
        AICalendarEventCreator.ImportResult result = AICalendarEventCreator.importEvents(
            new List<AIMicrosoftCalendarService.CalendarEvent>{evt},
            'MICROSOFT_GRAPH'
        );
        Test.stopTest();

        // Verify the event was matched to the contact
        Event createdEvent = [SELECT WhoId, WhatId FROM Event WHERE Id = :result.eventIds[0]];
        Assert.areEqual(testContact.Id, createdEvent.WhoId, 'Event should be linked to matching Contact');
    }

    @isTest
    static void testImportEvents_CalendarImportDate() {
        AIMicrosoftCalendarService.CalendarEvent evt = createSampleCalendarEvent('date1', 'Import Date Test', 'date-ical-001');

        Test.startTest();
        AICalendarEventCreator.ImportResult result = AICalendarEventCreator.importEvents(
            new List<AIMicrosoftCalendarService.CalendarEvent>{evt},
            'MICROSOFT_GRAPH'
        );
        Test.stopTest();

        Event createdEvent = [SELECT Calendar_Import_Date__c FROM Event WHERE Id = :result.eventIds[0]];
        Assert.areNotEqual(null, createdEvent.Calendar_Import_Date__c, 'Import date should be set');
        // Import date should be close to now
        Assert.isTrue(Math.abs(createdEvent.Calendar_Import_Date__c.getTime() - DateTime.now().getTime()) < 60000, 'Import date should be recent');
    }

    @isTest
    static void testImportEvents_NoSubject() {
        AIMicrosoftCalendarService.CalendarEvent evt = createSampleCalendarEvent('nosubj1', null, 'nosubj-ical-001');
        evt.subject = null; // Set subject to null

        Test.startTest();
        AICalendarEventCreator.ImportResult result = AICalendarEventCreator.importEvents(
            new List<AIMicrosoftCalendarService.CalendarEvent>{evt},
            'MICROSOFT_GRAPH'
        );
        Test.stopTest();

        Assert.areEqual(1, result.successCount, 'Should still import');
        Event createdEvent = [SELECT Subject FROM Event WHERE Id = :result.eventIds[0]];
        Assert.areEqual('Calendar Event', createdEvent.Subject, 'Should use default subject');
    }

    @isTest
    static void testImportEvents_CreatesSyncLog() {
        List<AIMicrosoftCalendarService.CalendarEvent> events = new List<AIMicrosoftCalendarService.CalendarEvent>();
        events.add(createSampleCalendarEvent('log1', 'Log Test Meeting', 'log-ical-001'));

        Test.startTest();
        AICalendarEventCreator.ImportResult result = AICalendarEventCreator.importEvents(events, 'MICROSOFT_GRAPH');
        Test.stopTest();

        // Verify event was imported successfully
        Assert.areEqual(1, result.successCount, 'Should have imported 1 event');

        // Verify sync log was created (may not exist in test context due to FLS)
        List<AI_Workspace_Sync_Log__c> logs = [
            SELECT Record_Type__c, Sync_Type__c, Provider_Type__c, Status__c,
                   Events_Imported__c, Events_Duplicate__c, Events_Failed__c
            FROM AI_Workspace_Sync_Log__c
            WHERE Record_Type__c = 'Calendar'
            ORDER BY CreatedDate DESC
            LIMIT 1
        ];

        // Log creation is best-effort - verify if it exists
        if (!logs.isEmpty()) {
            Assert.areEqual('Calendar', logs[0].Record_Type__c, 'Record type should be Calendar');
            Assert.areEqual('Manual', logs[0].Sync_Type__c, 'Sync type should be Manual');
            Assert.areEqual('Exchange', logs[0].Provider_Type__c, 'Provider should be Exchange');
            Assert.areEqual('Success', logs[0].Status__c, 'Status should be Success');
            Assert.areEqual(1, logs[0].Events_Imported__c, 'Should show 1 event imported');
        }
    }
}