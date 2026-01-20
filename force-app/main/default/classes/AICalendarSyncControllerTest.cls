/**
 * Test class for CalendarSyncController
 */
@isTest
private class AICalendarSyncControllerTest {

    /**
     * Mock HTTP response for calendar API calls
     */
    private class CalendarMock implements HttpCalloutMock {
        private Integer statusCode;
        private String body;

        public CalendarMock(Integer statusCode, String body) {
            this.statusCode = statusCode;
            this.body = body;
        }

        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(this.statusCode);
            res.setBody(this.body);
            return res;
        }
    }

    private static String getSampleEventsResponse() {
        return '{' +
            '"value": [' +
                '{' +
                    '"id": "event123",' +
                    '"subject": "Sales Meeting",' +
                    '"start": {"dateTime": "2024-12-10T14:00:00"},' +
                    '"end": {"dateTime": "2024-12-10T15:00:00"},' +
                    '"iCalUId": "ical-123",' +
                    '"isAllDay": false,' +
                    '"showAs": "busy"' +
                '}' +
            ']' +
        '}';
    }

    private static String getSampleCalendarResponse() {
        return '{' +
            '"id": "calendar123",' +
            '"name": "Calendar",' +
            '"owner": {' +
                '"address": "user@test.com",' +
                '"name": "Test User"' +
            '}' +
        '}';
    }

    private static String getSampleSingleEventResponse() {
        return '{' +
            '"id": "event123",' +
            '"subject": "Sales Meeting",' +
            '"start": {"dateTime": "2024-12-10T14:00:00"},' +
            '"end": {"dateTime": "2024-12-10T15:00:00"},' +
            '"iCalUId": "ical-123",' +
            '"isAllDay": false' +
        '}';
    }

    @isTest
    static void testGetCalendarEvents_Success() {
        Test.setMock(HttpCalloutMock.class, new CalendarMock(200, getSampleEventsResponse()));

        Test.startTest();
        AICalendarSyncController.CalendarEventsResponse response = AICalendarSyncController.getCalendarEvents(
            '2024-12-01T00:00:00Z',
            '2024-12-31T23:59:59Z',
            50,
            'MICROSOFT_GRAPH',
            null
        );
        Test.stopTest();

        Assert.areEqual(true, response.isCalendarAccessible, 'Calendar should be accessible');
        Assert.areEqual(1, response.events.size(), 'Should return 1 event');
        Assert.areEqual(null, response.error, 'Should have no error');
    }

    @isTest
    static void testGetCalendarEvents_InvalidDates() {
        Test.setMock(HttpCalloutMock.class, new CalendarMock(200, getSampleCalendarResponse()));

        Test.startTest();
        AICalendarSyncController.CalendarEventsResponse response = AICalendarSyncController.getCalendarEvents(
            'invalid-date',
            'also-invalid',
            50,
            'MICROSOFT_GRAPH',
            null
        );
        Test.stopTest();

        Assert.areNotEqual(null, response.error, 'Should have error for invalid dates');
    }

    @isTest
    static void testGetCalendarEventsByRange_ThisWeek() {
        Test.setMock(HttpCalloutMock.class, new CalendarMock(200, getSampleEventsResponse()));

        Test.startTest();
        AICalendarSyncController.CalendarEventsResponse response = AICalendarSyncController.getCalendarEventsByRange('thisWeek', 'MICROSOFT_GRAPH', null);
        Test.stopTest();

        Assert.areEqual(true, response.isCalendarAccessible, 'Calendar should be accessible');
    }

    @isTest
    static void testGetCalendarEventsByRange_NextWeek() {
        Test.setMock(HttpCalloutMock.class, new CalendarMock(200, '{"value": []}'));

        Test.startTest();
        AICalendarSyncController.CalendarEventsResponse response = AICalendarSyncController.getCalendarEventsByRange('nextWeek', 'MICROSOFT_GRAPH', null);
        Test.stopTest();

        Assert.areEqual(true, response.isCalendarAccessible, 'Calendar should be accessible');
    }

    @isTest
    static void testGetCalendarEventsByRange_ThisMonth() {
        Test.setMock(HttpCalloutMock.class, new CalendarMock(200, '{"value": []}'));

        Test.startTest();
        AICalendarSyncController.CalendarEventsResponse response = AICalendarSyncController.getCalendarEventsByRange('thisMonth', 'MICROSOFT_GRAPH', null);
        Test.stopTest();

        Assert.areEqual(true, response.isCalendarAccessible, 'Calendar should be accessible');
    }

    @isTest
    static void testGetCalendarEventsByRange_Past7Days() {
        Test.setMock(HttpCalloutMock.class, new CalendarMock(200, '{"value": []}'));

        Test.startTest();
        AICalendarSyncController.CalendarEventsResponse response = AICalendarSyncController.getCalendarEventsByRange('past7Days', 'MICROSOFT_GRAPH', null);
        Test.stopTest();

        Assert.areEqual(true, response.isCalendarAccessible, 'Calendar should be accessible');
    }

    @isTest
    static void testGetCalendarEventsByRange_Next30Days() {
        Test.setMock(HttpCalloutMock.class, new CalendarMock(200, '{"value": []}'));

        Test.startTest();
        AICalendarSyncController.CalendarEventsResponse response = AICalendarSyncController.getCalendarEventsByRange('next30Days', 'MICROSOFT_GRAPH', null);
        Test.stopTest();

        Assert.areEqual(true, response.isCalendarAccessible, 'Calendar should be accessible');
    }

    @isTest
    static void testGetCalendarEventsByRange_Default() {
        Test.setMock(HttpCalloutMock.class, new CalendarMock(200, '{"value": []}'));

        Test.startTest();
        AICalendarSyncController.CalendarEventsResponse response = AICalendarSyncController.getCalendarEventsByRange('unknownRange', 'MICROSOFT_GRAPH', null);
        Test.stopTest();

        Assert.areEqual(true, response.isCalendarAccessible, 'Should use default range');
    }

    @isTest
    static void testImportCalendarEvents_Success() {
        Test.setMock(HttpCalloutMock.class, new CalendarMock(200, getSampleSingleEventResponse()));

        Test.startTest();
        AICalendarEventCreator.ImportResult result = AICalendarSyncController.importCalendarEvents(
            new List<String>{'event123'},
            'MICROSOFT_GRAPH'
        );
        Test.stopTest();

        Assert.areEqual(1, result.successCount, 'Should import 1 event');
        Assert.areEqual(0, result.failedCount, 'Should have no failures');
    }

    @isTest
    static void testImportCalendarEvents_Empty() {
        Test.startTest();
        AICalendarEventCreator.ImportResult result = AICalendarSyncController.importCalendarEvents(null, 'MICROSOFT_GRAPH');
        Test.stopTest();

        Assert.areEqual(0, result.successCount, 'Should have no imports');
        Assert.isTrue(result.errors.size() > 0, 'Should have error message');
    }

    @isTest
    static void testImportCalendarEvents_EmptyList() {
        Test.startTest();
        AICalendarEventCreator.ImportResult result = AICalendarSyncController.importCalendarEvents(
            new List<String>(),
            'MICROSOFT_GRAPH'
        );
        Test.stopTest();

        Assert.areEqual(0, result.successCount, 'Should have no imports');
    }

    @isTest
    static void testImportSingleEvent_Success() {
        Test.setMock(HttpCalloutMock.class, new CalendarMock(200, getSampleSingleEventResponse()));

        Test.startTest();
        Id eventId = AICalendarSyncController.importSingleEvent('event123');
        Test.stopTest();

        Assert.areNotEqual(null, eventId, 'Should return event ID');
    }

    @isTest
    static void testCheckCalendarAccess_Accessible() {
        Test.setMock(HttpCalloutMock.class, new CalendarMock(200, getSampleCalendarResponse()));

        Test.startTest();
        Map<String, Object> result = AICalendarSyncController.checkCalendarAccess('MICROSOFT_GRAPH');
        Test.stopTest();

        Assert.areEqual(true, result.get('isAccessible'), 'Should be accessible');
        Assert.areEqual('Calendar', result.get('calendarName'), 'Calendar name should match');
        Assert.areEqual('user@test.com', result.get('ownerEmail'), 'Owner email should match');
    }

    @isTest
    static void testCheckCalendarAccess_NotAccessible() {
        Test.setMock(HttpCalloutMock.class, new CalendarMock(401, '{"error": "Unauthorized"}'));

        Test.startTest();
        Map<String, Object> result = AICalendarSyncController.checkCalendarAccess('MICROSOFT_GRAPH');
        Test.stopTest();

        Assert.areEqual(false, result.get('isAccessible'), 'Should not be accessible');
        Assert.areNotEqual(null, result.get('error'), 'Should have error message');
    }

    @isTest
    static void testCheckCalendarAccess_AutoDetect() {
        Test.setMock(HttpCalloutMock.class, new CalendarMock(200, getSampleCalendarResponse()));

        Test.startTest();
        // Pass null to trigger auto-detect
        Map<String, Object> result = AICalendarSyncController.checkCalendarAccess(null);
        Test.stopTest();

        // Should either find a provider or return not accessible
        Assert.areNotEqual(null, result.get('isAccessible'), 'Should have accessibility status');
    }

    @isTest
    static void testGetCalendarInfo_Success() {
        Test.setMock(HttpCalloutMock.class, new CalendarMock(200, getSampleCalendarResponse()));

        Test.startTest();
        Map<String, String> info = AICalendarSyncController.getCalendarInfo();
        Test.stopTest();

        Assert.areEqual('Calendar', info.get('name'), 'Calendar name should match');
    }

    @isTest
    static void testCalendarEventsResponse_Constructor() {
        AICalendarSyncController.CalendarEventsResponse response = new AICalendarSyncController.CalendarEventsResponse();

        Assert.areNotEqual(null, response.events, 'Events should be initialized');
        Assert.areNotEqual(null, response.importedEvents, 'ImportedEvents should be initialized');
        Assert.areEqual(false, response.isCalendarAccessible, 'Should default to false');
    }

    @isTest
    static void testImportedEventsMarking() {
        // Create an existing event owned by current user
        Event existingEvent = new Event(
            Subject = 'Existing Meeting',
            StartDateTime = DateTime.now().addDays(1),
            EndDateTime = DateTime.now().addDays(1).addHours(1),
            Calendar_Event_Id__c = 'ical-123',
            OwnerId = UserInfo.getUserId()
        );
        insert existingEvent;

        Test.setMock(HttpCalloutMock.class, new CalendarMock(200, getSampleEventsResponse()));

        Test.startTest();
        AICalendarSyncController.CalendarEventsResponse response = AICalendarSyncController.getCalendarEvents(
            '2024-12-01T00:00:00Z',
            '2024-12-31T23:59:59Z',
            50,
            'MICROSOFT_GRAPH',
            null
        );
        Test.stopTest();

        Assert.areEqual(1, response.importedEvents.size(), 'Should have 1 imported event in map');
        Assert.areEqual(true, response.events[0].isImported, 'Event should be marked as imported');
    }

    @isTest
    static void testGetCalendarEvents_DefaultProvider() {
        Test.setMock(HttpCalloutMock.class, new CalendarMock(200, getSampleEventsResponse()));

        Test.startTest();
        // Pass null provider to test default behavior
        AICalendarSyncController.CalendarEventsResponse response = AICalendarSyncController.getCalendarEvents(
            '2024-12-01T00:00:00Z',
            '2024-12-31T23:59:59Z',
            50,
            null,
            null
        );
        Test.stopTest();

        // Should default to MICROSOFT_GRAPH
        Assert.areEqual(true, response.isCalendarAccessible, 'Calendar should be accessible with default provider');
    }


    @isTest
    static void testGetCalendarEvents_WithSearch() {
        Test.setMock(HttpCalloutMock.class, new CalendarMock(200, getSampleEventsResponse()));

        Test.startTest();
        // Search for 'Sales' which matches the event subject "Sales Meeting"
        AICalendarSyncController.CalendarEventsResponse response = AICalendarSyncController.getCalendarEvents(
            '2024-12-01T00:00:00Z',
            '2024-12-31T23:59:59Z',
            50,
            'MICROSOFT_GRAPH',
            'Sales'
        );
        Test.stopTest();

        Assert.areEqual(true, response.isCalendarAccessible, 'Calendar should be accessible');
        Assert.areEqual(1, response.events.size(), 'Should return 1 event matching search term');
    }

    @isTest
    static void testGetCalendarEvents_WithSearch_NoMatch() {
        Test.setMock(HttpCalloutMock.class, new CalendarMock(200, getSampleEventsResponse()));

        Test.startTest();
        // Search for term that doesn't match any event
        AICalendarSyncController.CalendarEventsResponse response = AICalendarSyncController.getCalendarEvents(
            '2024-12-01T00:00:00Z',
            '2024-12-31T23:59:59Z',
            50,
            'MICROSOFT_GRAPH',
            'nonexistent'
        );
        Test.stopTest();

        Assert.areEqual(true, response.isCalendarAccessible, 'Calendar should be accessible');
        Assert.areEqual(0, response.events.size(), 'Should return 0 events when search term does not match');
    }
}