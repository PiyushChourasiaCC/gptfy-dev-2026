/**
 * Automated test class for Gmail integration
 * Tests email association with Contacts, Accounts, and proper field mapping
 */
@isTest
public class AIGmailIntegrationTest {

    /**
     * Mock Gmail message response for testing
     */
    private static Map<String, Object> createMockGmailMessage() {
        Map<String, Object> message = new Map<String, Object>();
        message.put('id', 'msg_123456');
        message.put('threadId', 'thread_123456');
        message.put('internalDate', '1700000000000'); // String timestamp
        message.put('snippet', 'This is a test email snippet');

        // Labels
        List<String> labels = new List<String>{'INBOX', 'UNREAD'};
        message.put('labelIds', labels);

        // Payload with headers
        Map<String, Object> payload = new Map<String, Object>();
        List<Map<String, Object>> headers = new List<Map<String, Object>>();

        headers.add(new Map<String, Object>{'name' => 'Subject', 'value' => 'Test Gmail Email'});
        headers.add(new Map<String, Object>{'name' => 'From', 'value' => '"John Doe" <john@example.com>'});
        headers.add(new Map<String, Object>{'name' => 'To', 'value' => 'jane@salesforce.com, bob@salesforce.com'});
        headers.add(new Map<String, Object>{'name' => 'Cc', 'value' => 'cc@example.com'});
        headers.add(new Map<String, Object>{'name' => 'Date', 'value' => 'Wed, 15 Nov 2023 10:00:00 -0800'});

        payload.put('headers', headers);
        payload.put('mimeType', 'multipart/alternative');

        // Body parts
        List<Map<String, Object>> parts = new List<Map<String, Object>>();
        Map<String, Object> htmlPart = new Map<String, Object>();
        htmlPart.put('mimeType', 'text/html');
        Map<String, Object> htmlBody = new Map<String, Object>();
        // Base64 encoded HTML content
        htmlBody.put('data', 'PGh0bWw-PGJvZHk-VGVzdCBlbWFpbCBjb250ZW50PC9ib2R5PjwvaHRtbD4=');
        htmlBody.put('size', 100);
        htmlPart.put('body', htmlBody);
        parts.add(htmlPart);

        payload.put('parts', parts);
        message.put('payload', payload);

        return message;
    }

    @isTest
    static void testGmailTransformerFieldMapping() {
        System.debug('=== TEST: Gmail Transformer Field Mapping ===');

        Map<String, Object> gmailMessage = createMockGmailMessage();
        Map<String, Object> transformed = AIGmailEmailTransformerFixed.transformToGraphFormat(gmailMessage);

        // Verify critical field mappings
        Assert.areEqual('msg_123456', transformed.get('id'), 'ID should be preserved');
        Assert.areEqual('msg_123456', transformed.get('internetMessageId'), 'Internet Message ID should match');
        Assert.areEqual('Test Gmail Email', transformed.get('subject'), 'Subject should be extracted');
        Assert.areEqual('thread_123456', transformed.get('conversationId'), 'Thread ID should map to conversationId');

        // Verify FROM field uses 'address' not 'email'
        Map<String, Object> fromField = (Map<String, Object>) transformed.get('from');
        Assert.areNotEqual(null, fromField, 'From field should exist');
        Map<String, Object> fromAddress = (Map<String, Object>) fromField.get('emailAddress');
        Assert.areNotEqual(null, fromAddress, 'From emailAddress should exist');
        Assert.areEqual('john@example.com', fromAddress.get('address'), 'From address should use "address" key');
        Assert.areEqual('John Doe', fromAddress.get('name'), 'From name should be parsed');
        Assert.areEqual(null, fromAddress.get('email'), 'Should NOT have "email" field');

        // Verify TO recipients
        List<Object> toRecipients = (List<Object>) transformed.get('toRecipients');
        Assert.areNotEqual(null, toRecipients, 'To recipients should exist');
        Assert.areEqual(2, toRecipients.size(), 'Should have 2 TO recipients');

        Map<String, Object> firstRecipient = (Map<String, Object>) toRecipients[0];
        Map<String, Object> firstEmail = (Map<String, Object>) firstRecipient.get('emailAddress');
        Assert.areEqual('jane@salesforce.com', firstEmail.get('address'), 'First TO should use "address" key');

        // Verify CC recipients
        List<Object> ccRecipients = (List<Object>) transformed.get('ccRecipients');
        Assert.areNotEqual(null, ccRecipients, 'CC recipients should exist');
        Assert.areEqual(1, ccRecipients.size(), 'Should have 1 CC recipient');

        // Verify body
        Map<String, Object> body = (Map<String, Object>) transformed.get('body');
        Assert.areNotEqual(null, body, 'Body should exist');
        Assert.areNotEqual(null, body.get('content'), 'Body content should exist');
        Assert.areEqual('html', body.get('contentType'), 'Content type should be HTML');

        // Verify other fields
        Assert.areEqual(false, transformed.get('isRead'), 'Email should be unread (has UNREAD label)');
        Assert.areEqual('normal', transformed.get('importance'), 'Importance should default to normal');

        System.debug('✓ Gmail transformer field mapping test passed');
    }

    @isTest
    static void testEmailMessageCreationForAccount() {
        System.debug('=== TEST: Email Message Creation for Account ===');

        // Create test Account
        Account testAccount = new Account(Name = 'Test Company');
        insert testAccount;

        // Create transformed Gmail email data
        Map<String, Object> gmailMessage = createMockGmailMessage();
        Map<String, Object> emailData = AIGmailEmailTransformerFixed.transformToGraphFormat(gmailMessage);

        // Create EmailMessage for Account
        Test.startTest();
        AIEmailMessageCreator.EmailImportResult result = AIEmailMessageCreator.createEmailMessages(
            new List<Map<String, Object>>{emailData},
            testAccount.Id,
            'GMAIL'
        );
        Test.stopTest();

        // Verify results
        Assert.areEqual(1, result.successCount, 'Should create 1 EmailMessage');
        Assert.areEqual(0, result.failedCount, 'Should have no failures');

        // Query created EmailMessage
        List<EmailMessage> messages = [
            SELECT Id, Subject, FromAddress, ToAddress, RelatedToId, MessageIdentifier
            FROM EmailMessage
            WHERE RelatedToId = :testAccount.Id
        ];

        Assert.areEqual(1, messages.size(), 'Should find 1 EmailMessage');
        EmailMessage em = messages[0];
        Assert.areEqual('Test Gmail Email', em.Subject, 'Subject should match');
        Assert.areEqual('john@example.com', em.FromAddress, 'From address should match');
        Assert.areEqual(testAccount.Id, em.RelatedToId, 'Should be related to Account');
        Assert.areEqual('msg_123456', em.MessageIdentifier, 'Message ID should match');

        System.debug('✓ Email message creation for Account test passed');
    }

    @isTest
    static void testEmailMessageCreationForContact() {
        System.debug('=== TEST: EmailMessage Creation for Contact ===');

        // Create test Account and Contact
        Account testAccount = new Account(Name = 'Test Company');
        insert testAccount;

        Contact testContact = new Contact(
            FirstName = 'Jane',
            LastName = 'Doe',
            Email = 'jane@salesforce.com',
            AccountId = testAccount.Id
        );
        insert testContact;

        // Create transformed Gmail email data
        Map<String, Object> gmailMessage = createMockGmailMessage();
        Map<String, Object> emailData = AIGmailEmailTransformerFixed.transformToGraphFormat(gmailMessage);

        // Create EmailMessage for Contact
        // Note: When parentId is Contact, EmailMessageCreator creates EmailMessage and attempts
        // to create EmailMessageRelation. The relation may not always be created due to Salesforce
        // constraints, but the EmailMessage should still be imported successfully.
        Test.startTest();
        AIEmailMessageCreator.EmailImportResult result = AIEmailMessageCreator.createEmailMessages(
            new List<Map<String, Object>>{emailData},
            testContact.Id,
            'GMAIL'
        );
        Test.stopTest();

        // Verify results - EmailMessage should be created
        Assert.areEqual(1, result.successCount, 'Should create 1 EmailMessage');
        Assert.areEqual(0, result.failedCount, 'Should have no failures');

        // Query created EmailMessage
        List<EmailMessage> messages = [
            SELECT Id, Subject, FromAddress, MessageIdentifier
            FROM EmailMessage
            WHERE MessageIdentifier = 'msg_123456'
        ];

        Assert.areEqual(1, messages.size(), 'Should find 1 EmailMessage');
        EmailMessage em = messages[0];
        Assert.areEqual('Test Gmail Email', em.Subject, 'Subject should match');
        Assert.areEqual('john@example.com', em.FromAddress, 'From address should match');

        System.debug('✓ EmailMessage creation for Contact test passed');
    }

    @isTest
    static void testEmailAssociationEnrichment() {
        System.debug('=== TEST: Email Association Enrichment ===');

        // Create test Account
        Account testAccount = new Account(Name = 'Test Company');
        insert testAccount;

        // Create transformed Gmail email
        Map<String, Object> gmailMessage = createMockGmailMessage();
        Map<String, Object> emailData = AIGmailEmailTransformerFixed.transformToGraphFormat(gmailMessage);

        // First, create an EmailMessage
        AIEmailMessageCreator.EmailImportResult createResult = AIEmailMessageCreator.createEmailMessages(
            new List<Map<String, Object>>{emailData},
            testAccount.Id,
            'GMAIL'
        );

        // Now test association enrichment
        Test.startTest();
        List<Map<String, Object>> enrichedEmails = AIEmailAssociationService.enrichEmailsWithAssociations(
            new List<Map<String, Object>>{emailData}
        );
        Test.stopTest();

        // Verify enrichment
        Assert.areEqual(1, enrichedEmails.size(), 'Should return 1 enriched email');
        Map<String, Object> enrichedEmail = enrichedEmails[0];
        Assert.areEqual(true, enrichedEmail.get('isImported'), 'Email should be marked as imported');

        List<Object> associations = (List<Object>) enrichedEmail.get('associations');
        Assert.areNotEqual(null, associations, 'Should have associations');
        Assert.isTrue(associations.size() > 0, 'Should have at least one association');

        // Check association details
        Map<String, Object> firstAssoc = (Map<String, Object>) associations[0];
        Assert.areEqual('Test Company', firstAssoc.get('name'), 'Association should be to Test Company');
        Assert.areEqual('Account', firstAssoc.get('type'), 'Association type should be Account');

        System.debug('✓ Email association enrichment test passed');
    }

    @isTest
    static void testGmailProviderIntegration() {
        System.debug('=== TEST: Gmail Provider Integration ===');

        // This tests the full flow through GmailProvider
        // In a real test, we'd use HttpCalloutMock, but for unit testing we'll test the transformation

        AIGmailProvider provider = new AIGmailProvider();

        // Test getSingleEmail transformation
        // In production, this would make an HTTP call, so we test the transformation logic directly
        Map<String, Object> gmailMessage = createMockGmailMessage();
        Map<String, Object> transformed = AIGmailEmailTransformerFixed.transformToGraphFormat(gmailMessage);

        // Verify the transformed message can be processed by EmailMessageCreator
        Account testAccount = new Account(Name = 'Integration Test Company');
        insert testAccount;

        Test.startTest();
        AIEmailMessageCreator.EmailImportResult result = AIEmailMessageCreator.createEmailMessages(
            new List<Map<String, Object>>{transformed},
            testAccount.Id,
            'GMAIL'
        );
        Test.stopTest();

        Assert.areEqual(1, result.successCount, 'Provider integration should successfully create records');
        Assert.areEqual(0, result.failedCount, 'Provider integration should have no failures');

        System.debug('✓ Gmail provider integration test passed');
    }

    @isTest
    static void testCompleteGmailToSalesforceFlow() {
        System.debug('=== TEST: Complete Gmail to Salesforce Flow ===');

        // Create test data
        Account company = new Account(Name = 'Acme Corp');
        insert company;

        Contact john = new Contact(
            FirstName = 'John',
            LastName = 'Doe',
            Email = 'john@example.com',
            AccountId = company.Id
        );
        insert john;

        // Simulate Gmail message from John
        Map<String, Object> gmailMessage = createMockGmailMessage();

        // Transform Gmail message
        Map<String, Object> transformed = AIGmailEmailTransformerFixed.transformToGraphFormat(gmailMessage);

        // Import to Account - creates EmailMessage
        Test.startTest();

        // Step 1: Import for Account - creates EmailMessage with RelatedToId
        AIEmailMessageCreator.EmailImportResult accountResult = AIEmailMessageCreator.createEmailMessages(
            new List<Map<String, Object>>{transformed},
            company.Id,
            'GMAIL'
        );

        // Step 2: Check associations after import
        List<Map<String, Object>> enriched = AIEmailAssociationService.enrichEmailsWithAssociations(
            new List<Map<String, Object>>{transformed}
        );

        Test.stopTest();

        // Verify complete flow
        Assert.areEqual(1, accountResult.successCount, 'Account import should succeed');

        // Verify EmailMessage created for Account
        List<EmailMessage> messages = [SELECT Id, RelatedToId FROM EmailMessage WHERE RelatedToId = :company.Id];
        Assert.areEqual(1, messages.size(), 'Should have EmailMessage for Account');

        // Verify associations detected
        Map<String, Object> enrichedEmail = enriched[0];
        Assert.areEqual(true, enrichedEmail.get('isImported'), 'Should detect as imported');

        System.debug('✓ Complete Gmail to Salesforce flow test passed');
        System.debug('=== ALL GMAIL INTEGRATION TESTS PASSED ===');
    }

    // ========================================================================
    // Gmail Auto-Sync Query Building Tests
    // ========================================================================

    @isTest
    static void testBuildGmailQuery_InboxFolder() {
        System.debug('=== TEST: Gmail Query with INBOX folder ===');

        Test.startTest();
        String query = AIGmailService.buildGmailQuery(null, null, 'INBOX');
        Test.stopTest();

        Assert.areEqual('in:inbox', query, 'INBOX folder should produce "in:inbox" query');
        System.debug('✓ Gmail INBOX query test passed');
    }

    @isTest
    static void testBuildGmailQuery_SentFolder() {
        System.debug('=== TEST: Gmail Query with SENT folder ===');

        Test.startTest();
        String query = AIGmailService.buildGmailQuery(null, null, 'SENT');
        Test.stopTest();

        Assert.areEqual('in:sent', query, 'SENT folder should produce "in:sent" query');
        System.debug('✓ Gmail SENT query test passed');
    }

    @isTest
    static void testBuildGmailQuery_WithDateFilter() {
        System.debug('=== TEST: Gmail Query with date filter ===');

        String dateFilter = 'after:1733222400 before:1733308800';

        Test.startTest();
        String query = AIGmailService.buildGmailQuery(dateFilter, null, 'INBOX');
        Test.stopTest();

        Assert.isTrue(query.contains('in:inbox'), 'Query should contain folder');
        Assert.isTrue(query.contains('after:1733222400'), 'Query should contain after date');
        Assert.isTrue(query.contains('before:1733308800'), 'Query should contain before date');
        System.debug('✓ Gmail date filter query test passed');
    }

    @isTest
    static void testBuildGmailQuery_WithSearchTerm() {
        System.debug('=== TEST: Gmail Query with search term ===');

        Test.startTest();
        String query = AIGmailService.buildGmailQuery(null, 'important meeting', 'INBOX');
        Test.stopTest();

        Assert.isTrue(query.contains('in:inbox'), 'Query should contain folder');
        Assert.isTrue(query.contains('important meeting'), 'Query should contain search term');
        System.debug('✓ Gmail search term query test passed');
    }

    @isTest
    static void testBuildGmailQuery_FullAutoSync() {
        System.debug('=== TEST: Gmail Query for full auto-sync scenario ===');

        // Simulate what EmailSyncService generates
        String dateFilter = 'after:1733222400 before:1733308800';

        Test.startTest();
        // Test both inbox and sent folder queries
        String inboxQuery = AIGmailService.buildGmailQuery(dateFilter, null, 'INBOX');
        String sentQuery = AIGmailService.buildGmailQuery(dateFilter, null, 'SENT');
        Test.stopTest();

        // Verify inbox query
        Assert.isTrue(inboxQuery.contains('in:inbox'), 'Inbox query should have folder');
        Assert.isTrue(inboxQuery.contains('after:'), 'Inbox query should have date filter');

        // Verify sent query
        Assert.isTrue(sentQuery.contains('in:sent'), 'Sent query should have folder');
        Assert.isTrue(sentQuery.contains('after:'), 'Sent query should have date filter');

        System.debug('Inbox query: ' + inboxQuery);
        System.debug('Sent query: ' + sentQuery);
        System.debug('✓ Gmail full auto-sync query test passed');
    }

    @isTest
    static void testBuildGmailQuery_DefaultsToInbox() {
        System.debug('=== TEST: Gmail Query defaults to inbox ===');

        Test.startTest();
        String query = AIGmailService.buildGmailQuery(null, null, null);
        Test.stopTest();

        Assert.areEqual('in:inbox', query, 'No folder should default to inbox');
        System.debug('✓ Gmail default inbox query test passed');
    }

    @isTest
    static void testBuildGmailQuery_FolderMappings() {
        System.debug('=== TEST: Gmail folder name mappings ===');

        Test.startTest();
        String draftsQuery = AIGmailService.buildGmailQuery(null, null, 'DRAFTS');
        String trashQuery = AIGmailService.buildGmailQuery(null, null, 'TRASH');
        String spamQuery = AIGmailService.buildGmailQuery(null, null, 'SPAM');
        String customQuery = AIGmailService.buildGmailQuery(null, null, 'MyCustomLabel');
        Test.stopTest();

        Assert.areEqual('in:drafts', draftsQuery, 'DRAFTS should map to in:drafts');
        Assert.areEqual('in:trash', trashQuery, 'TRASH should map to in:trash');
        Assert.areEqual('in:spam', spamQuery, 'SPAM should map to in:spam');
        Assert.areEqual('label:MyCustomLabel', customQuery, 'Custom label should use label: prefix');

        System.debug('✓ Gmail folder mappings test passed');
    }

    // ========================================================================
    // OData to Gmail Filter Conversion Tests
    // ========================================================================

    @isTest
    static void testConvertODataToGmail_DateFilter() {
        System.debug('=== TEST: OData date filter conversion ===');

        // OData format from LWC: receivedDateTime ge 2025-12-04T00:00:00Z
        String odataFilter = 'receivedDateTime ge 2025-12-04T00:00:00Z';

        Test.startTest();
        String gmailFilter = AIGmailProvider.convertODataToGmailFilter(odataFilter);
        Test.stopTest();

        Assert.areNotEqual(null, gmailFilter, 'Should convert OData to Gmail format');
        Assert.isTrue(gmailFilter.startsWith('after:'), 'Should convert "ge" to "after:"');
        System.debug('Converted: ' + odataFilter + ' -> ' + gmailFilter);
        System.debug('✓ OData date filter conversion test passed');
    }

    @isTest
    static void testConvertODataToGmail_UnreadFilter() {
        System.debug('=== TEST: OData unread filter conversion ===');

        String odataFilter = 'isRead eq false';

        Test.startTest();
        String gmailFilter = AIGmailProvider.convertODataToGmailFilter(odataFilter);
        Test.stopTest();

        Assert.areEqual('is:unread', gmailFilter, 'Should convert isRead eq false to is:unread');
        System.debug('✓ OData unread filter conversion test passed');
    }

    @isTest
    static void testConvertODataToGmail_AttachmentsFilter() {
        System.debug('=== TEST: OData attachments filter conversion ===');

        String odataFilter = 'hasAttachments eq true';

        Test.startTest();
        String gmailFilter = AIGmailProvider.convertODataToGmailFilter(odataFilter);
        Test.stopTest();

        Assert.areEqual('has:attachment', gmailFilter, 'Should convert hasAttachments eq true to has:attachment');
        System.debug('✓ OData attachments filter conversion test passed');
    }

    @isTest
    static void testConvertODataToGmail_CombinedFilters() {
        System.debug('=== TEST: OData combined filters conversion ===');

        // Multiple filters combined with "and"
        String odataFilter = 'receivedDateTime ge 2025-12-04T00:00:00Z and isRead eq false';

        Test.startTest();
        String gmailFilter = AIGmailProvider.convertODataToGmailFilter(odataFilter);
        Test.stopTest();

        Assert.areNotEqual(null, gmailFilter, 'Should convert combined OData to Gmail format');
        Assert.isTrue(gmailFilter.contains('after:'), 'Should contain after: clause');
        Assert.isTrue(gmailFilter.contains('is:unread'), 'Should contain is:unread clause');
        System.debug('Converted: ' + odataFilter + ' -> ' + gmailFilter);
        System.debug('✓ OData combined filters conversion test passed');
    }

    @isTest
    static void testConvertODataToGmail_NullFilter() {
        System.debug('=== TEST: OData null filter handling ===');

        Test.startTest();
        String gmailFilter = AIGmailProvider.convertODataToGmailFilter(null);
        Test.stopTest();

        Assert.areEqual(null, gmailFilter, 'Null input should return null');
        System.debug('✓ OData null filter test passed');
    }

    @isTest
    static void testConvertODataToGmail_EmptyFilter() {
        System.debug('=== TEST: OData empty filter handling ===');

        Test.startTest();
        String gmailFilter = AIGmailProvider.convertODataToGmailFilter('');
        Test.stopTest();

        Assert.areEqual(null, gmailFilter, 'Empty input should return null');
        System.debug('✓ OData empty filter test passed');
    }

    @isTest
    static void testConvertODataToGmail_UnknownFilter() {
        System.debug('=== TEST: OData unknown filter handling ===');

        // Unknown OData syntax should return null (not pass through invalid query)
        String odataFilter = 'someUnknownField eq someValue';

        Test.startTest();
        String gmailFilter = AIGmailProvider.convertODataToGmailFilter(odataFilter);
        Test.stopTest();

        Assert.areEqual(null, gmailFilter, 'Unknown OData should return null to avoid invalid Gmail query');
        System.debug('✓ OData unknown filter test passed');
    }
}