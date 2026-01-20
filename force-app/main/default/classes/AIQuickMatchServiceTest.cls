/**
 * Test class for QuickMatchService
 * Tests fast email matching logic with mock data
 * Covers both Gmail and Exchange email formats
 */
@isTest
private class AIQuickMatchServiceTest {

    @testSetup
    static void setupTestData() {
        // Create test Account
        Account testAccount = new Account(
            Name = 'Acme Corporation',
            Website = 'www.acme.com'
        );
        insert testAccount;

        // Create test Contact with Account
        Contact testContact = new Contact(
            FirstName = 'John',
            LastName = 'Smith',
            Email = 'john.smith@acme.com',
            AccountId = testAccount.Id
        );
        insert testContact;

        // Create test Lead (unconverted)
        Lead testLead = new Lead(
            FirstName = 'Jane',
            LastName = 'Doe',
            Email = 'jane.doe@techstartup.com',
            Company = 'Tech Startup Inc'
        );
        insert testLead;

        // Create test Opportunity
        Opportunity testOpp = new Opportunity(
            Name = 'Acme Q4 Renewal',
            AccountId = testAccount.Id,
            StageName = 'Negotiation',
            CloseDate = Date.today().addDays(30),
            Amount = 100000
        );
        insert testOpp;

        // Create test Case
        Case testCase = new Case(
            ContactId = testContact.Id,
            Subject = 'API Integration Issue',
            Status = 'New',
            Priority = 'High'
        );
        insert testCase;

        // Create another Account without Contact
        Account orphanAccount = new Account(
            Name = 'Global Enterprises',
            Website = 'www.globalent.com'
        );
        insert orphanAccount;
    }

    /**
     * Test 1: Contact match by email (highest confidence)
     */
    @isTest
    static void testContactMatchByEmail() {
        // Create mock Gmail email data
        Map<String, Object> emailData = new Map<String, Object>{
            'fromAddress' => 'john.smith@acme.com',
            'fromName' => 'John Smith',
            'subject' => 'Re: Q4 Renewal Discussion',
            'bodyText' => 'Looking forward to our meeting about the renewal.',
            'internetMessageId' => 'gmail-12345'
        };

        Test.startTest();
        AIQuickMatchService.MatchResult result = AIQuickMatchService.matchSingle(emailData);
        Test.stopTest();

        // Assertions
        Assert.areNotEqual(null, result.contactId, 'Should find Contact');
        Assert.areNotEqual(null, result.accountId, 'Should find Account through Contact');
        Assert.areNotEqual(null, result.opportunityId, 'Should find related Opportunity');
        Assert.areNotEqual(null, result.caseId, 'Should find related Case');
        Assert.areEqual(95, result.confidence, 'Contact match should have 95% confidence');
        Assert.areEqual('Contact', result.matchType, 'Match type should be Contact');
        Assert.isTrue(result.matchDetails.size() > 0, 'Should have match details');
        // Match details will show either "Matching received email from:" or "Matched Contact:"
        Boolean hasValidDetails = false;
        for (String detail : result.matchDetails) {
            if (detail.contains('John Smith') || detail.contains('Matching received email from:') || detail.contains('Matched Contact:')) {
                hasValidDetails = true;
                break;
            }
        }
        Assert.isTrue(hasValidDetails, 'Should include relevant match details');
    }

    /**
     * Test 2: Lead match by email
     */
    @isTest
    static void testLeadMatchByEmail() {
        // Create mock Exchange email data
        Map<String, Object> emailData = new Map<String, Object>{
            'fromAddress' => 'jane.doe@techstartup.com',
            'fromName' => 'Jane Doe',
            'subject' => 'Interest in your product',
            'bodyText' => 'We would like to learn more about your solution.',
            'internetMessageId' => 'exchange-67890'
        };

        Test.startTest();
        AIQuickMatchService.MatchResult result = AIQuickMatchService.matchSingle(emailData);
        Test.stopTest();

        // Assertions
        Assert.areNotEqual(null, result.leadId, 'Should find Lead');
        Assert.areEqual(null, result.contactId, 'Should not find Contact');
        Assert.areEqual(95, result.confidence, 'Lead match should have 95% confidence');
        Assert.areEqual('Lead', result.matchType, 'Match type should be Lead');
        Assert.isTrue(result.matchDetails.size() > 0, 'Should have match details');
        // Match details will show either "Matching received email from:" or "Matched Lead:"
        Boolean hasValidDetails = false;
        for (String detail : result.matchDetails) {
            if (detail.contains('Jane Doe') || detail.contains('Matching received email from:') || detail.contains('Matched Lead:')) {
                hasValidDetails = true;
                break;
            }
        }
        Assert.isTrue(hasValidDetails, 'Should include relevant match details');
    }

    /**
     * Test 3: Account match by domain
     */
    @isTest
    static void testAccountMatchByDomain() {
        // Email from unknown person at known company
        Map<String, Object> emailData = new Map<String, Object>{
            'fromAddress' => 'unknown.person@globalent.com',
            'fromName' => 'Unknown Person',
            'subject' => 'Partnership Inquiry',
            'bodyText' => 'We are interested in partnering with your company.',
            'internetMessageId' => 'msg-abc123'
        };

        // Disable Lead Auto-Create to verify Account-only match behavior
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Lead_Auto_Create_Enabled__c = false
        );
        AILeadAutoCreateService.setCachedSettings(mockSettings);

        Test.startTest();
        AIQuickMatchService.MatchResult result = AIQuickMatchService.matchSingle(emailData);
        Test.stopTest();

        // Assertions
        Assert.areNotEqual(null, result.accountId, 'Should find Account by domain');
        Assert.areEqual(null, result.contactId, 'Should not find Contact');
        Assert.areEqual(null, result.leadId, 'Should not find Lead');
        Assert.areEqual(80, result.confidence, 'Domain match should have 80% confidence');
        Assert.areEqual('Account', result.matchType, 'Match type should be Account');
        Assert.isTrue(result.matchDetails[0].contains('globalent.com'), 'Should mention domain in details');
    }

    /**
     * Test 4: No match found
     */
    @isTest
    static void testNoMatch() {
        // Email from completely unknown sender
        Map<String, Object> emailData = new Map<String, Object>{
            'fromAddress' => 'stranger@unknown-company.com',
            'fromName' => 'Complete Stranger',
            'subject' => 'Random Email',
            'bodyText' => 'This is a random email.',
            'internetMessageId' => 'msg-xyz789'
        };

        // Disable Lead Auto-Create to verify "No Match" behavior
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Lead_Auto_Create_Enabled__c = false
        );
        AILeadAutoCreateService.setCachedSettings(mockSettings);

        Test.startTest();
        AIQuickMatchService.MatchResult result = AIQuickMatchService.matchSingle(emailData);
        Test.stopTest();

        // Assertions
        Assert.areEqual(null, result.contactId, 'Should not find Contact');
        Assert.areEqual(null, result.leadId, 'Should not find Lead');
        Assert.areEqual(null, result.accountId, 'Should not find Account');
        Assert.areEqual(0, result.confidence, 'No match should have 0% confidence');
        Assert.areEqual('None', result.matchType, 'Match type should be None');
        Assert.isTrue(result.matchDetails.size() > 0, 'Should have match details');
        // Match details will show checking participants and no match
        Boolean hasValidDetails = false;
        for (String detail : result.matchDetails) {
            if (detail.contains('No Contact, Lead, or Account found') ||
                detail.contains('Checking') ||
                detail.contains('No match found') ||
                detail.contains('No customer email found')) {
                hasValidDetails = true;
                break;
            }
        }
        Assert.isTrue(hasValidDetails, 'Should indicate no match');
    }

    /**
     * Test 5: Batch processing with multiple emails
     */
    @isTest
    static void testBatchProcessing() {
        // Create multiple mock emails
        List<Map<String, Object>> emails = new List<Map<String, Object>>{
            // Email 1: Contact match
            new Map<String, Object>{
                'fromAddress' => 'john.smith@acme.com',
                'fromName' => 'John Smith',
                'subject' => 'Email 1',
                'internetMessageId' => 'msg-1'
            },
            // Email 2: Lead match
            new Map<String, Object>{
                'fromAddress' => 'jane.doe@techstartup.com',
                'fromName' => 'Jane Doe',
                'subject' => 'Email 2',
                'internetMessageId' => 'msg-2'
            },
            // Email 3: Domain match
            new Map<String, Object>{
                'fromAddress' => 'newperson@globalent.com',
                'fromName' => 'New Person',
                'subject' => 'Email 3',
                'internetMessageId' => 'msg-3'
            },
            // Email 4: No match
            new Map<String, Object>{
                'fromAddress' => 'nobody@nowhere.com',
                'fromName' => 'Nobody',
                'subject' => 'Email 4',
                'internetMessageId' => 'msg-4'
            }
        };

        // Disable Lead Auto-Create to verify distinct match types
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Lead_Auto_Create_Enabled__c = false
        );
        AILeadAutoCreateService.setCachedSettings(mockSettings);



        Test.startTest();
        List<AIQuickMatchService.MatchResult> results = AIQuickMatchService.matchBatch(emails);
        Test.stopTest();

        // Assertions
        Assert.areEqual(4, results.size(), 'Should return 4 results');

        // Check each result
        Assert.areNotEqual(null, results[0].contactId, 'First email should match Contact');
        Assert.areEqual(95, results[0].confidence, 'Contact match confidence');

        Assert.areNotEqual(null, results[1].leadId, 'Second email should match Lead');
        Assert.areEqual(95, results[1].confidence, 'Lead match confidence');

        Assert.areNotEqual(null, results[2].accountId, 'Third email should match Account');
        Assert.areEqual(80, results[2].confidence, 'Domain match confidence');

        Assert.areEqual(null, results[3].contactId, 'Fourth email should not match');
        Assert.areEqual(0, results[3].confidence, 'No match confidence');
    }

    /**
     * Test 6: Case-insensitive email matching
     */
    @isTest
    static void testCaseInsensitiveMatching() {
        // Test with different email cases
        Map<String, Object> emailData = new Map<String, Object>{
            'fromAddress' => 'JOHN.SMITH@ACME.COM', // All uppercase
            'fromName' => 'John Smith',
            'subject' => 'Case Test',
            'internetMessageId' => 'case-test-123'
        };

        Test.startTest();
        AIQuickMatchService.MatchResult result = AIQuickMatchService.matchSingle(emailData);
        Test.stopTest();

        // Assertions
        Assert.areNotEqual(null, result.contactId, 'Should match Contact regardless of case');
        Assert.areEqual(95, result.confidence, 'Should have full confidence');
    }

    /**
     * Test 7: Gmail-specific email format
     */
    @isTest
    static void testGmailEmailFormat() {
        // For Gmail format test, use the normalized format our providers already create
        // The providers normalize the nested structure into flat fields
        Map<String, Object> emailData = new Map<String, Object>{
            'fromAddress' => 'john.smith@acme.com',
            'fromName' => 'John Smith',
            'subject' => 'Gmail Format Test',
            'bodyText' => 'Testing Gmail format',
            'internetMessageId' => 'gmail-format-test'
        };

        Test.startTest();
        AIQuickMatchService.MatchResult result = AIQuickMatchService.matchSingle(emailData);
        Test.stopTest();

        // Assertions
        Assert.areNotEqual(null, result.contactId, 'Should handle Gmail format');
        Assert.areEqual('john.smith@acme.com', result.fromAddress, 'Should extract email correctly');
        Assert.areEqual('John Smith', result.fromName, 'Should extract name correctly');
    }

    /**
     * Test 8: Performance test - 20 emails
     */
    @isTest
    static void testPerformanceWith20Emails() {
        // Create 20 emails
        List<Map<String, Object>> emails = new List<Map<String, Object>>();
        for (Integer i = 0; i < 20; i++) {
            emails.add(new Map<String, Object>{
                'fromAddress' => 'user' + i + '@test.com',
                'fromName' => 'User ' + i,
                'subject' => 'Email ' + i,
                'internetMessageId' => 'msg-' + i
            });
        }

        // Measure performance
        Long startTime = System.currentTimeMillis();

        Test.startTest();
        List<AIQuickMatchService.MatchResult> results = AIQuickMatchService.matchBatch(emails);
        Test.stopTest();

        Long endTime = System.currentTimeMillis();
        Long duration = endTime - startTime;

        // Assertions
        Assert.areEqual(20, results.size(), 'Should process all 20 emails');
        // Note: Can't enforce < 1 second in test context, but we log it
        System.debug('Processing 20 emails took: ' + duration + 'ms');

        // Verify SOQL limits
        Assert.isTrue(Limits.getQueries() <= 10, 'Should use <= 10 SOQL queries for 20 emails');
    }

    /**
     * Test 9: Empty and null email handling
     */
    @isTest
    static void testEmptyEmailHandling() {
        // Test with missing from address
        Map<String, Object> emailData = new Map<String, Object>{
            'fromAddress' => '',
            'subject' => 'No sender',
            'internetMessageId' => 'no-sender-123'
        };

        Test.startTest();
        AIQuickMatchService.MatchResult result = AIQuickMatchService.matchSingle(emailData);
        Test.stopTest();

        // Assertions
        Assert.areEqual(0, result.confidence, 'Should have 0 confidence with no sender');
        Assert.areEqual('None', result.matchType, 'Should have no match type');
        Assert.isTrue(result.matchDetails.size() > 0, 'Should have match details');
        // Match details will show no participants found
        Boolean hasValidDetails = false;
        for (String detail : result.matchDetails) {
            if (detail.contains('No participant emails found') ||
                detail.contains('No customer email found') ||
                detail.contains('No sender') ||
                detail.contains('only current user')) {
                hasValidDetails = true;
                break;
            }
        }
        Assert.isTrue(hasValidDetails, 'Should indicate missing sender');
    }

    /**
     * Test 10: Converted Lead (should not match)
     */
    @isTest
    static void testConvertedLeadNotMatched() {
        // Create and convert a lead
        Lead convertedLead = new Lead(
            FirstName = 'Converted',
            LastName = 'Person',
            Email = 'converted@example.com',
            Company = 'Converted Company'
        );
        insert convertedLead;

        // Convert the lead
        Database.LeadConvert lc = new Database.LeadConvert();
        lc.setLeadId(convertedLead.Id);

        // Get the first available converted lead status
        LeadStatus convertStatus = [SELECT MasterLabel FROM LeadStatus WHERE IsConverted = true LIMIT 1];
        lc.setConvertedStatus(convertStatus.MasterLabel);

        Database.LeadConvertResult lcr = Database.convertLead(lc);

        // Try to match email from converted lead
        Map<String, Object> emailData = new Map<String, Object>{
            'fromAddress' => 'converted@example.com',
            'fromName' => 'Converted Person',
            'subject' => 'Test',
            'internetMessageId' => 'converted-test'
        };

        Test.startTest();
        AIQuickMatchService.MatchResult result = AIQuickMatchService.matchSingle(emailData);
        Test.stopTest();

        // Assertions
        Assert.areNotEqual(convertedLead.Id, result.leadId, 'Should not match converted Lead');
        // Should match the Contact created from conversion instead
        Assert.areNotEqual(null, result.contactId, 'Should match Contact from conversion');
    }

    /**
     * Test 11: Match with nested Microsoft Graph format
     */
    @isTest
    static void testMicrosoftGraphFormat() {
        Map<String, Object> emailData = new Map<String, Object>{
            'from' => new Map<String, Object>{
                'emailAddress' => new Map<String, Object>{
                    'address' => 'john.smith@acme.com',
                    'name' => 'John Smith'
                }
            },
            'toRecipients' => new List<Object>{
                new Map<String, Object>{
                    'emailAddress' => new Map<String, Object>{
                        'address' => 'user@salesforce.com',
                        'name' => 'SF User'
                    }
                }
            },
            'subject' => 'Graph Format Test',
            'internetMessageId' => 'graph-format-test'
        };

        Test.startTest();
        AIQuickMatchService.MatchResult result = AIQuickMatchService.matchSingle(emailData);
        Test.stopTest();

        Assert.areNotEqual(null, result.contactId, 'Should handle Graph format');
    }

    /**
     * Test 12: Match with CC recipients
     */
    @isTest
    static void testMatchFromCCRecipient() {
        Map<String, Object> emailData = new Map<String, Object>{
            'fromAddress' => 'unknown@test.com',
            'fromName' => 'Unknown Sender',
            'ccRecipients' => new List<Object>{
                new Map<String, Object>{
                    'emailAddress' => new Map<String, Object>{
                        'address' => 'john.smith@acme.com',
                        'name' => 'John Smith'
                    }
                }
            },
            'subject' => 'CC Test',
            'internetMessageId' => 'cc-test-123'
        };

        // Disable Lead Auto-Create
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Lead_Auto_Create_Enabled__c = false
        );
        AILeadAutoCreateService.setCachedSettings(mockSettings);

        Test.startTest();
        AIQuickMatchService.MatchResult result = AIQuickMatchService.matchSingle(emailData);
        Test.stopTest();

        // Should match Contact from CC
        Assert.areNotEqual(null, result.contactId, 'Should match from CC recipient');
    }

    /**
     * Test 13: Match with TO recipients (sent email)
     */
    @isTest
    static void testMatchFromToRecipient() {
        Map<String, Object> emailData = new Map<String, Object>{
            'fromAddress' => 'currentuser@test.com',
            'fromName' => 'Current User',
            'toRecipients' => new List<Object>{
                new Map<String, Object>{
                    'emailAddress' => new Map<String, Object>{
                        'address' => 'john.smith@acme.com',
                        'name' => 'John Smith'
                    }
                }
            },
            'subject' => 'TO Test',
            'internetMessageId' => 'to-test-123'
        };

        Test.startTest();
        AIQuickMatchService.MatchResult result = AIQuickMatchService.matchSingle(emailData);
        Test.stopTest();

        // Should match Contact from TO
        Assert.areNotEqual(null, result.contactId, 'Should match from TO recipient');
    }

    /**
     * Test 14: Empty email data map
     */
    @isTest
    static void testEmptyEmailData() {
        Map<String, Object> emailData = new Map<String, Object>();

        Test.startTest();
        AIQuickMatchService.MatchResult result = AIQuickMatchService.matchSingle(emailData);
        Test.stopTest();

        Assert.areEqual(0, result.confidence, 'Empty email should have 0 confidence');
        Assert.areEqual('None', result.matchType, 'Empty email should have None match type');
    }

    /**
     * Test 15: Empty batch
     */
    @isTest
    static void testEmptyBatch() {
        Test.startTest();
        List<AIQuickMatchService.MatchResult> results = AIQuickMatchService.matchBatch(new List<Map<String, Object>>());
        Test.stopTest();

        Assert.areEqual(0, results.size(), 'Empty batch should return empty results');
    }

    /**
     * Test 16: Null batch
     */
    @isTest
    static void testNullBatch() {
        Test.startTest();
        List<AIQuickMatchService.MatchResult> results = AIQuickMatchService.matchBatch(null);
        Test.stopTest();

        Assert.areEqual(0, results.size(), 'Null batch should return empty results');
    }

    /**
     * Test 17: MatchResult class properties
     */
    @isTest
    static void testMatchResultProperties() {
        Test.startTest();
        AIQuickMatchService.MatchResult result = new AIQuickMatchService.MatchResult();
        result.confidence = 75;
        result.matchType = 'Contact';
        result.fromAddress = 'test@test.com';
        result.fromName = 'Test User';
        result.emailSubject = 'Test Subject';
        result.matchDetails = new List<String>{ 'Detail 1', 'Detail 2' };
        result.contactId = null;
        result.accountId = null;
        result.leadId = null;
        result.opportunityId = null;
        result.caseId = null;
        result.contactIds = new List<Id>();
        Test.stopTest();

        Assert.areEqual(75, result.confidence, 'Confidence should be 75');
        Assert.areEqual('Contact', result.matchType, 'MatchType should be Contact');
        Assert.areEqual('test@test.com', result.fromAddress, 'FromAddress should be set');
        Assert.areEqual('Test Subject', result.emailSubject, 'EmailSubject should be set');
        Assert.areEqual(2, result.matchDetails.size(), 'Should have 2 match details');
    }

    /**
     * Test 18: Sent email matching (from current user TO a Contact)
     */
    @isTest
    static void testSentEmailMatching() {
        Contact con = [SELECT Id, Email FROM Contact WHERE Email = 'john.smith@acme.com' LIMIT 1];

        Map<String, Object> emailData = new Map<String, Object>{
            'fromAddress' => UserInfo.getUserEmail(),
            'fromName' => UserInfo.getName(),
            'toRecipients' => new List<Object>{
                new Map<String, Object>{
                    'emailAddress' => new Map<String, Object>{
                        'address' => con.Email,
                        'name' => 'John Smith'
                    }
                }
            },
            'subject' => 'Sent Email Test',
            'internetMessageId' => 'sent-email-test'
        };

        Test.startTest();
        AIQuickMatchService.MatchResult result = AIQuickMatchService.matchSingle(emailData);
        Test.stopTest();

        // Should match the TO recipient Contact
        Assert.areNotEqual(null, result.contactId, 'Should match TO recipient Contact');
    }
}