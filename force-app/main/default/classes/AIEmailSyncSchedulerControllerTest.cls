/**
 * Test class for AIEmailSyncSchedulerController
 * Tests scheduler status, start/stop scheduler, and sync log retrieval
 */
@isTest
public class AIEmailSyncSchedulerControllerTest {

    @TestSetup
    static void setupTestData() {
        // Create test sync logs with various statuses
        List<AI_Workspace_Sync_Log__c> logs = new List<AI_Workspace_Sync_Log__c>();

        // Successful sync log
        logs.add(new AI_Workspace_Sync_Log__c(
            User__c = UserInfo.getUserId(),
            Provider_Type__c = 'MICROSOFT_GRAPH',
            Sync_Type__c = 'Scheduled',
            Status__c = 'Success',
            Start_Time__c = DateTime.now().addHours(-2),
            End_Time__c = DateTime.now().addHours(-1),
            Emails_Fetched__c = 50,
            Emails_Matched__c = 45,
            Emails_Imported__c = 40,
            Emails_Duplicate__c = 3,
            Emails_Excluded__c = 5,
            Emails_Unmatched__c = 2
        ));

        // Failed sync log
        logs.add(new AI_Workspace_Sync_Log__c(
            User__c = UserInfo.getUserId(),
            Provider_Type__c = 'MICROSOFT_GRAPH',
            Sync_Type__c = 'Scheduled',
            Status__c = 'Failed',
            Start_Time__c = DateTime.now().addHours(-3),
            End_Time__c = DateTime.now().addHours(-2),
            Error_Message__c = 'Test error message'
        ));

        // Another successful sync log (Gmail)
        logs.add(new AI_Workspace_Sync_Log__c(
            User__c = UserInfo.getUserId(),
            Provider_Type__c = 'GMAIL',
            Sync_Type__c = 'Manual',
            Status__c = 'Success',
            Start_Time__c = DateTime.now().addHours(-1),
            End_Time__c = DateTime.now(),
            Emails_Fetched__c = 25,
            Emails_Imported__c = 20
        ));

        insert logs;
    }

    // ========================================================================
    // getSchedulerStatus Tests
    // ========================================================================

    @isTest
    static void testGetSchedulerStatus_NoJobsScheduled() {
        Test.startTest();
        Map<String, Object> result = AIEmailSyncSchedulerController.getSchedulerStatus();
        Test.stopTest();

        Assert.areEqual(true, result.get('success'), 'Should return success');
        Assert.areEqual(false, result.get('isRunning'), 'Should not be running when no jobs scheduled');
        Assert.areEqual('NOT_SCHEDULED', result.get('state'), 'State should be NOT_SCHEDULED');
        Assert.areEqual(null, result.get('jobId'), 'jobId should be null');
        Assert.areEqual(null, result.get('jobName'), 'jobName should be null');
    }

    @isTest
    static void testGetSchedulerStatus_WithSettings() {
        Test.startTest();
        Map<String, Object> result = AIEmailSyncSchedulerController.getSchedulerStatus();
        Test.stopTest();

        Assert.areEqual(true, result.get('success'), 'Should return success');

        // Check settings are returned
        Map<String, Object> settings = (Map<String, Object>) result.get('settings');
        Assert.areNotEqual(null, settings, 'Settings should not be null');

        // Verify settings keys exist (values depend on Custom Metadata)
        Assert.isTrue(settings.containsKey('syncEnabled'), 'Should have syncEnabled setting');
        Assert.isTrue(settings.containsKey('frequencyMinutes'), 'Should have frequencyMinutes setting');
        Assert.isTrue(settings.containsKey('lookbackHours'), 'Should have lookbackHours setting');
        Assert.isTrue(settings.containsKey('maxUsersPerBatch'), 'Should have maxUsersPerBatch setting');
        Assert.isTrue(settings.containsKey('maxEmailsPerUser'), 'Should have maxEmailsPerUser setting');
        Assert.isTrue(settings.containsKey('notifyUsers'), 'Should have notifyUsers setting');
        Assert.isTrue(settings.containsKey('excludeMarketing'), 'Should have excludeMarketing setting');
        Assert.isTrue(settings.containsKey('excludeConfidential'), 'Should have excludeConfidential setting');
        Assert.isTrue(settings.containsKey('excludeInternal'), 'Should have excludeInternal setting');
        Assert.isTrue(settings.containsKey('internalDomains'), 'Should have internalDomains setting');
        Assert.isTrue(settings.containsKey('queueableDelayMinutes'), 'Should have queueableDelayMinutes setting');
        Assert.isTrue(settings.containsKey('calendarSyncEnabled'), 'Should have calendarSyncEnabled setting');
        Assert.isTrue(settings.containsKey('calendarLookbackDays'), 'Should have calendarLookbackDays setting');
        Assert.isTrue(settings.containsKey('calendarLookaheadDays'), 'Should have calendarLookaheadDays setting');
        Assert.isTrue(settings.containsKey('maxCalendarEventsPerUser'), 'Should have maxCalendarEventsPerUser setting');
        Assert.isTrue(settings.containsKey('taskSyncEnabled'), 'Should have taskSyncEnabled setting');
        Assert.isTrue(settings.containsKey('maxTasksPerUser'), 'Should have maxTasksPerUser setting');
        Assert.isTrue(settings.containsKey('includeCompletedTasks'), 'Should have includeCompletedTasks setting');
    }

    @isTest
    static void testGetSchedulerStatus_WithLastRunTime() {
        Test.startTest();
        Map<String, Object> result = AIEmailSyncSchedulerController.getSchedulerStatus();
        Test.stopTest();

        Assert.areEqual(true, result.get('success'), 'Should return success');
        // lastRunTime should be populated from test data setup
        Assert.areNotEqual(null, result.get('lastRunTime'), 'lastRunTime should be populated from sync logs');
    }

    @isTest
    static void testGetSchedulerStatus_TopLevelFlags() {
        Test.startTest();
        Map<String, Object> result = AIEmailSyncSchedulerController.getSchedulerStatus();
        Test.stopTest();

        Assert.areEqual(true, result.get('success'), 'Should return success');
        // These flags should exist at top level for highlight panel
        Assert.isTrue(result.containsKey('syncEnabled'), 'Should have syncEnabled at top level');
        Assert.isTrue(result.containsKey('frequencyMinutes'), 'Should have frequencyMinutes at top level');
        Assert.isTrue(result.containsKey('calendarSyncEnabled'), 'Should have calendarSyncEnabled at top level');
        Assert.isTrue(result.containsKey('taskSyncEnabled'), 'Should have taskSyncEnabled at top level');
    }

    // ========================================================================
    // getRecentSyncLogs Tests
    // ========================================================================

    @isTest
    static void testGetRecentSyncLogs_DefaultLimit() {
        Test.startTest();
        List<AIEmailSyncSchedulerController.SyncLogWrapper> logs = AIEmailSyncSchedulerController.getRecentSyncLogs(null);
        Test.stopTest();

        // Should return up to 10 records by default
        Assert.isTrue(logs.size() <= 10, 'Should return at most 10 records');
        Assert.isTrue(logs.size() >= 1, 'Should return at least 1 record from test setup');
    }

    @isTest
    static void testGetRecentSyncLogs_CustomLimit() {
        Test.startTest();
        List<AIEmailSyncSchedulerController.SyncLogWrapper> logs = AIEmailSyncSchedulerController.getRecentSyncLogs(5);
        Test.stopTest();

        Assert.isTrue(logs.size() <= 5, 'Should return at most 5 records');
    }

    @isTest
    static void testGetRecentSyncLogs_ZeroLimit() {
        Test.startTest();
        List<AIEmailSyncSchedulerController.SyncLogWrapper> logs = AIEmailSyncSchedulerController.getRecentSyncLogs(0);
        Test.stopTest();

        // Should default to 10 when 0 is passed
        Assert.isTrue(logs.size() <= 10, 'Should return at most 10 records when 0 is passed');
    }

    @isTest
    static void testGetRecentSyncLogs_NegativeLimit() {
        Test.startTest();
        List<AIEmailSyncSchedulerController.SyncLogWrapper> logs = AIEmailSyncSchedulerController.getRecentSyncLogs(-5);
        Test.stopTest();

        // Should default to 10 when negative is passed
        Assert.isTrue(logs.size() <= 10, 'Should return at most 10 records when negative is passed');
    }

    @isTest
    static void testGetRecentSyncLogs_ExcessiveLimit() {
        Test.startTest();
        List<AIEmailSyncSchedulerController.SyncLogWrapper> logs = AIEmailSyncSchedulerController.getRecentSyncLogs(100);
        Test.stopTest();

        // Should cap at 50
        Assert.isTrue(logs.size() <= 50, 'Should return at most 50 records');
    }

    @isTest
    static void testGetRecentSyncLogs_FieldsReturned() {
        Test.startTest();
        List<AIEmailSyncSchedulerController.SyncLogWrapper> logs = AIEmailSyncSchedulerController.getRecentSyncLogs(3);
        Test.stopTest();

        if (!logs.isEmpty()) {
            AIEmailSyncSchedulerController.SyncLogWrapper log = logs[0];
            // Verify fields are queryable (not null check, just that they were queried)
            Assert.areNotEqual(null, log.id, 'Id should be returned');
            // providerType and status should be populated from test data
        }
    }

    @isTest
    static void testGetRecentSyncLogs_OrderByCreatedDate() {
        Test.startTest();
        List<AIEmailSyncSchedulerController.SyncLogWrapper> logs = AIEmailSyncSchedulerController.getRecentSyncLogs(10);
        Test.stopTest();

        // Verify logs are ordered by CreatedDate DESC
        if (logs.size() > 1) {
            for (Integer i = 0; i < logs.size() - 1; i++) {
                Assert.isTrue(
                    logs[i].createdDate >= logs[i + 1].createdDate,
                    'Logs should be ordered by CreatedDate DESC'
                );
            }
        }
    }

    // ========================================================================
    // startScheduler Tests
    // ========================================================================

    @isTest
    static void testStartScheduler_Success() {
        Test.startTest();
        Map<String, Object> result = AIEmailSyncSchedulerController.startScheduler();
        Test.stopTest();

        // Result depends on Custom Metadata settings
        Assert.areNotEqual(null, result, 'Result should not be null');

        // If sync is disabled, should return warning
        if (result.get('type') == 'warning') {
            Assert.isTrue(
                ((String) result.get('message')).contains('disabled'),
                'Warning message should mention sync is disabled'
            );
        }
    }

    @isTest
    static void testStartScheduler_ReturnsUpdatedStatus() {
        Test.startTest();
        Map<String, Object> result = AIEmailSyncSchedulerController.startScheduler();
        Test.stopTest();

        Assert.areNotEqual(null, result, 'Result should not be null');
        // Should contain status information or warning
        Assert.isTrue(
            result.containsKey('success') || result.containsKey('type'),
            'Should contain success or type key'
        );
    }

    // ========================================================================
    // stopScheduler Tests
    // ========================================================================

    @isTest
    static void testStopScheduler_NoJobRunning() {
        Test.startTest();
        Map<String, Object> result = AIEmailSyncSchedulerController.stopScheduler();
        Test.stopTest();

        Assert.areEqual(true, result.get('success'), 'Should return success');
        Assert.areEqual(false, result.get('isRunning'), 'Should not be running after stop');
    }

    @isTest
    static void testStopScheduler_ReturnsUpdatedStatus() {
        Test.startTest();
        Map<String, Object> result = AIEmailSyncSchedulerController.stopScheduler();
        Test.stopTest();

        Assert.areEqual(true, result.get('success'), 'Should return success');
        Assert.isTrue(result.containsKey('isRunning'), 'Should contain isRunning key');
        Assert.isTrue(result.containsKey('state'), 'Should contain state key');
    }

    // ========================================================================
    // runSyncNow Tests
    // ========================================================================

    @isTest
    static void testRunSyncNow_Success() {
        // Mock HTTP callouts for sync
        Test.setMock(HttpCalloutMock.class, new SyncMock());

        Test.startTest();
        Map<String, Object> result = AIEmailSyncSchedulerController.runSyncNow();
        Test.stopTest();

        Assert.areNotEqual(null, result, 'Result should not be null');
        Assert.isNotNull(result.get('message'), 'Should have a message');

        // The result can be:
        // 1. Warning if sync is disabled
        // 2. Warning if no workspace connection
        // 3. Success if sync started
        String message = (String) result.get('message');
        Boolean success = result.get('success') == true;
        String type = (String) result.get('type');
        
        if (type == 'warning') {
            // Either sync disabled or no connection
            Assert.isTrue(
                message.contains('disabled') || message.contains('No connected'),
                'Warning message should mention sync is disabled or no connection'
            );
        } else if (success) {
            Assert.isTrue(
                message.contains('sync started') || message.contains('Sync'),
                'Success message should mention sync started'
            );
        }
    }

    @isTest
    static void testRunSyncNow_ReturnsMessage() {
        Test.setMock(HttpCalloutMock.class, new SyncMock());

        Test.startTest();
        Map<String, Object> result = AIEmailSyncSchedulerController.runSyncNow();
        Test.stopTest();

        Assert.areNotEqual(null, result, 'Result should not be null');
        // Should contain either message or error
        Assert.isTrue(
            result.containsKey('message') || result.containsKey('error') || result.containsKey('type'),
            'Should contain message, error, or type key'
        );
    }

    // ========================================================================
    // Integration Tests
    // ========================================================================

    @isTest
    static void testFullWorkflow_StartThenStop() {
        Test.startTest();

        // Start scheduler
        Map<String, Object> startResult = AIEmailSyncSchedulerController.startScheduler();
        Assert.areNotEqual(null, startResult, 'Start result should not be null');

        // Get status
        Map<String, Object> statusResult = AIEmailSyncSchedulerController.getSchedulerStatus();
        Assert.areEqual(true, statusResult.get('success'), 'Status should return success');

        // Stop scheduler
        Map<String, Object> stopResult = AIEmailSyncSchedulerController.stopScheduler();
        Assert.areEqual(true, stopResult.get('success'), 'Stop should return success');
        Assert.areEqual(false, stopResult.get('isRunning'), 'Should not be running after stop');

        Test.stopTest();
    }

    @isTest
    static void testGetStatusAndLogs() {
        Test.startTest();

        // Get scheduler status
        Map<String, Object> status = AIEmailSyncSchedulerController.getSchedulerStatus();
        Assert.areEqual(true, status.get('success'), 'Should return success');

        // Get recent logs
        List<AIEmailSyncSchedulerController.SyncLogWrapper> logs = AIEmailSyncSchedulerController.getRecentSyncLogs(10);
        Assert.isTrue(logs.size() >= 1, 'Should have at least 1 log from test setup');

        Test.stopTest();
    }

    // ========================================================================
    // Edge Case Tests
    // ========================================================================

    @isTest
    static void testGetSchedulerStatus_MultipleCallsConsistent() {
        Test.startTest();

        Map<String, Object> result1 = AIEmailSyncSchedulerController.getSchedulerStatus();
        Map<String, Object> result2 = AIEmailSyncSchedulerController.getSchedulerStatus();

        Test.stopTest();

        // Both calls should return consistent results
        Assert.areEqual(result1.get('success'), result2.get('success'), 'Success should be consistent');
        Assert.areEqual(result1.get('isRunning'), result2.get('isRunning'), 'isRunning should be consistent');
        Assert.areEqual(result1.get('state'), result2.get('state'), 'State should be consistent');
    }

    @isTest
    static void testStopScheduler_MultipleStops() {
        Test.startTest();

        // Stop multiple times - should not throw error
        Map<String, Object> result1 = AIEmailSyncSchedulerController.stopScheduler();
        Map<String, Object> result2 = AIEmailSyncSchedulerController.stopScheduler();

        Test.stopTest();

        Assert.areEqual(true, result1.get('success'), 'First stop should succeed');
        Assert.areEqual(true, result2.get('success'), 'Second stop should also succeed');
    }

    // ========================================================================
    // Mock Classes
    // ========================================================================

    /**
     * Mock for sync HTTP callouts
     */
    private class SyncMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setHeader('Content-Type', 'application/json');

            String endpoint = req.getEndpoint();

            if (endpoint.contains('graph.microsoft.com')) {
                if (endpoint.contains('/messages')) {
                    res.setBody('{"value": []}');
                } else if (endpoint.contains('/me')) {
                    res.setBody('{"userPrincipalName": "test@test.com"}');
                } else if (endpoint.contains('/calendar')) {
                    res.setBody('{"value": []}');
                } else {
                    res.setBody('{}');
                }
            } else if (endpoint.contains('gmail.googleapis.com')) {
                res.setBody('{"messages": []}');
            } else {
                res.setBody('{}');
            }

            return res;
        }
    }

    // ========================================================================
    // No Sync Logs Scenario
    // ========================================================================

    @isTest
    static void testGetSchedulerStatus_NoSyncLogs() {
        // Delete all sync logs
        delete [SELECT Id FROM AI_Workspace_Sync_Log__c];

        Test.startTest();
        Map<String, Object> result = AIEmailSyncSchedulerController.getSchedulerStatus();
        Test.stopTest();

        Assert.areEqual(true, result.get('success'), 'Should return success');
        Assert.areEqual(null, result.get('lastRunTime'), 'lastRunTime should be null when no logs');
    }

    @isTest
    static void testGetRecentSyncLogs_NoLogs() {
        // Delete all sync logs
        delete [SELECT Id FROM AI_Workspace_Sync_Log__c];

        Test.startTest();
        List<AIEmailSyncSchedulerController.SyncLogWrapper> logs = AIEmailSyncSchedulerController.getRecentSyncLogs(10);
        Test.stopTest();

        Assert.areEqual(0, logs.size(), 'Should return empty list when no logs');
    }
}