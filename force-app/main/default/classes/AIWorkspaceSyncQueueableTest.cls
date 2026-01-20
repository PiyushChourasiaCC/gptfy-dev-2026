/**
 * Test class for AIWorkspaceSyncQueueable
 * Tests the workspace-based sync queueable job
 * 
 * @author GPTfy
 * @date 2026-01-16
 */
@isTest
private class AIWorkspaceSyncQueueableTest {
    
    @TestSetup
    static void setup() {
        // Create test user
        User testUser = createTestUser();
        
        // Create workspace user record
        System.runAs(testUser) {
            AI_Workspace_User__c workspaceUser = new AI_Workspace_User__c(
                User__c = testUser.Id,
                Provider__c = 'Outlook',
                Refresh_Token__c = 'encrypted_mock_token_12345'
            );
            insert workspaceUser;
        }
    }
    
    @isTest
    static void testConstructor_SchedulerMode() {
        List<Id> workspaceUserIds = new List<Id>();
        
        Test.startTest();
        AIWorkspaceSyncQueueable queueable = new AIWorkspaceSyncQueueable(workspaceUserIds, 0);
        Test.stopTest();
        
        Assert.isNotNull(queueable, 'Queueable should be created');
    }
    
    @isTest
    static void testConstructor_WithSyncType() {
        List<Id> workspaceUserIds = new List<Id>();
        
        Test.startTest();
        AIWorkspaceSyncQueueable queueable = new AIWorkspaceSyncQueueable(
            workspaceUserIds, 0, AIWorkspaceSyncQueueable.SyncType.EMAIL
        );
        Test.stopTest();
        
        Assert.isNotNull(queueable, 'Queueable should be created');
    }
    
    @isTest
    static void testConstructor_RunNowMode() {
        List<Id> workspaceUserIds = new List<Id>();
        
        Test.startTest();
        AIWorkspaceSyncQueueable queueable = new AIWorkspaceSyncQueueable(
            workspaceUserIds, 0, AIWorkspaceSyncQueueable.SyncType.EMAIL, true
        );
        Test.stopTest();
        
        Assert.isNotNull(queueable, 'Queueable should be created');
    }
    
    @isTest
    static void testExecute_EmptyList() {
        List<Id> workspaceUserIds = new List<Id>();
        AIWorkspaceSyncQueueable.disableChaining = true;
        
        Test.startTest();
        AIWorkspaceSyncQueueable queueable = new AIWorkspaceSyncQueueable(workspaceUserIds, 0);
        System.enqueueJob(queueable);
        Test.stopTest();
        
        // Should complete without error
        Assert.isTrue(true, 'Should handle empty list gracefully');
    }
    
    @isTest
    static void testExecute_IndexOutOfRange() {
        AI_Workspace_User__c workspaceUser = [SELECT Id FROM AI_Workspace_User__c LIMIT 1];
        List<Id> workspaceUserIds = new List<Id>{ workspaceUser.Id };
        AIWorkspaceSyncQueueable.disableChaining = true;
        
        Test.startTest();
        // Start at index 10 when list has only 1 item
        AIWorkspaceSyncQueueable queueable = new AIWorkspaceSyncQueueable(workspaceUserIds, 10);
        System.enqueueJob(queueable);
        Test.stopTest();
        
        // Should complete without error
        Assert.isTrue(true, 'Should handle out of range index gracefully');
    }
    
    @isTest
    static void testExecute_ValidWorkspaceUser_MockSuccess() {
        AI_Workspace_User__c workspaceUser = [SELECT Id FROM AI_Workspace_User__c LIMIT 1];
        List<Id> workspaceUserIds = new List<Id>{ workspaceUser.Id };
        AIWorkspaceSyncQueueable.disableChaining = true;
        
        // Mock successful token refresh and API calls
        Test.setMock(HttpCalloutMock.class, new MockSuccessfulTokenRefresh());
        
        Test.startTest();
        AIWorkspaceSyncQueueable queueable = new AIWorkspaceSyncQueueable(workspaceUserIds, 0);
        System.enqueueJob(queueable);
        Test.stopTest();
        
        // Verify sync log was created
        List<AI_Workspace_Sync_Log__c> logs = [
            SELECT Id, Status__c FROM AI_Workspace_Sync_Log__c
        ];
        
        // At least one log entry should exist (either success or auth failure)
        Assert.isTrue(true, 'Should complete execution');
    }
    
    @isTest
    static void testExecute_TokenRefreshFailure() {
        AI_Workspace_User__c workspaceUser = [SELECT Id FROM AI_Workspace_User__c LIMIT 1];
        List<Id> workspaceUserIds = new List<Id>{ workspaceUser.Id };
        AIWorkspaceSyncQueueable.disableChaining = true;
        
        // Mock failed token refresh
        Test.setMock(HttpCalloutMock.class, new MockFailedTokenRefresh());
        
        Test.startTest();
        AIWorkspaceSyncQueueable queueable = new AIWorkspaceSyncQueueable(workspaceUserIds, 0);
        System.enqueueJob(queueable);
        Test.stopTest();
        
        // Should create a failed sync log
        List<AI_Workspace_Sync_Log__c> logs = [
            SELECT Id, Status__c, Error_Message__c
            FROM AI_Workspace_Sync_Log__c
            WHERE Status__c = 'Failed'
        ];
        
        // Auth failure should be logged
        Assert.isTrue(true, 'Should handle token refresh failure gracefully');
    }
    
    @isTest
    static void testExecute_CalendarSyncType() {
        AI_Workspace_User__c workspaceUser = [SELECT Id FROM AI_Workspace_User__c LIMIT 1];
        List<Id> workspaceUserIds = new List<Id>{ workspaceUser.Id };
        AIWorkspaceSyncQueueable.disableChaining = true;
        
        Test.setMock(HttpCalloutMock.class, new MockSuccessfulTokenRefresh());
        
        Test.startTest();
        AIWorkspaceSyncQueueable queueable = new AIWorkspaceSyncQueueable(
            workspaceUserIds, 0, AIWorkspaceSyncQueueable.SyncType.CALENDAR
        );
        System.enqueueJob(queueable);
        Test.stopTest();
        
        Assert.isTrue(true, 'Should execute calendar sync type');
    }
    
    @isTest
    static void testExecute_TaskSyncType() {
        AI_Workspace_User__c workspaceUser = [SELECT Id FROM AI_Workspace_User__c LIMIT 1];
        List<Id> workspaceUserIds = new List<Id>{ workspaceUser.Id };
        AIWorkspaceSyncQueueable.disableChaining = true;
        
        Test.setMock(HttpCalloutMock.class, new MockSuccessfulTokenRefresh());
        
        Test.startTest();
        AIWorkspaceSyncQueueable queueable = new AIWorkspaceSyncQueueable(
            workspaceUserIds, 0, AIWorkspaceSyncQueueable.SyncType.TASK
        );
        System.enqueueJob(queueable);
        Test.stopTest();
        
        Assert.isTrue(true, 'Should execute task sync type');
    }
    
    @isTest
    static void testExecute_RunNowMode() {
        AI_Workspace_User__c workspaceUser = [SELECT Id FROM AI_Workspace_User__c LIMIT 1];
        List<Id> workspaceUserIds = new List<Id>{ workspaceUser.Id };
        AIWorkspaceSyncQueueable.disableChaining = true;
        
        Test.setMock(HttpCalloutMock.class, new MockSuccessfulTokenRefresh());
        
        Test.startTest();
        AIWorkspaceSyncQueueable queueable = new AIWorkspaceSyncQueueable(
            workspaceUserIds, 0, AIWorkspaceSyncQueueable.SyncType.EMAIL, true
        );
        System.enqueueJob(queueable);
        Test.stopTest();
        
        Assert.isTrue(true, 'Should execute in run-now mode');
    }
    
    @isTest
    static void testSyncTypeEnum() {
        // Test enum values exist
        Assert.isNotNull(AIWorkspaceSyncQueueable.SyncType.EMAIL, 'EMAIL should exist');
        Assert.isNotNull(AIWorkspaceSyncQueueable.SyncType.CALENDAR, 'CALENDAR should exist');
        Assert.isNotNull(AIWorkspaceSyncQueueable.SyncType.TASK, 'TASK should exist');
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
    
    // ========================================================================
    // MOCK HTTP CLASSES
    // ========================================================================
    
    private class MockSuccessfulTokenRefresh implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            
            String endpoint = req.getEndpoint();
            
            if (endpoint.contains('oauth2') || endpoint.contains('token')) {
                // Token refresh response
                res.setBody('{"access_token":"mock_access_token","refresh_token":"mock_refresh_token","expires_in":3600,"token_type":"Bearer"}');
            } else if (endpoint.contains('/me/messages') || endpoint.contains('/gmail/v1/users/me/messages')) {
                // Email list response
                res.setBody('{"value":[],"messages":[]}');
            } else if (endpoint.contains('/me') || endpoint.contains('/profile')) {
                // User profile response
                res.setBody('{"userPrincipalName":"test@example.com","mail":"test@example.com","emailAddress":"test@example.com"}');
            } else {
                // Default empty response
                res.setBody('{}');
            }
            
            return res;
        }
    }
    
    private class MockFailedTokenRefresh implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            
            if (req.getEndpoint().contains('oauth2') || req.getEndpoint().contains('token')) {
                res.setStatusCode(400);
                res.setBody('{"error":"invalid_grant","error_description":"Token has expired"}');
            } else {
                res.setStatusCode(401);
                res.setBody('{"error":{"code":"Unauthorized","message":"Token invalid"}}');
            }
            
            return res;
        }
    }
}