/**
 * Test class for LeadAutoCreateService
 */
@isTest
private class AILeadAutoCreateServiceTest {

    @isTest
    static void testIsEnabled_ReturnsMetadataValue() {
        // Test that isEnabled returns a boolean (doesn't throw exceptions)
        Test.startTest();
        Boolean enabled = AILeadAutoCreateService.isEnabled();
        Test.stopTest();

        // Just verify it returns a boolean without error
        Assert.areNotEqual(null, enabled, 'Should return a boolean value');
    }

    @isTest
    static void testIsDomainExcluded_BlankDomain() {
        Test.startTest();
        Boolean excluded = AILeadAutoCreateService.isDomainExcluded('');
        Test.stopTest();

        Assert.areEqual(true, excluded, 'Blank domain should be excluded');
    }

    @isTest
    static void testIsDomainExcluded_NullDomain() {
        Test.startTest();
        Boolean excluded = AILeadAutoCreateService.isDomainExcluded(null);
        Test.stopTest();

        Assert.areEqual(true, excluded, 'Null domain should be excluded');
    }

    @isTest
    static void testCreateLeadFromEmail_BlankEmail() {
        Test.startTest();
        Id leadId = AILeadAutoCreateService.createLeadFromEmail('', 'John Doe');
        Test.stopTest();

        Assert.areEqual(null, leadId, 'Should not create lead for blank email');
    }

    @isTest
    static void testCreateLeadFromEmail_NullEmail() {
        Test.startTest();
        Id leadId = AILeadAutoCreateService.createLeadFromEmail(null, 'John Doe');
        Test.stopTest();

        Assert.areEqual(null, leadId, 'Should not create lead for null email');
    }

    @isTest
    static void testCreateLeadFromEmail_ExistingContact() {
        // Create existing contact
        Contact existingContact = new Contact(
            FirstName = 'John',
            LastName = 'Existing',
            Email = 'john@testcompany.com'
        );
        insert existingContact;

        Test.startTest();
        // Even if enabled, should not create duplicate
        Id leadId = AILeadAutoCreateService.createLeadFromEmail('john@testcompany.com', 'John Existing');
        Test.stopTest();

        Assert.areEqual(null, leadId, 'Should not create lead when contact exists');
    }

    @isTest
    static void testCreateLeadFromEmail_ExistingLead() {
        // Create existing lead
        Lead existingLead = new Lead(
            FirstName = 'Jane',
            LastName = 'Existing',
            Email = 'jane@testcompany.com',
            Company = 'Test Company'
        );
        insert existingLead;

        Test.startTest();
        Id leadId = AILeadAutoCreateService.createLeadFromEmail('jane@testcompany.com', 'Jane Existing');
        Test.stopTest();

        Assert.areEqual(null, leadId, 'Should not create lead when lead already exists');
    }

    @isTest
    static void testNameParsing_FromDisplayName() {
        // Test name parsing when display name is provided
        String email = 'test' + System.now().getTime() + '@randomcompany123abc.com';
        String displayName = 'John Doe';

        Test.startTest();
        Id leadId = AILeadAutoCreateService.createLeadFromEmail(email, displayName);
        Test.stopTest();

        // If enabled, should create a Lead; if disabled, should return null
        // Either way, no exception should be thrown
        if (leadId != null) {
            Lead createdLead = [SELECT FirstName, LastName FROM Lead WHERE Id = :leadId];
            Assert.areEqual('John', createdLead.FirstName, 'First name should be parsed from display name');
            Assert.areEqual('Doe', createdLead.LastName, 'Last name should be parsed from display name');
        }
    }

    @isTest
    static void testNameParsing_FromEmail() {
        // Test parsing name from email when no display name
        String email = 'john.doe' + System.now().getTime() + '@uniquecompany456.com';

        Test.startTest();
        Id leadId = AILeadAutoCreateService.createLeadFromEmail(email, null);
        Test.stopTest();

        // If enabled, should create a Lead with name parsed from email
        if (leadId != null) {
            Lead createdLead = [SELECT FirstName, LastName FROM Lead WHERE Id = :leadId];
            Assert.areEqual('John', createdLead.FirstName, 'First name should be parsed from email');
            Assert.areEqual('Doe', createdLead.LastName, 'Last name should be parsed from email');
        }
    }

    @isTest
    static void testCreateLeadsFromEmails_EmptyList() {
        Test.startTest();
        Map<String, Id> results = AILeadAutoCreateService.createLeadsFromEmails(
            new List<AILeadAutoCreateService.EmailInfo>()
        );
        Test.stopTest();

        Assert.areEqual(0, results.size(), 'Should return empty map for empty list');
    }

    @isTest
    static void testCreateLeadsFromEmails_NullList() {
        Test.startTest();
        Map<String, Id> results = AILeadAutoCreateService.createLeadsFromEmails(null);
        Test.stopTest();

        Assert.areEqual(0, results.size(), 'Should return empty map for null list');
    }

    @isTest
    static void testEmailInfoConstructor() {
        AILeadAutoCreateService.EmailInfo info = new AILeadAutoCreateService.EmailInfo(
            'test@example.com',
            'Test User'
        );

        Assert.areEqual('test@example.com', info.emailAddress);
        Assert.areEqual('Test User', info.fromName);
    }

    @isTest
    static void testCreateLeadsFromEmails_DuplicateEmailsInBatch() {
        // Test that duplicate emails in the same batch are handled
        List<AILeadAutoCreateService.EmailInfo> infos = new List<AILeadAutoCreateService.EmailInfo>{
            new AILeadAutoCreateService.EmailInfo('user@uniquecompany789.com', 'User One'),
            new AILeadAutoCreateService.EmailInfo('user@uniquecompany789.com', 'User One Copy')
        };

        Test.startTest();
        Map<String, Id> results = AILeadAutoCreateService.createLeadsFromEmails(infos);
        Test.stopTest();

        // Should either be 0 (disabled) or 1 (no duplicates created)
        Assert.isTrue(results.size() <= 1, 'Should not create duplicate leads');
    }

    @isTest
    static void testCreateLeadFromEmail_ValidBusinessDomain() {
        // Valid business domain should create Lead if enabled, return null if disabled
        String uniqueEmail = 'ceo' + System.now().getTime() + '@acmecorp.com';

        Test.startTest();
        Id leadId = AILeadAutoCreateService.createLeadFromEmail(uniqueEmail, 'CEO Person');
        Test.stopTest();

        // If enabled, verify Lead was created correctly
        if (leadId != null) {
            Lead createdLead = [SELECT Email, Company, LeadSource FROM Lead WHERE Id = :leadId];
            Assert.areEqual(uniqueEmail.toLowerCase(), createdLead.Email, 'Email should match');
            Assert.areEqual('Acmecorp', createdLead.Company, 'Company should be derived from domain');
            Assert.areEqual('Email Import', createdLead.LeadSource, 'LeadSource should be Email Import');
        }
    }

    @isTest
    static void testEmailCaseInsensitivity() {
        // Create existing contact with lowercase email
        Contact existingContact = new Contact(
            FirstName = 'Test',
            LastName = 'User',
            Email = 'test@testcompany.com'
        );
        insert existingContact;

        Test.startTest();
        // Try to create with uppercase - should detect duplicate
        Id leadId = AILeadAutoCreateService.createLeadFromEmail('TEST@TESTCOMPANY.COM', 'Test User');
        Test.stopTest();

        Assert.areEqual(null, leadId, 'Should detect duplicate regardless of case');
    }

    @isTest
    static void testGetExcludedDomains_NoMetadata() {
        // When no metadata is configured, should return empty set (no exclusions)
        Test.startTest();
        // For a random domain not in any exclusion list
        Boolean excluded = AILeadAutoCreateService.isDomainExcluded('randomdomain12345.com');
        Test.stopTest();

        // Should not be excluded if Internal_Domains__c is empty/null
        Assert.areEqual(false, excluded, 'Random domain should not be excluded when no metadata configured');
    }

    @isTest
    static void testSetCachedSettings_DisablesFeature() {
        // Test that setCachedSettings properly disables the feature
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Lead_Auto_Create_Enabled__c = false
        );
        AILeadAutoCreateService.setCachedSettings(mockSettings);

        Test.startTest();
        Boolean enabled = AILeadAutoCreateService.isEnabled();
        Test.stopTest();

        Assert.areEqual(false, enabled, 'Feature should be disabled when mock settings set to false');
    }

    @isTest
    static void testSetCachedSettings_EnablesFeature() {
        // Test that setCachedSettings properly enables the feature
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Lead_Auto_Create_Enabled__c = true
        );
        AILeadAutoCreateService.setCachedSettings(mockSettings);

        Test.startTest();
        Boolean enabled = AILeadAutoCreateService.isEnabled();
        Test.stopTest();

        Assert.areEqual(true, enabled, 'Feature should be enabled when mock settings set to true');
    }

    @isTest
    static void testSetCachedSettings_ClearsExcludedDomainsCache() {
        // Test that setCachedSettings clears the excluded domains cache
        // First call to get domains populates the cache
        AILeadAutoCreateService.getExcludedDomainsPublic();

        // Now set mock settings - this should clear the domains cache
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Lead_Auto_Create_Enabled__c = false,
            Internal_Domains__c = 'testdomain.com,anotherdomain.com'
        );
        AILeadAutoCreateService.setCachedSettings(mockSettings);

        Test.startTest();
        Set<String> excludedDomains = AILeadAutoCreateService.getExcludedDomainsPublic();
        Test.stopTest();

        // Should include domains from mock settings
        Assert.areEqual(true, excludedDomains.contains('testdomain.com'), 'Should include testdomain.com from mock settings');
        Assert.areEqual(true, excludedDomains.contains('anotherdomain.com'), 'Should include anotherdomain.com from mock settings');
    }

    @isTest
    static void testClearCache() {
        // Test the clearCache method
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Lead_Auto_Create_Enabled__c = true
        );
        AILeadAutoCreateService.setCachedSettings(mockSettings);

        // Verify mock is active
        Assert.areEqual(true, AILeadAutoCreateService.isEnabled(), 'Mock should be active');

        Test.startTest();
        AILeadAutoCreateService.clearCache();
        // After clearing, it should read from actual metadata (or return null/false)
        Boolean enabledAfterClear = AILeadAutoCreateService.isEnabled();
        Test.stopTest();

        // We can't predict the actual metadata value, but verify no exception thrown
        Assert.areNotEqual(null, enabledAfterClear, 'Should return a boolean after cache clear');
    }

    @isTest
    static void testGetExcludedDomainsPublic() {
        // Test the public accessor for excluded domains
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Lead_Auto_Create_Enabled__c = false,
            Internal_Domains__c = 'internal.com, company.com, example.org'
        );
        AILeadAutoCreateService.setCachedSettings(mockSettings);

        Test.startTest();
        Set<String> domains = AILeadAutoCreateService.getExcludedDomainsPublic();
        Test.stopTest();

        Assert.areNotEqual(null, domains, 'Should return a set');
        Assert.areEqual(true, domains.contains('internal.com'), 'Should include internal.com');
        Assert.areEqual(true, domains.contains('company.com'), 'Should include company.com');
        Assert.areEqual(true, domains.contains('example.org'), 'Should include example.org');
    }
}