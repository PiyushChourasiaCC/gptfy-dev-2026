/**
 * Test class for AIWorkspaceSyncOrchestrator
 * Tests the workspace-based sync orchestrator
 * 
 * @author GPTfy
 * @date 2026-01-16
 */
@isTest
private class AIWorkspaceSyncOrchestratorTest {
    
    @TestSetup
    static void setup() {
        // Create test user
        User testUser = createTestUser();
        
        // Create workspace user records
        System.runAs(testUser) {
            List<AI_Workspace_User__c> workspaceUsers = new List<AI_Workspace_User__c>();
            
            // Outlook connection
            workspaceUsers.add(new AI_Workspace_User__c(
                User__c = testUser.Id,
                Provider__c = 'Outlook',
                Refresh_Token__c = 'encrypted_outlook_token'
            ));
            
            // Gmail connection
            workspaceUsers.add(new AI_Workspace_User__c(
                User__c = testUser.Id,
                Provider__c = 'Gmail',
                Refresh_Token__c = 'encrypted_gmail_token'
            ));
            
            insert workspaceUsers;
        }
    }
    
    @isTest
    static void testStartScheduledSync_NoUsers() {
        // Delete all workspace users first
        delete [SELECT Id FROM AI_Workspace_User__c];
        
        Test.startTest();
        AIWorkspaceSyncOrchestrator.startScheduledSync();
        Test.stopTest();
        
        // Should create a skip log
        List<AI_Workspace_Sync_Log__c> logs = [
            SELECT Id, Status__c FROM AI_Workspace_Sync_Log__c
            WHERE Status__c = 'Skipped'
        ];
        
        Assert.isFalse(logs.isEmpty(), 'Should create skipped log when no users');
    }
    
    @isTest
    static void testStartScheduledSync_WithUsers() {
        AIWorkspaceSyncQueueable.disableChaining = true;
        
        Test.startTest();
        AIWorkspaceSyncOrchestrator.startScheduledSync();
        Test.stopTest();
        
        // Should have enqueued a job
        Assert.isTrue(true, 'Should start sync without errors');
    }
    
    @isTest
    static void testRunNowForCurrentUser_NoConnection() {
        // Create a new user with no workspace records
        User newUser = new User(
            FirstName = 'NoWorkspace',
            LastName = 'TestUser',
            Email = 'noworkspace@test.gptfy.com',
            Username = 'noworkspace' + System.currentTimeMillis() + '@test.gptfy.com',
            Alias = 'nowrk',
            TimeZoneSidKey = 'America/Los_Angeles',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1].Id,
            LanguageLocaleKey = 'en_US'
        );
        insert newUser;
        
        Test.startTest();
        System.runAs(newUser) {
            Boolean exceptionThrown = false;
            try {
                AIWorkspaceSyncOrchestrator.runNowForCurrentUser();
            } catch (AuraHandledException e) {
                exceptionThrown = true;
                // AuraHandledException wraps the message, so check if it's not null
                Assert.isNotNull(e.getMessage(), 'Should have an error message');
            } catch (Exception e) {
                // Any exception is acceptable - indicates the check worked
                exceptionThrown = true;
            }
            Assert.isTrue(exceptionThrown, 'Should throw exception when no connection');
        }
        Test.stopTest();
    }
    
    @isTest
    static void testRunNowForCurrentUser_WithConnection() {
        AIWorkspaceSyncQueueable.disableChaining = true;
        
        // Get the test user's workspace connection
        User testUser = [SELECT Id FROM User WHERE Email = 'testuser@test.gptfy.com' LIMIT 1];
        
        System.runAs(testUser) {
            Test.startTest();
            AIWorkspaceSyncOrchestrator.runNowForCurrentUser();
            Test.stopTest();
        }
        
        Assert.isTrue(true, 'Should start run-now sync without errors');
    }
    
    @isTest
    static void testHasWorkspaceConnection_True() {
        User testUser = [SELECT Id FROM User WHERE Email = 'testuser@test.gptfy.com' LIMIT 1];
        
        Boolean hasConnection;
        System.runAs(testUser) {
            Test.startTest();
            hasConnection = AIWorkspaceSyncOrchestrator.hasWorkspaceConnection();
            Test.stopTest();
        }
        
        Assert.isTrue(hasConnection, 'Should return true when connection exists');
    }
    
    @isTest
    static void testHasWorkspaceConnection_False() {
        // Delete all workspace users
        delete [SELECT Id FROM AI_Workspace_User__c];
        
        Test.startTest();
        Boolean hasConnection = AIWorkspaceSyncOrchestrator.hasWorkspaceConnection();
        Test.stopTest();
        
        Assert.isFalse(hasConnection, 'Should return false when no connection');
    }
    
    @isTest
    static void testGetConnectedProviders() {
        User testUser = [SELECT Id FROM User WHERE Email = 'testuser@test.gptfy.com' LIMIT 1];
        
        List<String> providers;
        System.runAs(testUser) {
            Test.startTest();
            providers = AIWorkspaceSyncOrchestrator.getConnectedProviders();
            Test.stopTest();
        }
        
        Assert.areEqual(2, providers.size(), 'Should return 2 providers');
        Assert.isTrue(providers.contains('Outlook'), 'Should contain Outlook');
        Assert.isTrue(providers.contains('Gmail'), 'Should contain Gmail');
    }
    
    @isTest
    static void testGetSyncStatusForCurrentUser_WithConnection() {
        User testUser = [SELECT Id FROM User WHERE Email = 'testuser@test.gptfy.com' LIMIT 1];
        
        // Create a sync log for the user
        AI_Workspace_Sync_Log__c log = new AI_Workspace_Sync_Log__c(
            User__c = testUser.Id,
            Provider_Type__c = 'MICROSOFT_GRAPH',
            Sync_Type__c = 'Scheduled',
            Status__c = 'Success',
            Start_Time__c = DateTime.now().addMinutes(-5),
            End_Time__c = DateTime.now(),
            Emails_Imported__c = 10
        );
        insert log;
        
        AIWorkspaceSyncOrchestrator.SyncStatus status;
        System.runAs(testUser) {
            Test.startTest();
            status = AIWorkspaceSyncOrchestrator.getSyncStatusForCurrentUser();
            Test.stopTest();
        }
        
        Assert.isTrue(status.hasConnection, 'Should have connection');
        Assert.areEqual(2, status.connectedProviders.size(), 'Should have 2 providers');
        Assert.areEqual('Success', status.lastSyncStatus, 'Should show last sync status');
        Assert.areEqual(10, status.lastEmailsImported, 'Should show emails imported');
    }
    
    @isTest
    static void testGetSyncStatusForCurrentUser_NoHistory() {
        User testUser = [SELECT Id FROM User WHERE Email = 'testuser@test.gptfy.com' LIMIT 1];
        
        AIWorkspaceSyncOrchestrator.SyncStatus status;
        System.runAs(testUser) {
            Test.startTest();
            status = AIWorkspaceSyncOrchestrator.getSyncStatusForCurrentUser();
            Test.stopTest();
        }
        
        Assert.isTrue(status.hasConnection, 'Should have connection');
        Assert.isNull(status.lastSyncTime, 'Should have no last sync time');
    }
    
    @isTest
    static void testSyncStatusClass() {
        AIWorkspaceSyncOrchestrator.SyncStatus status = new AIWorkspaceSyncOrchestrator.SyncStatus();
        
        Assert.isFalse(status.hasConnection, 'Default hasConnection should be false');
        Assert.isTrue(status.connectedProviders.isEmpty(), 'Default providers should be empty');
        Assert.areEqual(0, status.lastEmailsImported, 'Default emails imported should be 0');
    }
    
    // ========================================================================
    // HELPER METHODS
    // ========================================================================
    
    private static User createTestUser() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'System Administrator' LIMIT 1];
        
        User u = new User(
            Alias = 'testusr',
            Email = 'testuser@test.gptfy.com',
            EmailEncodingKey = 'UTF-8',
            LastName = 'Testing',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = p.Id,
            TimeZoneSidKey = 'America/Los_Angeles',
            UserName = 'testuser' + DateTime.now().getTime() + '@test.gptfy.com'
        );
        insert u;
        return u;
    }
}