/**
 * Test class for AIOutlookFetchService
 * Tests direct Microsoft Graph API calls using access token
 * 
 * @author GPTfy
 * @date 2026-01-16
 */
@isTest
private class AIOutlookFetchServiceTest {
    
    private static final String MOCK_ACCESS_TOKEN = 'mock_access_token_12345';
    
    // ========================================================================
    // USER EMAIL TESTS
    // ========================================================================
    
    @isTest
    static void testGetUserEmail_Success() {
        // Setup mock
        Test.setMock(HttpCalloutMock.class, new MockGraphUserResponse());
        
        Test.startTest();
        String email = AIOutlookFetchService.getUserEmail(MOCK_ACCESS_TOKEN);
        Test.stopTest();
        
        Assert.areEqual('user@example.com', email, 'Should return user email');
    }
    
    @isTest
    static void testGetUserEmail_BlankToken() {
        Test.startTest();
        try {
            AIOutlookFetchService.getUserEmail('');
            Assert.fail('Should throw exception for blank token');
        } catch (AIOutlookFetchService.OutlookFetchException e) {
            Assert.isTrue(e.getMessage().contains('Access token is required'), 'Should indicate token required');
        }
        Test.stopTest();
    }
    
    @isTest
    static void testGetUserEmail_ApiError() {
        Test.setMock(HttpCalloutMock.class, new MockErrorResponse(401));
        
        Test.startTest();
        try {
            AIOutlookFetchService.getUserEmail(MOCK_ACCESS_TOKEN);
            Assert.fail('Should throw exception for API error');
        } catch (AIOutlookFetchService.OutlookFetchException e) {
            Assert.isTrue(e.getMessage().contains('Failed to get user profile'), 'Should indicate failure');
        }
        Test.stopTest();
    }
    
    // ========================================================================
    // EMAIL FETCH TESTS
    // ========================================================================
    
    @isTest
    static void testFetchInboxEmails_Success() {
        Test.setMock(HttpCalloutMock.class, new MockEmailsResponse());
        
        Test.startTest();
        List<Map<String, Object>> emails = AIOutlookFetchService.fetchInboxEmails(
            MOCK_ACCESS_TOKEN,
            DateTime.now().addDays(-7),
            DateTime.now(),
            50
        );
        Test.stopTest();
        
        Assert.areEqual(2, emails.size(), 'Should return 2 emails');
        Assert.areEqual('Test Subject 1', emails[0].get('subject'), 'Should have correct subject');
    }
    
    @isTest
    static void testFetchSentEmails_Success() {
        Test.setMock(HttpCalloutMock.class, new MockEmailsResponse());
        
        Test.startTest();
        List<Map<String, Object>> emails = AIOutlookFetchService.fetchSentEmails(
            MOCK_ACCESS_TOKEN,
            DateTime.now().addDays(-7),
            DateTime.now(),
            50
        );
        Test.stopTest();
        
        Assert.areEqual(2, emails.size(), 'Should return 2 emails');
    }
    
    @isTest
    static void testFetchInboxEmails_BlankToken() {
        Test.startTest();
        try {
            AIOutlookFetchService.fetchInboxEmails(
                '',
                DateTime.now().addDays(-7),
                DateTime.now(),
                50
            );
            Assert.fail('Should throw exception for blank token');
        } catch (AIOutlookFetchService.OutlookFetchException e) {
            Assert.isTrue(e.getMessage().contains('Access token is required'), 'Should indicate token required');
        }
        Test.stopTest();
    }
    
    @isTest
    static void testFetchInboxEmails_DefaultMaxResults() {
        Test.setMock(HttpCalloutMock.class, new MockEmailsResponse());
        
        Test.startTest();
        List<Map<String, Object>> emails = AIOutlookFetchService.fetchInboxEmails(
            MOCK_ACCESS_TOKEN,
            DateTime.now().addDays(-7),
            DateTime.now(),
            null // Should default to 50
        );
        Test.stopTest();
        
        Assert.areEqual(2, emails.size(), 'Should return emails');
    }
    
    // ========================================================================
    // EMAIL BATCH TESTS
    // ========================================================================
    
    @isTest
    static void testGetEmailDetailsBatch_Success() {
        Test.setMock(HttpCalloutMock.class, new MockBatchResponse());
        
        List<String> messageIds = new List<String>{ 'msg1', 'msg2' };
        
        Test.startTest();
        List<Map<String, Object>> emails = AIOutlookFetchService.getEmailDetailsBatch(
            MOCK_ACCESS_TOKEN,
            messageIds
        );
        Test.stopTest();
        
        Assert.areEqual(2, emails.size(), 'Should return 2 emails');
    }
    
    @isTest
    static void testGetEmailDetailsBatch_EmptyList() {
        Test.startTest();
        List<Map<String, Object>> emails = AIOutlookFetchService.getEmailDetailsBatch(
            MOCK_ACCESS_TOKEN,
            new List<String>()
        );
        Test.stopTest();
        
        Assert.isTrue(emails.isEmpty(), 'Should return empty list');
    }
    
    @isTest
    static void testGetEmailDetailsBatch_BlankToken() {
        Test.startTest();
        List<Map<String, Object>> emails = AIOutlookFetchService.getEmailDetailsBatch(
            '',
            new List<String>{ 'msg1' }
        );
        Test.stopTest();
        
        Assert.isTrue(emails.isEmpty(), 'Should return empty list for blank token');
    }
    
    // ========================================================================
    // CALENDAR TESTS
    // ========================================================================
    
    @isTest
    static void testFetchCalendarEvents_Success() {
        Test.setMock(HttpCalloutMock.class, new MockCalendarResponse());
        
        Test.startTest();
        List<Map<String, Object>> events = AIOutlookFetchService.fetchCalendarEvents(
            MOCK_ACCESS_TOKEN,
            DateTime.now().addDays(-7),
            DateTime.now().addDays(30),
            50
        );
        Test.stopTest();
        
        Assert.areEqual(2, events.size(), 'Should return 2 events');
    }
    
    @isTest
    static void testFetchCalendarEvents_BlankToken() {
        Test.startTest();
        try {
            AIOutlookFetchService.fetchCalendarEvents(
                '',
                DateTime.now().addDays(-7),
                DateTime.now().addDays(30),
                50
            );
            Assert.fail('Should throw exception for blank token');
        } catch (AIOutlookFetchService.OutlookFetchException e) {
            Assert.isTrue(e.getMessage().contains('Access token is required'), 'Should indicate token required');
        }
        Test.stopTest();
    }
    
    // ========================================================================
    // TASK TESTS
    // ========================================================================
    
    @isTest
    static void testFetchTaskLists_Success() {
        Test.setMock(HttpCalloutMock.class, new MockTaskListsResponse());
        
        Test.startTest();
        List<Map<String, Object>> taskLists = AIOutlookFetchService.fetchTaskLists(MOCK_ACCESS_TOKEN);
        Test.stopTest();
        
        Assert.areEqual(2, taskLists.size(), 'Should return 2 task lists');
    }
    
    @isTest
    static void testFetchTaskLists_BlankToken() {
        Test.startTest();
        try {
            AIOutlookFetchService.fetchTaskLists('');
            Assert.fail('Should throw exception for blank token');
        } catch (AIOutlookFetchService.OutlookFetchException e) {
            Assert.isTrue(e.getMessage().contains('Access token is required'), 'Should indicate token required');
        }
        Test.stopTest();
    }
    
    @isTest
    static void testFetchTasks_Success() {
        Test.setMock(HttpCalloutMock.class, new MockTasksResponse());
        
        Test.startTest();
        List<Map<String, Object>> tasks = AIOutlookFetchService.fetchTasks(
            MOCK_ACCESS_TOKEN,
            50,
            false
        );
        Test.stopTest();
        
        Assert.isFalse(tasks.isEmpty(), 'Should return tasks');
    }
    
    @isTest
    static void testFetchTasks_BlankToken() {
        Test.startTest();
        try {
            AIOutlookFetchService.fetchTasks('', 50, false);
            Assert.fail('Should throw exception for blank token');
        } catch (AIOutlookFetchService.OutlookFetchException e) {
            Assert.isTrue(e.getMessage().contains('Access token is required'), 'Should indicate token required');
        }
        Test.stopTest();
    }
    
    // ========================================================================
    // MOCK HTTP CLASSES
    // ========================================================================
    
    private class MockGraphUserResponse implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"userPrincipalName":"user@example.com","mail":"user@example.com","displayName":"Test User"}');
            return res;
        }
    }
    
    private class MockEmailsResponse implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"value":[{"id":"msg1","subject":"Test Subject 1","internetMessageId":"<test1@example.com>"},{"id":"msg2","subject":"Test Subject 2","internetMessageId":"<test2@example.com>"}]}');
            return res;
        }
    }
    
    private class MockBatchResponse implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"responses":[{"id":"0","status":200,"body":{"id":"msg1","subject":"Test 1","body":{"content":"Body 1"}}},{"id":"1","status":200,"body":{"id":"msg2","subject":"Test 2","body":{"content":"Body 2"}}}]}');
            return res;
        }
    }
    
    private class MockCalendarResponse implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"value":[{"id":"evt1","subject":"Meeting 1","iCalUId":"ical1"},{"id":"evt2","subject":"Meeting 2","iCalUId":"ical2"}]}');
            return res;
        }
    }
    
    private class MockTaskListsResponse implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"value":[{"id":"list1","displayName":"Tasks"},{"id":"list2","displayName":"Work"}]}');
            return res;
        }
    }
    
    private class MockTasksResponse implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            // Return task lists first, then tasks
            if (req.getEndpoint().contains('/tasks')) {
                res.setBody('{"value":[{"id":"task1","title":"Task 1","status":"notStarted"},{"id":"task2","title":"Task 2","status":"inProgress"}]}');
            } else {
                res.setBody('{"value":[{"id":"list1","displayName":"Tasks"}]}');
            }
            return res;
        }
    }
    
    private class MockErrorResponse implements HttpCalloutMock {
        private Integer statusCode;
        
        public MockErrorResponse(Integer statusCode) {
            this.statusCode = statusCode;
        }
        
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(statusCode);
            res.setBody('{"error":{"code":"Unauthorized","message":"Invalid token"}}');
            return res;
        }
    }
}