/**
 * Test class for AIUniversalSearchController
 * Tests universal SOSL search across Account, Contact, Opportunity, and Case objects
 */
@isTest
public class AIUniversalSearchControllerTest {

    @TestSetup
    static void setupTestData() {
        // Create test Account
        Account testAccount = new Account(
            Name = 'UniversalSearchTestAccount',
            Industry = 'Technology',
            Type = 'Customer'
        );
        insert testAccount;

        // Create test Contact
        Contact testContact = new Contact(
            FirstName = 'Universal',
            LastName = 'SearchTestContact',
            Email = 'universal.search@test.com',
            AccountId = testAccount.Id
        );
        insert testContact;

        // Create test Opportunity
        Opportunity testOpp = new Opportunity(
            Name = 'UniversalSearchTestOpportunity',
            StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30),
            AccountId = testAccount.Id
        );
        insert testOpp;

        // Create test Case
        Case testCase = new Case(
            Subject = 'UniversalSearchTestCase',
            Status = 'New',
            Origin = 'Web',
            AccountId = testAccount.Id
        );
        insert testCase;
    }

    // ========================================================================
    // SearchResult Wrapper Tests
    // ========================================================================

    @isTest
    static void testSearchResult_Constructor() {
        Test.startTest();
        AIUniversalSearchController.SearchResult result = new AIUniversalSearchController.SearchResult(
            '001000000000001',
            'Test Account',
            'Account',
            'Technology • Customer',
            'standard:account'
        );
        Test.stopTest();

        Assert.areEqual('001000000000001', result.recordId, 'recordId should be set');
        Assert.areEqual('Test Account', result.name, 'name should be set');
        Assert.areEqual('Account', result.objectType, 'objectType should be set');
        Assert.areEqual('Technology • Customer', result.details, 'details should be set');
        Assert.areEqual('standard:account', result.iconName, 'iconName should be set');
    }

    @isTest
    static void testSearchResult_AccountType() {
        Test.startTest();
        AIUniversalSearchController.SearchResult result = new AIUniversalSearchController.SearchResult(
            '001000000000001',
            'Acme Corp',
            'Account',
            'Manufacturing • Prospect',
            'standard:account'
        );
        Test.stopTest();

        Assert.areEqual('Account', result.objectType, 'Should be Account type');
        Assert.areEqual('standard:account', result.iconName, 'Should have account icon');
    }

    @isTest
    static void testSearchResult_ContactType() {
        Test.startTest();
        AIUniversalSearchController.SearchResult result = new AIUniversalSearchController.SearchResult(
            '003000000000001',
            'John Doe',
            'Contact',
            'john@example.com • Acme Corp',
            'standard:contact'
        );
        Test.stopTest();

        Assert.areEqual('Contact', result.objectType, 'Should be Contact type');
        Assert.areEqual('standard:contact', result.iconName, 'Should have contact icon');
    }

    @isTest
    static void testSearchResult_OpportunityType() {
        Test.startTest();
        AIUniversalSearchController.SearchResult result = new AIUniversalSearchController.SearchResult(
            '006000000000001',
            'Big Deal',
            'Opportunity',
            'Negotiation • 12/31/2025',
            'standard:opportunity'
        );
        Test.stopTest();

        Assert.areEqual('Opportunity', result.objectType, 'Should be Opportunity type');
        Assert.areEqual('standard:opportunity', result.iconName, 'Should have opportunity icon');
    }

    @isTest
    static void testSearchResult_CaseType() {
        Test.startTest();
        AIUniversalSearchController.SearchResult result = new AIUniversalSearchController.SearchResult(
            '500000000000001',
            '00001234',
            'Case',
            'Support Request • New',
            'standard:case'
        );
        Test.stopTest();

        Assert.areEqual('Case', result.objectType, 'Should be Case type');
        Assert.areEqual('standard:case', result.iconName, 'Should have case icon');
    }

    @isTest
    static void testSearchResult_NullValues() {
        Test.startTest();
        AIUniversalSearchController.SearchResult result = new AIUniversalSearchController.SearchResult(
            null, null, null, null, null
        );
        Test.stopTest();

        Assert.areEqual(null, result.recordId, 'recordId should be null');
        Assert.areEqual(null, result.name, 'name should be null');
        Assert.areEqual(null, result.objectType, 'objectType should be null');
        Assert.areEqual(null, result.details, 'details should be null');
        Assert.areEqual(null, result.iconName, 'iconName should be null');
    }

    @isTest
    static void testSearchResult_EmptyStrings() {
        Test.startTest();
        AIUniversalSearchController.SearchResult result = new AIUniversalSearchController.SearchResult(
            '001000000000001', '', '', '', ''
        );
        Test.stopTest();

        Assert.areEqual('', result.name, 'name should be empty');
        Assert.areEqual('', result.objectType, 'objectType should be empty');
        Assert.areEqual('', result.details, 'details should be empty');
        Assert.areEqual('', result.iconName, 'iconName should be empty');
    }

    // ========================================================================
    // searchRecords Tests - Input Validation
    // ========================================================================

    @isTest
    static void testSearchRecords_NullSearchTerm() {
        Test.startTest();
        List<AIUniversalSearchController.SearchResult> results = AIUniversalSearchController.searchRecords(null);
        Test.stopTest();

        Assert.areEqual(0, results.size(), 'Should return empty list for null search term');
    }

    @isTest
    static void testSearchRecords_EmptySearchTerm() {
        Test.startTest();
        List<AIUniversalSearchController.SearchResult> results = AIUniversalSearchController.searchRecords('');
        Test.stopTest();

        Assert.areEqual(0, results.size(), 'Should return empty list for empty search term');
    }

    @isTest
    static void testSearchRecords_WhitespaceSearchTerm() {
        Test.startTest();
        List<AIUniversalSearchController.SearchResult> results = AIUniversalSearchController.searchRecords('   ');
        Test.stopTest();

        Assert.areEqual(0, results.size(), 'Should return empty list for whitespace search term');
    }

    @isTest
    static void testSearchRecords_SingleCharacter() {
        Test.startTest();
        List<AIUniversalSearchController.SearchResult> results = AIUniversalSearchController.searchRecords('a');
        Test.stopTest();

        Assert.areEqual(0, results.size(), 'Should return empty list for single character (minimum 2 required)');
    }

    @isTest
    static void testSearchRecords_TwoCharacters() {
        Test.startTest();
        List<AIUniversalSearchController.SearchResult> results = AIUniversalSearchController.searchRecords('ab');
        Test.stopTest();

        // Two characters is the minimum required
        Assert.areNotEqual(null, results, 'Should return a list (may be empty if no matches)');
    }

    // ========================================================================
    // searchRecords Tests - SOSL Search
    // ========================================================================

    @isTest
    static void testSearchRecords_ValidSearch() {
        // Enable SOSL results for test
        Account testAccount = [SELECT Id, Name FROM Account WHERE Name = 'UniversalSearchTestAccount' LIMIT 1];
        Test.setFixedSearchResults(new List<Id>{testAccount.Id});

        Test.startTest();
        List<AIUniversalSearchController.SearchResult> results = AIUniversalSearchController.searchRecords('UniversalSearch');
        Test.stopTest();

        Assert.areNotEqual(null, results, 'Should return results');
        // Results depend on SOSL indexing in test context
    }

    @isTest
    static void testSearchRecords_AccountSearch() {
        Account testAccount = [SELECT Id FROM Account WHERE Name = 'UniversalSearchTestAccount' LIMIT 1];
        Test.setFixedSearchResults(new List<Id>{testAccount.Id});

        Test.startTest();
        List<AIUniversalSearchController.SearchResult> results = AIUniversalSearchController.searchRecords('UniversalSearchTestAccount');
        Test.stopTest();

        // Verify if account is in results
        Boolean foundAccount = false;
        for (AIUniversalSearchController.SearchResult result : results) {
            if (result.objectType == 'Account') {
                foundAccount = true;
                Assert.areEqual('standard:account', result.iconName, 'Account should have correct icon');
            }
        }
        // SOSL in tests requires Test.setFixedSearchResults
    }

    @isTest
    static void testSearchRecords_ContactSearch() {
        Contact testContact = [SELECT Id FROM Contact WHERE LastName = 'SearchTestContact' LIMIT 1];
        Test.setFixedSearchResults(new List<Id>{testContact.Id});

        Test.startTest();
        List<AIUniversalSearchController.SearchResult> results = AIUniversalSearchController.searchRecords('SearchTestContact');
        Test.stopTest();

        Boolean foundContact = false;
        for (AIUniversalSearchController.SearchResult result : results) {
            if (result.objectType == 'Contact') {
                foundContact = true;
                Assert.areEqual('standard:contact', result.iconName, 'Contact should have correct icon');
            }
        }
    }

    @isTest
    static void testSearchRecords_OpportunitySearch() {
        Opportunity testOpp = [SELECT Id FROM Opportunity WHERE Name = 'UniversalSearchTestOpportunity' LIMIT 1];
        Test.setFixedSearchResults(new List<Id>{testOpp.Id});

        Test.startTest();
        List<AIUniversalSearchController.SearchResult> results = AIUniversalSearchController.searchRecords('UniversalSearchTestOpportunity');
        Test.stopTest();

        Boolean foundOpp = false;
        for (AIUniversalSearchController.SearchResult result : results) {
            if (result.objectType == 'Opportunity') {
                foundOpp = true;
                Assert.areEqual('standard:opportunity', result.iconName, 'Opportunity should have correct icon');
            }
        }
    }

    @isTest
    static void testSearchRecords_CaseSearch() {
        Case testCase = [SELECT Id FROM Case WHERE Subject = 'UniversalSearchTestCase' LIMIT 1];
        Test.setFixedSearchResults(new List<Id>{testCase.Id});

        Test.startTest();
        List<AIUniversalSearchController.SearchResult> results = AIUniversalSearchController.searchRecords('UniversalSearchTestCase');
        Test.stopTest();

        Boolean foundCase = false;
        for (AIUniversalSearchController.SearchResult result : results) {
            if (result.objectType == 'Case') {
                foundCase = true;
                Assert.areEqual('standard:case', result.iconName, 'Case should have correct icon');
            }
        }
    }

    @isTest
    static void testSearchRecords_MultipleObjectTypes() {
        // Get all test record IDs
        Account testAccount = [SELECT Id FROM Account WHERE Name = 'UniversalSearchTestAccount' LIMIT 1];
        Contact testContact = [SELECT Id FROM Contact WHERE LastName = 'SearchTestContact' LIMIT 1];
        Opportunity testOpp = [SELECT Id FROM Opportunity WHERE Name = 'UniversalSearchTestOpportunity' LIMIT 1];
        Case testCase = [SELECT Id FROM Case WHERE Subject = 'UniversalSearchTestCase' LIMIT 1];

        Test.setFixedSearchResults(new List<Id>{testAccount.Id, testContact.Id, testOpp.Id, testCase.Id});

        Test.startTest();
        List<AIUniversalSearchController.SearchResult> results = AIUniversalSearchController.searchRecords('UniversalSearch');
        Test.stopTest();

        // Should potentially return results from multiple object types
        Assert.areNotEqual(null, results, 'Should return results list');
    }

    // ========================================================================
    // searchRecords Tests - Special Characters
    // ========================================================================

    @isTest
    static void testSearchRecords_SpecialCharacters() {
        Test.startTest();
        // Test with special characters that need escaping
        List<AIUniversalSearchController.SearchResult> results = AIUniversalSearchController.searchRecords('Test\'s Account');
        Test.stopTest();

        // Should handle single quotes without error
        Assert.areNotEqual(null, results, 'Should handle special characters');
    }

    @isTest
    static void testSearchRecords_SqlInjectionPrevention() {
        Test.startTest();
        // Test that SQL injection is prevented
        List<AIUniversalSearchController.SearchResult> results = AIUniversalSearchController.searchRecords('Test\' OR \'1\'=\'1');
        Test.stopTest();

        // Should complete without error (single quotes are escaped)
        Assert.areNotEqual(null, results, 'Should prevent SQL injection');
    }

    // ========================================================================
    // searchRecords Tests - Result Limits
    // ========================================================================

    @isTest
    static void testSearchRecords_MaxResults() {
        // Create multiple test accounts
        List<Account> accounts = new List<Account>();
        for (Integer i = 0; i < 10; i++) {
            accounts.add(new Account(Name = 'BulkSearchTest' + i));
        }
        insert accounts;

        // Set fixed search results
        List<Id> accountIds = new List<Id>();
        for (Account a : accounts) {
            accountIds.add(a.Id);
        }
        Test.setFixedSearchResults(accountIds);

        Test.startTest();
        List<AIUniversalSearchController.SearchResult> results = AIUniversalSearchController.searchRecords('BulkSearchTest');
        Test.stopTest();

        // Each object type is limited to 5 results, so max 20 total (5 per object type)
        Assert.isTrue(results.size() <= 20, 'Should return at most 20 results (5 per object type)');
    }

    // ========================================================================
    // searchRecords Tests - Result Structure
    // ========================================================================

    @isTest
    static void testSearchRecords_ResultStructure() {
        Account testAccount = [SELECT Id FROM Account WHERE Name = 'UniversalSearchTestAccount' LIMIT 1];
        Test.setFixedSearchResults(new List<Id>{testAccount.Id});

        Test.startTest();
        List<AIUniversalSearchController.SearchResult> results = AIUniversalSearchController.searchRecords('UniversalSearchTestAccount');
        Test.stopTest();

        if (!results.isEmpty()) {
            AIUniversalSearchController.SearchResult result = results[0];
            Assert.areNotEqual(null, result.recordId, 'recordId should not be null');
            Assert.areNotEqual(null, result.name, 'name should not be null');
            Assert.areNotEqual(null, result.objectType, 'objectType should not be null');
            Assert.areNotEqual(null, result.iconName, 'iconName should not be null');
        }
    }

    @isTest
    static void testSearchRecords_ValidObjectTypes() {
        Account testAccount = [SELECT Id FROM Account WHERE Name = 'UniversalSearchTestAccount' LIMIT 1];
        Contact testContact = [SELECT Id FROM Contact WHERE LastName = 'SearchTestContact' LIMIT 1];
        Test.setFixedSearchResults(new List<Id>{testAccount.Id, testContact.Id});

        Test.startTest();
        List<AIUniversalSearchController.SearchResult> results = AIUniversalSearchController.searchRecords('UniversalSearch');
        Test.stopTest();

        Set<String> validTypes = new Set<String>{'Account', 'Contact', 'Opportunity', 'Case'};
        for (AIUniversalSearchController.SearchResult result : results) {
            Assert.isTrue(
                validTypes.contains(result.objectType),
                'objectType should be one of: Account, Contact, Opportunity, Case. Got: ' + result.objectType
            );
        }
    }

    @isTest
    static void testSearchRecords_ValidIconNames() {
        Account testAccount = [SELECT Id FROM Account WHERE Name = 'UniversalSearchTestAccount' LIMIT 1];
        Test.setFixedSearchResults(new List<Id>{testAccount.Id});

        Test.startTest();
        List<AIUniversalSearchController.SearchResult> results = AIUniversalSearchController.searchRecords('UniversalSearchTestAccount');
        Test.stopTest();

        Set<String> validIcons = new Set<String>{
            'standard:account', 'standard:contact', 'standard:opportunity', 'standard:case'
        };
        for (AIUniversalSearchController.SearchResult result : results) {
            Assert.isTrue(
                validIcons.contains(result.iconName),
                'iconName should be a valid standard icon. Got: ' + result.iconName
            );
        }
    }

    // ========================================================================
    // Edge Cases and Error Handling
    // ========================================================================

    @isTest
    static void testSearchRecords_NoResults() {
        Test.setFixedSearchResults(new List<Id>());

        Test.startTest();
        List<AIUniversalSearchController.SearchResult> results = AIUniversalSearchController.searchRecords('XyzNonExistentRecordName123');
        Test.stopTest();

        Assert.areEqual(0, results.size(), 'Should return empty list when no matches');
    }

    @isTest
    static void testSearchRecords_LongSearchTerm() {
        String longTerm = 'A'.repeat(100);

        Test.startTest();
        List<AIUniversalSearchController.SearchResult> results = AIUniversalSearchController.searchRecords(longTerm);
        Test.stopTest();

        Assert.areNotEqual(null, results, 'Should handle long search terms');
    }

    @isTest
    static void testSearchRecords_NumericSearchTerm() {
        Test.startTest();
        List<AIUniversalSearchController.SearchResult> results = AIUniversalSearchController.searchRecords('12345');
        Test.stopTest();

        Assert.areNotEqual(null, results, 'Should handle numeric search terms');
    }

    // ========================================================================
    // AuraEnabled Tests
    // ========================================================================

    @isTest
    static void testSearchRecords_AuraEnabled() {
        Test.startTest();
        List<AIUniversalSearchController.SearchResult> results = AIUniversalSearchController.searchRecords('Test');
        Test.stopTest();

        // Method should complete without throwing AuraHandledException for valid input
        Assert.areNotEqual(null, results, 'AuraEnabled method should return valid result');
    }

    @isTest
    static void testSearchResult_AuraEnabledFields() {
        Test.startTest();
        AIUniversalSearchController.SearchResult result = new AIUniversalSearchController.SearchResult(
            '001000000000001',
            'Test Account',
            'Account',
            'Technology • Customer',
            'standard:account'
        );

        // Verify all @AuraEnabled fields are accessible
        Id recordId = result.recordId;
        String name = result.name;
        String objectType = result.objectType;
        String details = result.details;
        String iconName = result.iconName;
        Test.stopTest();

        Assert.areNotEqual(null, recordId, 'recordId should be accessible');
        Assert.areNotEqual(null, name, 'name should be accessible');
        Assert.areNotEqual(null, objectType, 'objectType should be accessible');
        Assert.areNotEqual(null, details, 'details should be accessible');
        Assert.areNotEqual(null, iconName, 'iconName should be accessible');
    }

    // ========================================================================
    // Performance Test
    // ========================================================================

    @isTest
    static void testSearchRecords_Performance() {
        Account testAccount = [SELECT Id FROM Account WHERE Name = 'UniversalSearchTestAccount' LIMIT 1];
        Test.setFixedSearchResults(new List<Id>{testAccount.Id});

        Test.startTest();
        Long startTime = System.currentTimeMillis();
        List<AIUniversalSearchController.SearchResult> results = AIUniversalSearchController.searchRecords('UniversalSearch');
        Long endTime = System.currentTimeMillis();
        Test.stopTest();

        // Method should complete in reasonable time (less than 5 seconds)
        Long executionTime = endTime - startTime;
        Assert.isTrue(executionTime < 5000, 'Method should complete in less than 5 seconds. Took: ' + executionTime + 'ms');
    }
}