/**
 * Test class for AITaskSyncController
 * Tests task sync functionality with Microsoft To-Do integration
 */
@isTest
public class AITaskSyncControllerTest {

    @TestSetup
    static void setupTestData() {
        // Create test Account
        Account testAccount = new Account(
            Name = 'Task Test Company',
            Website = 'www.tasktest.com'
        );
        insert testAccount;

        // Create test Contact with email for matching
        Contact testContact = new Contact(
            FirstName = 'Task',
            LastName = 'Contact',
            Email = 'task.contact@tasktest.com',
            AccountId = testAccount.Id
        );
        insert testContact;

        // Create test Lead for matching
        Lead testLead = new Lead(
            FirstName = 'Task',
            LastName = 'Lead',
            Email = 'task.lead@tasktest.com',
            Company = 'Lead Company'
        );
        insert testLead;
    }

    // ========================================================================
    // Mock Classes
    // ========================================================================

    /**
     * Mock for Microsoft Graph Task API calls - Success scenario
     */
    private class TaskApiSuccessMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setHeader('Content-Type', 'application/json');

            String endpoint = req.getEndpoint();

            // Task lists endpoint
            if (endpoint.contains('/me/todo/lists') && !endpoint.contains('/tasks')) {
                res.setBody(getTaskListsResponse());
            }
            // Tasks endpoint
            else if (endpoint.contains('/tasks')) {
                res.setBody(getTasksResponse());
            }
            // User profile endpoint
            else if (endpoint.contains('/me') && !endpoint.contains('/todo')) {
                res.setBody('{"userPrincipalName": "testuser@test.com", "mail": "testuser@test.com"}');
            }
            else {
                res.setBody('{}');
            }

            return res;
        }
    }

    /**
     * Mock for auth failure (401)
     */
    private class AuthFailureMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(401);
            res.setBody('{"error": {"code": "Unauthorized", "message": "OAuth token expired"}}');
            res.setHeader('Content-Type', 'application/json');
            return res;
        }
    }

    /**
     * Mock for API error (500)
     */
    private class ApiErrorMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(500);
            res.setBody('{"error": {"code": "InternalServerError", "message": "Server error"}}');
            res.setHeader('Content-Type', 'application/json');
            return res;
        }
    }

    /**
     * Mock for empty task lists
     */
    private class EmptyTasksMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setHeader('Content-Type', 'application/json');

            String endpoint = req.getEndpoint();

            if (endpoint.contains('/me/todo/lists') && !endpoint.contains('/tasks')) {
                res.setBody('{"value": []}');
            } else if (endpoint.contains('/tasks')) {
                res.setBody('{"value": []}');
            } else if (endpoint.contains('/me')) {
                res.setBody('{"userPrincipalName": "testuser@test.com"}');
            } else {
                res.setBody('{}');
            }

            return res;
        }
    }

    /**
     * Mock for task with email addresses in content (for matching tests)
     */
    private class TaskWithEmailMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setHeader('Content-Type', 'application/json');

            String endpoint = req.getEndpoint();

            if (endpoint.contains('/me/todo/lists') && !endpoint.contains('/tasks')) {
                res.setBody(getTaskListsResponse());
            } else if (endpoint.contains('/tasks/')) {
                // Single task fetch
                res.setBody('{' +
                    '"id": "task-with-email-1",' +
                    '"title": "Follow up with task.contact@tasktest.com",' +
                    '"body": {"content": "Discuss project details", "contentType": "text"},' +
                    '"status": "notStarted",' +
                    '"importance": "high",' +
                    '"createdDateTime": "2025-12-01T10:00:00Z",' +
                    '"lastModifiedDateTime": "2025-12-01T10:00:00Z"' +
                '}');
            } else if (endpoint.contains('/tasks')) {
                res.setBody(getTasksWithEmailResponse());
            } else if (endpoint.contains('/me')) {
                res.setBody('{"userPrincipalName": "testuser@test.com"}');
            } else {
                res.setBody('{}');
            }

            return res;
        }
    }

    // ========================================================================
    // Helper Methods
    // ========================================================================

    private static String getTaskListsResponse() {
        return '{' +
            '"value": [' +
                '{' +
                    '"id": "list-1",' +
                    '"displayName": "Tasks",' +
                    '"isOwner": true,' +
                    '"isShared": false,' +
                    '"wellknownListName": "defaultList"' +
                '},' +
                '{' +
                    '"id": "list-2",' +
                    '"displayName": "Work Tasks",' +
                    '"isOwner": true,' +
                    '"isShared": false' +
                '}' +
            ']' +
        '}';
    }

    private static String getTasksResponse() {
        return '{' +
            '"value": [' +
                '{' +
                    '"id": "task-1",' +
                    '"title": "Complete project report",' +
                    '"body": {"content": "Finish Q4 report", "contentType": "text"},' +
                    '"status": "notStarted",' +
                    '"importance": "high",' +
                    '"dueDateTime": {"dateTime": "2025-12-15T17:00:00", "timeZone": "UTC"},' +
                    '"createdDateTime": "2025-12-01T10:00:00Z",' +
                    '"lastModifiedDateTime": "2025-12-01T10:00:00Z",' +
                    '"isReminderOn": true,' +
                    '"reminderDateTime": {"dateTime": "2025-12-15T09:00:00", "timeZone": "UTC"}' +
                '},' +
                '{' +
                    '"id": "task-2",' +
                    '"title": "Schedule team meeting",' +
                    '"body": {"content": "Weekly standup", "contentType": "text"},' +
                    '"status": "inProgress",' +
                    '"importance": "normal",' +
                    '"createdDateTime": "2025-12-02T14:00:00Z",' +
                    '"lastModifiedDateTime": "2025-12-02T14:00:00Z",' +
                    '"isReminderOn": false' +
                '},' +
                '{' +
                    '"id": "task-3",' +
                    '"title": "Review documents",' +
                    '"status": "completed",' +
                    '"importance": "low",' +
                    '"completedDateTime": {"dateTime": "2025-12-05T11:00:00", "timeZone": "UTC"},' +
                    '"createdDateTime": "2025-12-03T09:00:00Z",' +
                    '"lastModifiedDateTime": "2025-12-05T11:00:00Z"' +
                '}' +
            ']' +
        '}';
    }

    private static String getTasksWithEmailResponse() {
        return '{' +
            '"value": [' +
                '{' +
                    '"id": "task-with-email-1",' +
                    '"title": "Follow up with task.contact@tasktest.com",' +
                    '"body": {"content": "Discuss project details", "contentType": "text"},' +
                    '"status": "notStarted",' +
                    '"importance": "high",' +
                    '"createdDateTime": "2025-12-01T10:00:00Z",' +
                    '"lastModifiedDateTime": "2025-12-01T10:00:00Z"' +
                '}' +
            ']' +
        '}';
    }

    // ========================================================================
    // TasksResponse Wrapper Tests
    // ========================================================================

    @isTest
    static void testTasksResponse_Constructor() {
        Test.startTest();
        AITaskSyncController.TasksResponse response = new AITaskSyncController.TasksResponse();
        Test.stopTest();

        Assert.areNotEqual(null, response.tasks, 'Tasks list should be initialized');
        Assert.areNotEqual(null, response.importedTasks, 'ImportedTasks map should be initialized');
        Assert.areEqual(false, response.isTaskAccessible, 'isTaskAccessible should default to false');
    }

    // ========================================================================
    // ImportResult Wrapper Tests
    // ========================================================================

    @isTest
    static void testImportResult_Constructor() {
        Test.startTest();
        AITaskSyncController.ImportResult result = new AITaskSyncController.ImportResult();
        Test.stopTest();

        Assert.areEqual(0, result.successCount, 'successCount should default to 0');
        Assert.areEqual(0, result.failedCount, 'failedCount should default to 0');
        Assert.areEqual(0, result.duplicateCount, 'duplicateCount should default to 0');
        Assert.areNotEqual(null, result.taskIds, 'taskIds should be initialized');
        Assert.areNotEqual(null, result.importedTasks, 'importedTasks should be initialized');
        Assert.areNotEqual(null, result.errors, 'errors should be initialized');
    }

    // ========================================================================
    // ImportedTaskInfo Wrapper Tests
    // ========================================================================

    @isTest
    static void testImportedTaskInfo_Properties() {
        Test.startTest();
        AITaskSyncController.ImportedTaskInfo info = new AITaskSyncController.ImportedTaskInfo();
        info.taskId = '00T000000000001';
        info.subject = 'Test Task';
        info.externalId = 'ext-123';
        info.whoId = '003000000000001';
        info.whoName = 'Test Contact';
        info.whoType = 'Contact';
        info.whatId = '001000000000001';
        info.whatName = 'Test Account';
        info.whatType = 'Account';
        info.confidence = 95;
        Test.stopTest();

        Assert.areEqual('Test Task', info.subject, 'Subject should be set');
        Assert.areEqual(95, info.confidence, 'Confidence should be set');
    }

    // ========================================================================
    // TaskMatchInfo Tests
    // ========================================================================

    @isTest
    static void testTaskMatchInfo_Properties() {
        Test.startTest();
        AITaskSyncController.TaskMatchInfo matchInfo = new AITaskSyncController.TaskMatchInfo();
        matchInfo.whoId = '003000000000001';
        matchInfo.whoName = 'Test Contact';
        matchInfo.whoType = 'Contact';
        matchInfo.whatId = '001000000000001';
        matchInfo.whatName = 'Test Account';
        matchInfo.whatType = 'Account';
        matchInfo.confidence = 90;
        matchInfo.allMatchedContactIds = new List<Id>();
        Test.stopTest();

        Assert.areEqual('Contact', matchInfo.whoType, 'whoType should be set');
        Assert.areNotEqual(null, matchInfo.allMatchedContactIds, 'allMatchedContactIds should be initialized');
    }

    // ========================================================================
    // ImportedTaskDetails Tests
    // ========================================================================

    @isTest
    static void testImportedTaskDetails_Properties() {
        Test.startTest();
        AITaskSyncController.ImportedTaskDetails details = new AITaskSyncController.ImportedTaskDetails();
        details.taskId = '00T000000000001';
        details.whoId = '003000000000001';
        details.whoName = 'Test Contact';
        details.whoType = 'Contact';
        details.whatId = '001000000000001';
        details.whatName = 'Test Account';
        details.whatType = 'Account';
        Test.stopTest();

        Assert.areEqual('Contact', details.whoType, 'whoType should be set');
        Assert.areEqual('Account', details.whatType, 'whatType should be set');
    }

    // ========================================================================
    // getTasks Tests
    // ========================================================================

    @isTest
    static void testGetTasks_AuthFailure() {
        Test.setMock(HttpCalloutMock.class, new AuthFailureMock());

        Test.startTest();
        AITaskSyncController.TasksResponse response = AITaskSyncController.getTasks(null, false, 50);
        Test.stopTest();

        Assert.areEqual(false, response.isTaskAccessible, 'Task should not be accessible with auth failure');
        Assert.areNotEqual(null, response.error, 'Error message should be set');
    }

    @isTest
    static void testGetTasks_Success() {
        Test.setMock(HttpCalloutMock.class, new TaskApiSuccessMock());

        Test.startTest();
        AITaskSyncController.TasksResponse response = AITaskSyncController.getTasks(null, true, 50);
        Test.stopTest();

        // Response depends on Named Credential configuration
        Assert.areNotEqual(null, response, 'Response should not be null');
    }

    @isTest
    static void testGetTasks_WithListFilter() {
        Test.setMock(HttpCalloutMock.class, new TaskApiSuccessMock());

        Test.startTest();
        AITaskSyncController.TasksResponse response = AITaskSyncController.getTasks('list-1', false, 25);
        Test.stopTest();

        Assert.areNotEqual(null, response, 'Response should not be null');
    }

    @isTest
    static void testGetTasks_AllFilter() {
        Test.setMock(HttpCalloutMock.class, new TaskApiSuccessMock());

        Test.startTest();
        AITaskSyncController.TasksResponse response = AITaskSyncController.getTasks('all', true, 100);
        Test.stopTest();

        Assert.areNotEqual(null, response, 'Response should not be null');
    }

    @isTest
    static void testGetTasks_EmptyResults() {
        Test.setMock(HttpCalloutMock.class, new EmptyTasksMock());

        Test.startTest();
        AITaskSyncController.TasksResponse response = AITaskSyncController.getTasks(null, false, 50);
        Test.stopTest();

        Assert.areNotEqual(null, response, 'Response should not be null');
    }

    @isTest
    static void testGetTasks_DefaultParameters() {
        Test.setMock(HttpCalloutMock.class, new TaskApiSuccessMock());

        Test.startTest();
        // Test with null/default parameters
        AITaskSyncController.TasksResponse response = AITaskSyncController.getTasks(null, null, null);
        Test.stopTest();

        Assert.areNotEqual(null, response, 'Response should not be null');
    }

    // ========================================================================
    // getTaskLists Tests
    // ========================================================================

    @isTest
    static void testGetTaskLists_Success() {
        Test.setMock(HttpCalloutMock.class, new TaskApiSuccessMock());

        Test.startTest();
        try {
            List<AIMicrosoftTaskService.TaskList> lists = AITaskSyncController.getTaskLists();
            // May return lists if API accessible
        } catch (AuraHandledException e) {
            // Expected if Named Credential not configured
            Assert.isTrue(e.getMessage().contains('Failed to get task lists'), 'Should have error message');
        }
        Test.stopTest();
    }

    @isTest
    static void testGetTaskLists_AuthFailure() {
        Test.setMock(HttpCalloutMock.class, new AuthFailureMock());

        Test.startTest();
        try {
            List<AIMicrosoftTaskService.TaskList> lists = AITaskSyncController.getTaskLists();
            Assert.isTrue(false, 'Should have thrown exception');
        } catch (AuraHandledException e) {
            Assert.areNotEqual(null, e.getMessage(), 'Should have error message');
        }
        Test.stopTest();
    }

    // ========================================================================
    // importTasks Tests
    // ========================================================================

    @isTest
    static void testImportTasks_EmptyList() {
        Test.startTest();
        AITaskSyncController.ImportResult result = AITaskSyncController.importTasks(new List<String>());
        Test.stopTest();

        Assert.areEqual(0, result.successCount, 'Should have 0 success');
        Assert.areEqual(1, result.errors.size(), 'Should have 1 error');
        Assert.isTrue(result.errors[0].contains('No tasks selected'), 'Error should mention no tasks selected');
    }

    @isTest
    static void testImportTasks_NullList() {
        Test.startTest();
        AITaskSyncController.ImportResult result = AITaskSyncController.importTasks(null);
        Test.stopTest();

        Assert.areEqual(0, result.successCount, 'Should have 0 success');
        Assert.areEqual(1, result.errors.size(), 'Should have 1 error');
    }

    @isTest
    static void testImportTasks_MissingListId() {
        Test.setMock(HttpCalloutMock.class, new TaskApiSuccessMock());

        List<String> taskIds = new List<String>{ 'task-1' }; // Missing listId::

        Test.startTest();
        AITaskSyncController.ImportResult result = AITaskSyncController.importTasks(taskIds);
        Test.stopTest();

        Assert.areEqual(1, result.failedCount, 'Should have 1 failed');
        Assert.isTrue(result.errors[0].contains('missing list ID'), 'Error should mention missing list ID');
    }

    @isTest
    static void testImportTasks_WithListId() {
        Test.setMock(HttpCalloutMock.class, new TaskApiSuccessMock());

        List<String> taskIds = new List<String>{ 'list-1::task-1' };

        Test.startTest();
        AITaskSyncController.ImportResult result = AITaskSyncController.importTasks(taskIds);
        Test.stopTest();

        // Result depends on API response
        Assert.areNotEqual(null, result, 'Result should not be null');
    }

    @isTest
    static void testImportTasks_WithEmailMatching() {
        Test.setMock(HttpCalloutMock.class, new TaskWithEmailMock());

        List<String> taskIds = new List<String>{ 'list-1::task-with-email-1' };

        Test.startTest();
        AITaskSyncController.ImportResult result = AITaskSyncController.importTasks(taskIds);
        Test.stopTest();

        // Should attempt to match Contact by email
        Assert.areNotEqual(null, result, 'Result should not be null');
    }

    @isTest
    static void testImportTasks_DuplicateDetection() {
        Test.setMock(HttpCalloutMock.class, new TaskApiSuccessMock());

        // Create an existing task with external ID
        Task existingTask = new Task(
            Subject = 'Existing Task',
            Email_Provider_Message_Id__c = 'task-1',
            OwnerId = UserInfo.getUserId(),
            Status = 'Not Started',
            Priority = 'Normal'
        );
        insert existingTask;

        List<String> taskIds = new List<String>{ 'list-1::task-1' };

        Test.startTest();
        AITaskSyncController.ImportResult result = AITaskSyncController.importTasks(taskIds);
        Test.stopTest();

        Assert.areEqual(1, result.duplicateCount, 'Should detect 1 duplicate');
    }

    @isTest
    static void testImportTasks_MultipleTaskIds() {
        Test.setMock(HttpCalloutMock.class, new TaskApiSuccessMock());

        List<String> taskIds = new List<String>{
            'list-1::task-1',
            'list-1::task-2',
            'list-2::task-3'
        };

        Test.startTest();
        AITaskSyncController.ImportResult result = AITaskSyncController.importTasks(taskIds);
        Test.stopTest();

        Assert.areNotEqual(null, result, 'Result should not be null');
    }

    // ========================================================================
    // checkTaskAccess Tests
    // ========================================================================

    @isTest
    static void testCheckTaskAccess_Microsoft() {
        Test.setMock(HttpCalloutMock.class, new TaskApiSuccessMock());

        Test.startTest();
        Map<String, Object> result = AITaskSyncController.checkTaskAccess('MICROSOFT_GRAPH');
        Test.stopTest();

        Assert.areNotEqual(null, result, 'Result should not be null');
        Assert.areEqual('MICROSOFT_GRAPH', result.get('providerType'), 'Provider type should be set');
    }

    @isTest
    static void testCheckTaskAccess_Google() {
        Test.startTest();
        Map<String, Object> result = AITaskSyncController.checkTaskAccess('GOOGLE_TASKS');
        Test.stopTest();

        Assert.areEqual(false, result.get('isAccessible'), 'Google Tasks should not be accessible');
        Assert.isTrue(((String) result.get('error')).contains('not yet available'), 'Error should mention not available');
    }

    @isTest
    static void testCheckTaskAccess_DefaultProvider() {
        Test.setMock(HttpCalloutMock.class, new AuthFailureMock());

        Test.startTest();
        Map<String, Object> result = AITaskSyncController.checkTaskAccess(null);
        Test.stopTest();

        Assert.areNotEqual(null, result, 'Result should not be null');
        Assert.areEqual('MICROSOFT_GRAPH', result.get('providerType'), 'Should default to Microsoft');
    }

    @isTest
    static void testCheckTaskAccess_AuthFailure() {
        Test.setMock(HttpCalloutMock.class, new AuthFailureMock());

        Test.startTest();
        Map<String, Object> result = AITaskSyncController.checkTaskAccess('MICROSOFT_GRAPH');
        Test.stopTest();

        Assert.areEqual(false, result.get('isAccessible'), 'Should not be accessible with auth failure');
        Assert.areNotEqual(null, result.get('error'), 'Error should be set');
    }

    // ========================================================================
    // Integration Tests
    // ========================================================================

    @isTest
    static void testFullImportFlow_WithContactMatch() {
        Test.setMock(HttpCalloutMock.class, new TaskWithEmailMock());

        // First get tasks
        Test.startTest();
        AITaskSyncController.TasksResponse tasksResponse = AITaskSyncController.getTasks(null, false, 50);

        // Then import if tasks found
        if (tasksResponse.tasks != null && !tasksResponse.tasks.isEmpty()) {
            List<String> taskIdsToImport = new List<String>();
            for (AIMicrosoftTaskService.ToDoTask task : tasksResponse.tasks) {
                if (String.isNotBlank(task.listId) && String.isNotBlank(task.taskId)) {
                    taskIdsToImport.add(task.listId + '::' + task.taskId);
                }
            }

            if (!taskIdsToImport.isEmpty()) {
                AITaskSyncController.ImportResult importResult = AITaskSyncController.importTasks(taskIdsToImport);
                Assert.areNotEqual(null, importResult, 'Import result should not be null');
            }
        }
        Test.stopTest();
    }

    @isTest
    static void testGetTasks_WithExistingImportedTasks() {
        Test.setMock(HttpCalloutMock.class, new TaskApiSuccessMock());

        // Create an existing imported task
        Contact testContact = [SELECT Id FROM Contact WHERE Email = 'task.contact@tasktest.com' LIMIT 1];
        Account testAccount = [SELECT Id FROM Account WHERE Name = 'Task Test Company' LIMIT 1];

        Task existingTask = new Task(
            Subject = 'Already Imported Task',
            Email_Provider_Message_Id__c = 'task-1',
            OwnerId = UserInfo.getUserId(),
            WhoId = testContact.Id,
            WhatId = testAccount.Id,
            Status = 'Not Started',
            Priority = 'Normal'
        );
        insert existingTask;

        Test.startTest();
        AITaskSyncController.TasksResponse response = AITaskSyncController.getTasks(null, false, 50);
        Test.stopTest();

        // Should detect existing imported tasks
        Assert.areNotEqual(null, response, 'Response should not be null');
    }

    @isTest
    static void testGetTasks_ApiError() {
        Test.setMock(HttpCalloutMock.class, new ApiErrorMock());

        Test.startTest();
        AITaskSyncController.TasksResponse response = AITaskSyncController.getTasks(null, false, 50);
        Test.stopTest();

        // Should handle error gracefully
        Assert.areNotEqual(null, response, 'Response should not be null');
    }

    // ========================================================================
    // Edge Case Tests
    // ========================================================================

    @isTest
    static void testImportTasks_WithLeadMatch() {
        // Mock that returns task with lead email
        Test.setMock(HttpCalloutMock.class, new TaskWithLeadEmailMock());

        List<String> taskIds = new List<String>{ 'list-1::task-lead-1' };

        Test.startTest();
        AITaskSyncController.ImportResult result = AITaskSyncController.importTasks(taskIds);
        Test.stopTest();

        Assert.areNotEqual(null, result, 'Result should not be null');
    }

    /**
     * Mock for task with Lead email
     */
    private class TaskWithLeadEmailMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setHeader('Content-Type', 'application/json');

            String endpoint = req.getEndpoint();

            if (endpoint.contains('/me/todo/lists') && !endpoint.contains('/tasks')) {
                res.setBody(getTaskListsResponse());
            } else if (endpoint.contains('/tasks/')) {
                res.setBody('{' +
                    '"id": "task-lead-1",' +
                    '"title": "Follow up with task.lead@tasktest.com",' +
                    '"body": {"content": "Lead follow-up", "contentType": "text"},' +
                    '"status": "notStarted",' +
                    '"importance": "normal",' +
                    '"createdDateTime": "2025-12-01T10:00:00Z",' +
                    '"lastModifiedDateTime": "2025-12-01T10:00:00Z"' +
                '}');
            } else if (endpoint.contains('/tasks')) {
                res.setBody('{' +
                    '"value": [' +
                        '{' +
                            '"id": "task-lead-1",' +
                            '"title": "Follow up with task.lead@tasktest.com",' +
                            '"status": "notStarted",' +
                            '"importance": "normal",' +
                            '"createdDateTime": "2025-12-01T10:00:00Z"' +
                        '}' +
                    ']' +
                '}');
            } else if (endpoint.contains('/me')) {
                res.setBody('{"userPrincipalName": "testuser@test.com"}');
            } else {
                res.setBody('{}');
            }

            return res;
        }
    }

    @isTest
    static void testImportTasks_NoEmailInTask() {
        // Mock that returns task without email addresses
        Test.setMock(HttpCalloutMock.class, new TaskApiSuccessMock());

        List<String> taskIds = new List<String>{ 'list-1::task-2' };

        Test.startTest();
        AITaskSyncController.ImportResult result = AITaskSyncController.importTasks(taskIds);
        Test.stopTest();

        // Should still import but may not have match
        Assert.areNotEqual(null, result, 'Result should not be null');
    }

    @isTest
    static void testImportTasks_MultipleEmails() {
        // Mock that returns task with multiple email addresses
        Test.setMock(HttpCalloutMock.class, new TaskWithMultipleEmailsMock());

        List<String> taskIds = new List<String>{ 'list-1::task-multi-email' };

        Test.startTest();
        AITaskSyncController.ImportResult result = AITaskSyncController.importTasks(taskIds);
        Test.stopTest();

        Assert.areNotEqual(null, result, 'Result should not be null');
    }

    /**
     * Mock for task with multiple email addresses
     */
    private class TaskWithMultipleEmailsMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setHeader('Content-Type', 'application/json');

            String endpoint = req.getEndpoint();

            if (endpoint.contains('/me/todo/lists') && !endpoint.contains('/tasks')) {
                res.setBody(getTaskListsResponse());
            } else if (endpoint.contains('/tasks/')) {
                res.setBody('{' +
                    '"id": "task-multi-email",' +
                    '"title": "Meeting with task.contact@tasktest.com and task.lead@tasktest.com",' +
                    '"body": {"content": "Discuss project with both contacts", "contentType": "text"},' +
                    '"status": "notStarted",' +
                    '"importance": "high",' +
                    '"createdDateTime": "2025-12-01T10:00:00Z",' +
                    '"lastModifiedDateTime": "2025-12-01T10:00:00Z"' +
                '}');
            } else if (endpoint.contains('/tasks')) {
                res.setBody('{' +
                    '"value": [' +
                        '{' +
                            '"id": "task-multi-email",' +
                            '"title": "Meeting with task.contact@tasktest.com and task.lead@tasktest.com",' +
                            '"status": "notStarted",' +
                            '"createdDateTime": "2025-12-01T10:00:00Z"' +
                        '}' +
                    ']' +
                '}');
            } else if (endpoint.contains('/me')) {
                res.setBody('{"userPrincipalName": "testuser@test.com"}');
            } else {
                res.setBody('{}');
            }

            return res;
        }
    }
}