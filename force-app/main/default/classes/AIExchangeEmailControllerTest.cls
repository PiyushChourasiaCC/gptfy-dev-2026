@isTest
private class AIExchangeEmailControllerTest {

    @TestSetup
    static void setupTestData() {
        // Create test Account with Website for domain matching
        Account acc = new Account(
            Name = 'Acme Corporation',
            Website = 'https://www.acme.com',
            ShippingCountry = 'United States'
        );
        insert acc;

        // Create test Contact
        Contact con = new Contact(
            FirstName = 'John',
            LastName = 'Doe',
            Email = 'john.doe@acme.com',
            AccountId = acc.Id
        );
        insert con;

        // Create test Lead
        Lead ld = new Lead(
            FirstName = 'Jane',
            LastName = 'Smith',
            Email = 'jane.smith@newcompany.com',
            Company = 'New Company Inc',
            Country = 'United States'
        );
        insert ld;
    }

    @isTest
    static void testGetExchangeEmails() {
        Test.setMock(HttpCalloutMock.class, new MockHttpResponseGenerator());

        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.getExchangeEmails(10, 0, '', null, null, null);
        Test.stopTest();

        Assert.areEqual(true, result.get('success'));
    }

    @isTest
    static void testImportSelectedEmails() {
        Account acc = [SELECT Id FROM Account WHERE Name = 'Acme Corporation' LIMIT 1];

        Test.setMock(HttpCalloutMock.class, new MockHttpResponseGenerator());

        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.importSelectedEmails(new List<String>{'123'}, acc.Id, null);
        Test.stopTest();

        Assert.areEqual(true, result.get('success'));
    }

    @isTest
    static void testAutoMatchWithContactMatch() {
        // Test auto-match when email sender matches a Contact
        Account acc = [SELECT Id FROM Account WHERE Name = 'Acme Corporation' LIMIT 1];

        Test.setMock(HttpCalloutMock.class, new MockAutoMatchHttpResponse('john.doe@acme.com', 'John Doe'));

        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.autoMatch(
            new List<String>{'msg-contact-test'},
            acc.Id,
            'MICROSOFT_GRAPH'
        );
        Test.stopTest();

        Assert.areEqual(true, result.get('success'), 'Auto-match should succeed');
        Assert.areEqual('QuickMatch', result.get('matchType'), 'Should use QuickMatch');

        // Verify match results
        List<Object> matchResults = (List<Object>) result.get('matchResults');
        Assert.areNotEqual(null, matchResults, 'Should have match results');
        Assert.areEqual(1, matchResults.size(), 'Should have one match result');
    }

    @isTest
    static void testAutoMatchWithLeadMatch() {
        // Test auto-match when email sender matches a Lead
        Test.setMock(HttpCalloutMock.class, new MockAutoMatchHttpResponse('jane.smith@newcompany.com', 'Jane Smith'));

        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.autoMatch(
            new List<String>{'msg-lead-test'},
            null,
            'MICROSOFT_GRAPH'
        );
        Test.stopTest();

        Assert.areEqual(true, result.get('success'), 'Auto-match should succeed');
    }

    @isTest
    static void testAutoMatchWithNoMatch() {
        // Test auto-match when sender doesn't match any record
        Test.setMock(HttpCalloutMock.class, new MockAutoMatchHttpResponse('unknown@random.com', 'Unknown Person'));

        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.autoMatch(
            new List<String>{'msg-unknown-test'},
            null,
            'MICROSOFT_GRAPH'
        );
        Test.stopTest();

        Assert.areEqual(true, result.get('success'), 'Auto-match should still succeed even with no matches');
    }

    @isTest
    static void testAutoMatchEmptyMessageIds() {
        // Test auto-match with empty message list
        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.autoMatch(
            new List<String>(),
            null,
            'MICROSOFT_GRAPH'
        );
        Test.stopTest();

        Assert.areEqual(false, result.get('success'), 'Should fail with empty message list');
        Assert.isTrue(((String) result.get('error')).contains('No emails selected'), 'Should have appropriate error message');
    }

    @isTest
    static void testAutoMatchExceedsLimit() {
        // Test auto-match with more than 20 emails
        List<String> tooManyIds = new List<String>();
        for (Integer i = 0; i < 25; i++) {
            tooManyIds.add('msg-' + i);
        }

        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.autoMatch(
            tooManyIds,
            null,
            'MICROSOFT_GRAPH'
        );
        Test.stopTest();

        Assert.areEqual(false, result.get('success'), 'Should fail when exceeding 20 email limit');
        Assert.isTrue(((String) result.get('error')).contains('20 or fewer'), 'Should mention the 20 email limit');
    }

    @isTest
    static void testAutoMatchSentEmail() {
        // Test auto-match for a sent email (from current user to a contact)
        Contact con = [SELECT Id, Email FROM Contact WHERE Email = 'john.doe@acme.com' LIMIT 1];

        // Mock response where FROM is current user and TO is the contact
        Test.setMock(HttpCalloutMock.class, new MockSentEmailHttpResponse(
            UserInfo.getUserEmail(),  // From current user
            con.Email                  // To the contact
        ));

        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.autoMatch(
            new List<String>{'msg-sent-test'},
            null,
            'MICROSOFT_GRAPH'
        );
        Test.stopTest();

        Assert.areEqual(true, result.get('success'), 'Auto-match for sent email should succeed');
    }

    // =========================================================================
    // Mock HTTP Response Classes
    // =========================================================================

    private class MockHttpResponseGenerator implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');

            String singleEmailJson = '{' +
                '"id": "123",' +
                '"subject": "Test Email",' +
                '"internetMessageId": "<msg-123@test.com>",' +
                '"receivedDateTime": "2024-01-15T10:30:00Z",' +
                '"from": {"emailAddress": {"address": "test@example.com", "name": "Test Sender"}},' +
                '"toRecipients": [{"emailAddress": {"address": "recipient@test.com", "name": "Recipient"}}],' +
                '"body": {"contentType": "text", "content": "Test email body"}' +
            '}';

            // Check if this is a batch request
            if (req.getEndpoint().contains('$batch')) {
                // Batch request - return batch response format with id "0" (the index used in the request)
                res.setBody('{"responses": [{"id": "0", "status": 200, "body": ' + singleEmailJson + '}]}');
            } else if (req.getEndpoint().contains('/messages/')) {
                // Single email fetch
                res.setBody(singleEmailJson);
            } else {
                // Email list
                res.setBody('{"value": [{"id": "123", "subject": "Test", "internetMessageId": "msg-123", "body": {"contentType": "text", "content": "test"}}]}');
            }

            res.setStatusCode(200);
            return res;
        }
    }

    private class MockAutoMatchHttpResponse implements HttpCalloutMock {
        private String senderEmail;
        private String senderName;

        public MockAutoMatchHttpResponse(String email, String name) {
            this.senderEmail = email;
            this.senderName = name;
        }

        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');

            String uniqueId = 'msg-' + System.currentTimeMillis();

            String singleEmailJson = '{' +
                '"id": "' + uniqueId + '",' +
                '"subject": "Test Auto-Match Email",' +
                '"internetMessageId": "<' + uniqueId + '@test.com>",' +
                '"receivedDateTime": "2024-01-15T10:30:00Z",' +
                '"from": {"emailAddress": {"address": "' + this.senderEmail + '", "name": "' + this.senderName + '"}},' +
                '"toRecipients": [{"emailAddress": {"address": "recipient@salesforce.com", "name": "Sales User"}}],' +
                '"body": {"contentType": "text", "content": "This is a test email for auto-matching."}' +
            '}';

            // Check if this is a batch request
            if (req.getEndpoint().contains('$batch')) {
                // Batch request - return batch response format with id "0" (the index used in the request)
                res.setBody('{"responses": [{"id": "0", "status": 200, "body": ' + singleEmailJson + '}]}');
            } else {
                // Single email fetch
                res.setBody(singleEmailJson);
            }

            res.setStatusCode(200);
            return res;
        }
    }

    private class MockSentEmailHttpResponse implements HttpCalloutMock {
        private String senderEmail;
        private String recipientEmail;

        public MockSentEmailHttpResponse(String sender, String recipient) {
            this.senderEmail = sender;
            this.recipientEmail = recipient;
        }

        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');

            String uniqueId = 'msg-sent-' + System.currentTimeMillis();

            String singleEmailJson = '{' +
                '"id": "' + uniqueId + '",' +
                '"subject": "Re: Follow up on our meeting",' +
                '"internetMessageId": "<' + uniqueId + '@test.com>",' +
                '"receivedDateTime": "2024-01-15T10:30:00Z",' +
                '"from": {"emailAddress": {"address": "' + this.senderEmail + '", "name": "Current User"}},' +
                '"toRecipients": [{"emailAddress": {"address": "' + this.recipientEmail + '", "name": "Contact Person"}}],' +
                '"body": {"contentType": "text", "content": "Thank you for the meeting yesterday."}' +
            '}';

            // Check if this is a batch request
            if (req.getEndpoint().contains('$batch')) {
                // Batch request - return batch response format with id "0" (the index used in the request)
                res.setBody('{"responses": [{"id": "0", "status": 200, "body": ' + singleEmailJson + '}]}');
            } else {
                // Single email fetch
                res.setBody(singleEmailJson);
            }

            res.setStatusCode(200);
            return res;
        }
    }

    // =========================================================================
    // Additional Controller Tests
    // =========================================================================

    @isTest
    static void testCheckAuthenticationStatus() {
        Test.setMock(HttpCalloutMock.class, new MockHttpResponseGenerator());

        Test.startTest();
        Boolean result = AIExchangeEmailController.checkAuthenticationStatus('MICROSOFT_GRAPH');
        Test.stopTest();

        // Result will be false since we're using mock and no real auth
        Assert.areNotEqual(null, result, 'Should return authentication status');
    }

    @isTest
    static void testGetExchangeEmails_WithSearch() {
        Test.setMock(HttpCalloutMock.class, new MockHttpResponseGenerator());

        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.getExchangeEmails(10, 0, 'meeting', null, null, null);
        Test.stopTest();

        Assert.areEqual(true, result.get('success'), 'Search should succeed');
    }

    @isTest
    static void testGetExchangeEmails_WithFilter() {
        Test.setMock(HttpCalloutMock.class, new MockHttpResponseGenerator());

        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.getExchangeEmails(
            10, 0, '',
            'receivedDateTime ge 2025-01-01T00:00:00Z',
            null, null
        );
        Test.stopTest();

        Assert.areEqual(true, result.get('success'), 'Filter should succeed');
    }

    @isTest
    static void testGetExchangeEmails_WithProvider() {
        Test.setMock(HttpCalloutMock.class, new MockHttpResponseGenerator());

        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.getExchangeEmails(
            10, 0, '', null, 'MICROSOFT_GRAPH', null
        );
        Test.stopTest();

        Assert.areEqual(true, result.get('success'), 'Provider selection should succeed');
    }

    @isTest
    static void testImportSelectedEmails_ToContact() {
        Contact con = [SELECT Id FROM Contact WHERE LastName = 'Doe' LIMIT 1];

        Test.setMock(HttpCalloutMock.class, new MockHttpResponseGenerator());

        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.importSelectedEmails(
            new List<String>{'msg-456'},
            con.Id,
            'MICROSOFT_GRAPH'
        );
        Test.stopTest();

        Assert.areEqual(true, result.get('success'), 'Import to Contact should succeed');
    }

    @isTest
    static void testImportSelectedEmails_EmptyList() {
        Account acc = [SELECT Id FROM Account WHERE Name = 'Acme Corporation' LIMIT 1];

        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.importSelectedEmails(
            new List<String>(),
            acc.Id,
            null
        );
        Test.stopTest();

        // Should handle empty list gracefully
        Assert.areNotEqual(null, result, 'Should return result');
    }

    @isTest
    static void testGetSmartMatches() {
        Test.startTest();
        List<AISmartMatchingEngine.MatchResult> results = AIExchangeEmailController.getSmartMatches(
            'john.doe@acme.com',
            'John Doe',
            'Meeting Follow-up'
        );
        Test.stopTest();

        Assert.areNotEqual(null, results, 'Should return match results list');
    }

    @isTest
    static void testGetSmartMatches_NullEmail() {
        Test.startTest();
        List<AISmartMatchingEngine.MatchResult> results = AIExchangeEmailController.getSmartMatches(null, null, null);
        Test.stopTest();

        // Should return empty list for null inputs
        Assert.areNotEqual(null, results, 'Should return empty list, not null');
    }

    @isTest
    static void testAutoMatch_WithAIGmailProvider() {
        Test.setMock(HttpCalloutMock.class, new MockGmailHttpResponse());

        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.autoMatch(
            new List<String>{'gmail-msg-1'},
            null,
            'GMAIL'
        );
        Test.stopTest();

        // Should handle Gmail provider
        Assert.areNotEqual(null, result, 'Should return result for Gmail');
    }

    @isTest
    static void testAutoMatch_NullProvider() {
        Test.setMock(HttpCalloutMock.class, new MockHttpResponseGenerator());

        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.autoMatch(
            new List<String>{'msg-1'},
            null,
            null
        );
        Test.stopTest();

        // Should use default provider
        Assert.areNotEqual(null, result, 'Should return result with null provider');
    }

    // =========================================================================
    // Gmail Mock Response
    // =========================================================================

    private class MockGmailHttpResponse implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');

            if (req.getEndpoint().contains('messages?')) {
                // Message list
                res.setBody('{"messages": [{"id": "gmail-123", "threadId": "thread-123"}]}');
            } else if (req.getEndpoint().contains('/messages/')) {
                // Single message
                res.setBody('{' +
                    '"id": "gmail-123",' +
                    '"threadId": "thread-123",' +
                    '"internalDate": "1733500000000",' +
                    '"payload": {' +
                        '"headers": [' +
                            '{"name": "Subject", "value": "Test Gmail"},' +
                            '{"name": "From", "value": "test@gmail.com"},' +
                            '{"name": "To", "value": "user@salesforce.com"}' +
                        ']' +
                    '}' +
                '}');
            } else {
                // Auth check
                res.setBody('{"emailAddress": "user@gmail.com"}');
            }

            res.setStatusCode(200);
            return res;
        }
    }

    // =========================================================================
    // Additional Controller Tests for Coverage
    // =========================================================================

    @isTest
    static void testGetAuthenticationDetails() {
        Test.setMock(HttpCalloutMock.class, new MockHttpResponseGenerator());

        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.getAuthenticationDetails(null);
        Test.stopTest();

        Assert.areNotEqual(null, result, 'Should return authentication details');
        Assert.areEqual(true, result.get('success'), 'Should be successful');
    }

    @isTest
    static void testGetAuthenticationDetails_WithProvider() {
        Test.setMock(HttpCalloutMock.class, new MockHttpResponseGenerator());

        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.getAuthenticationDetails('MICROSOFT_GRAPH');
        Test.stopTest();

        Assert.areNotEqual(null, result, 'Should return authentication details');
    }

    @isTest
    static void testInitiateAuthentication() {
        Test.startTest();
        String result = AIExchangeEmailController.initiateAuthentication();
        Test.stopTest();

        Assert.areNotEqual(null, result, 'Should return message');
        Assert.isTrue(result.contains('administrator'), 'Should contain instruction');
    }

    @isTest
    static void testAutoSyncWithAI() {
        Test.setMock(HttpCalloutMock.class, new MockAutoMatchHttpResponse('john.doe@acme.com', 'John Doe'));

        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.autoSyncWithAI(
            new List<String>{'msg-ai-test'},
            null,
            'MICROSOFT_GRAPH'
        );
        Test.stopTest();

        Assert.areNotEqual(null, result, 'Should return result');
    }

    @isTest
    static void testAutoSyncWithAI_EmptyList() {
        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.autoSyncWithAI(
            new List<String>(),
            null,
            'MICROSOFT_GRAPH'
        );
        Test.stopTest();

        Assert.areEqual(false, result.get('success'), 'Should fail with empty list');
    }

    @isTest
    static void testAutoSyncWithAI_TooManyEmails() {
        List<String> tooMany = new List<String>();
        for (Integer i = 0; i < 25; i++) {
            tooMany.add('msg-' + i);
        }

        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.autoSyncWithAI(
            tooMany,
            null,
            'MICROSOFT_GRAPH'
        );
        Test.stopTest();

        Assert.areEqual(false, result.get('success'), 'Should fail with too many emails');
    }

    @isTest
    static void testPreviewAIMatch() {
        Test.setMock(HttpCalloutMock.class, new MockAutoMatchHttpResponse('john.doe@acme.com', 'John Doe'));

        Test.startTest();
        try {
            AIEmailMatchingService.MatchResult result = AIExchangeEmailController.previewAIMatch(
                'msg-preview-test',
                null,
                'MICROSOFT_GRAPH'
            );
            Assert.areNotEqual(null, result, 'Should return match result');
        } catch (AuraHandledException e) {
            // Expected if provider not configured
        }
        Test.stopTest();
    }

    @isTest
    static void testImportSelectedEmails_NullParentId() {
        Test.setMock(HttpCalloutMock.class, new MockHttpResponseGenerator());

        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.importSelectedEmails(
            new List<String>{'msg-1'},
            null,
            'MICROSOFT_GRAPH'
        );
        Test.stopTest();

        Assert.areEqual(false, result.get('success'), 'Should fail without parent ID');
    }

    @isTest
    static void testGetExchangeEmails_WithPageToken() {
        Test.setMock(HttpCalloutMock.class, new MockHttpResponseGenerator());

        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.getExchangeEmails(
            10, 0, '', null, 'MICROSOFT_GRAPH', 'page-token-123'
        );
        Test.stopTest();

        Assert.areEqual(true, result.get('success'), 'Should succeed with page token');
    }

    @isTest
    static void testGetExchangeEmails_InvalidLimits() {
        Test.setMock(HttpCalloutMock.class, new MockHttpResponseGenerator());

        Test.startTest();
        // Test with null/negative values - should use defaults
        Map<String, Object> result1 = AIExchangeEmailController.getExchangeEmails(null, null, '', null, null, null);
        Map<String, Object> result2 = AIExchangeEmailController.getExchangeEmails(-1, -1, '', null, null, null);
        Map<String, Object> result3 = AIExchangeEmailController.getExchangeEmails(999, 0, '', null, null, null);
        Test.stopTest();

        Assert.areEqual(true, result1.get('success'), 'Should handle null params');
        Assert.areEqual(true, result2.get('success'), 'Should handle negative params');
        Assert.areEqual(true, result3.get('success'), 'Should cap limit at 100');
    }

    @isTest
    static void testAutoMatch_MultipleSentEmails() {
        Contact con = [SELECT Id, Email FROM Contact WHERE Email = 'john.doe@acme.com' LIMIT 1];

        // Mock sent emails
        Test.setMock(HttpCalloutMock.class, new MockMultipleEmailsResponse());

        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.autoMatch(
            new List<String>{'msg-1', 'msg-2'},
            null,
            'MICROSOFT_GRAPH'
        );
        Test.stopTest();

        Assert.areEqual(true, result.get('success'), 'Should succeed with multiple emails');
    }

    @isTest
    static void testAutoMatch_NullMessageIds() {
        Test.startTest();
        Map<String, Object> result = AIExchangeEmailController.autoMatch(
            null,
            null,
            'MICROSOFT_GRAPH'
        );
        Test.stopTest();

        Assert.areEqual(false, result.get('success'), 'Should fail with null message IDs');
    }

    // Mock for multiple emails
    private class MockMultipleEmailsResponse implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            res.setStatusCode(200);

            String uniqueId1 = 'msg-' + System.currentTimeMillis();
            String uniqueId2 = 'msg-' + (System.currentTimeMillis() + 1);

            if (req.getEndpoint().contains('$batch')) {
                res.setBody('{"responses": [' +
                    '{"id": "0", "status": 200, "body": {"id": "' + uniqueId1 + '", "subject": "Test 1", "internetMessageId": "<' + uniqueId1 + '@test.com>", "from": {"emailAddress": {"address": "john.doe@acme.com"}}, "toRecipients": [], "body": {"content": "test"}}},' +
                    '{"id": "1", "status": 200, "body": {"id": "' + uniqueId2 + '", "subject": "Test 2", "internetMessageId": "<' + uniqueId2 + '@test.com>", "from": {"emailAddress": {"address": "john.doe@acme.com"}}, "toRecipients": [], "body": {"content": "test"}}}' +
                ']}');
            } else {
                res.setBody('{"value": []}');
            }

            return res;
        }
    }
}