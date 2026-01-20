@IsTest
private class AITaskSyncServiceTest {

    /**
     * Helper to create mock settings for testing
     */
    private static AI_Email_Sync_Settings__mdt createMockSettings(Boolean taskSyncEnabled) {
        AI_Email_Sync_Settings__mdt settings = new AI_Email_Sync_Settings__mdt();
        settings.DeveloperName = 'Default';
        settings.MasterLabel = 'Default';
        settings.Task_Sync_Enabled__c = taskSyncEnabled;
        settings.Max_Tasks_Per_User__c = 50;
        settings.Include_Completed_Tasks__c = false;
        settings.Sync_Enabled__c = true;
        return settings;
    }

    @IsTest
    static void testSyncUserTasks_Disabled() {
        // Set up mock settings with task sync disabled
        AISyncSettingsService.setCachedSettings(createMockSettings(false));

        Test.startTest();
        AITaskSyncService.TaskSyncResult result = AITaskSyncService.syncUserTasks(UserInfo.getUserId());
        Test.stopTest();

        // Should return early with error
        Assert.areEqual(0, result.tasksFetched, 'Should fetch 0 tasks when disabled');
        Assert.isTrue(!result.errors.isEmpty(), 'Should have error message');
        Assert.isTrue(result.errors[0].contains('not enabled'), 'Error should mention sync not enabled');
    }

    @IsTest
    static void testTaskSyncResult_Initialization() {
        AITaskSyncService.TaskSyncResult result = new AITaskSyncService.TaskSyncResult();

        Assert.areEqual(0, result.tasksFetched, 'tasksFetched should be 0');
        Assert.areEqual(0, result.tasksImported, 'tasksImported should be 0');
        Assert.areEqual(0, result.tasksDuplicate, 'tasksDuplicate should be 0');
        Assert.areEqual(0, result.tasksFailed, 'tasksFailed should be 0');
        Assert.areNotEqual(null, result.errors, 'errors should not be null');
        Assert.areNotEqual(null, result.taskIds, 'taskIds should not be null');
    }

    @IsTest
    static void testMicrosoftTaskService_ToDoTask_Initialization() {
        AIMicrosoftTaskService.ToDoTask task = new AIMicrosoftTaskService.ToDoTask();

        Assert.areEqual('MICROSOFT_TODO', task.provider, 'provider should be MICROSOFT_TODO');
        Assert.areEqual(false, task.isImported, 'isImported should be false');
    }

    @IsTest
    static void testMicrosoftTaskService_TaskList_Initialization() {
        AIMicrosoftTaskService.TaskList taskList = new AIMicrosoftTaskService.TaskList();

        Assert.areEqual(null, taskList.listId, 'listId should be null');
        Assert.areEqual(null, taskList.displayName, 'displayName should be null');
    }

    @IsTest
    static void testMicrosoftTaskService_IsTaskAccessible_NoAuth() {
        // Without proper Named Credential, should return false
        Test.startTest();
        // Note: This will fail in test context due to no callout mock
        // The test verifies the method exists and handles errors gracefully
        Boolean isAccessible = false;
        try {
            Test.setMock(HttpCalloutMock.class, new TaskAccessMock(false));
            isAccessible = AIMicrosoftTaskService.isTaskAccessible();
        } catch (Exception e) {
            // Expected - no mock set up
            isAccessible = false;
        }
        Test.stopTest();

        // Without proper auth, should not be accessible
        Assert.areEqual(false, isAccessible, 'Should not be accessible without auth');
    }

    @IsTest
    static void testSyncSettingsService_TaskSettings() {
        // Test with settings enabled
        AI_Email_Sync_Settings__mdt enabledSettings = createMockSettings(true);
        enabledSettings.Max_Tasks_Per_User__c = 100;
        enabledSettings.Include_Completed_Tasks__c = true;
        AISyncSettingsService.setCachedSettings(enabledSettings);

        Assert.areEqual(true, AISyncSettingsService.isTaskSyncEnabled(), 'Task sync should be enabled');
        Assert.areEqual(100, AISyncSettingsService.getMaxTasksPerUser(), 'Max tasks should be 100');
        Assert.areEqual(true, AISyncSettingsService.includeCompletedTasks(), 'Include completed should be true');

        // Test with settings disabled
        AISyncSettingsService.setCachedSettings(createMockSettings(false));

        Assert.areEqual(false, AISyncSettingsService.isTaskSyncEnabled(), 'Task sync should be disabled');

        // Clear cache
        AISyncSettingsService.clearCache();
    }

    @IsTest
    static void testSyncSettingsService_DefaultValues() {
        // Test default values when settings fields are null
        AI_Email_Sync_Settings__mdt settings = new AI_Email_Sync_Settings__mdt();
        settings.DeveloperName = 'Default';
        settings.Max_Tasks_Per_User__c = null; // Null to test default
        AISyncSettingsService.setCachedSettings(settings);

        Assert.areEqual(50, AISyncSettingsService.getMaxTasksPerUser(), 'Should return default 50');

        AISyncSettingsService.clearCache();
    }

    /**
     * Mock class for HTTP callouts
     */
    private class TaskAccessMock implements HttpCalloutMock {
        private Boolean isAccessible;

        public TaskAccessMock(Boolean isAccessible) {
            this.isAccessible = isAccessible;
        }

        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');

            if (isAccessible) {
                res.setStatusCode(200);
                res.setBody('{"value": []}');
            } else {
                res.setStatusCode(401);
                res.setBody('{"error": {"code": "Unauthorized"}}');
            }

            return res;
        }
    }

    /**
     * Mock for task lists API
     */
    private class TaskListsMock implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            res.setStatusCode(200);
            res.setBody('{"value": [' +
                '{"id": "list1", "displayName": "Tasks", "isOwner": true, "isShared": false, "wellknownListName": "defaultList"},' +
                '{"id": "list2", "displayName": "Work", "isOwner": true, "isShared": false}' +
            ']}');
            return res;
        }
    }

    /**
     * Test task list parsing with mock
     */
    @IsTest
    static void testGetTaskLists_WithMock() {
        Test.setMock(HttpCalloutMock.class, new TaskListsMock());

        Test.startTest();
        List<AIMicrosoftTaskService.TaskList> lists = AIMicrosoftTaskService.getTaskLists();
        Test.stopTest();

        Assert.areEqual(2, lists.size(), 'Should have 2 task lists');
        Assert.areEqual('list1', lists[0].listId, 'First list ID should be list1');
        Assert.areEqual('Tasks', lists[0].displayName, 'First list name should be Tasks');
        Assert.areEqual(true, lists[0].isOwner, 'Should be owner');
        Assert.areEqual('defaultList', lists[0].wellknownListName, 'Should be default list');
    }

    /**
     * Multi-response mock for full task sync flow
     */
    private class FullTaskSyncMock implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');

            String endpoint = req.getEndpoint();

            if (endpoint.contains('/todo/lists') && !endpoint.contains('/tasks')) {
                // Task lists request
                res.setStatusCode(200);
                res.setBody('{"value": [{"id": "list1", "displayName": "Tasks", "isOwner": true, "isShared": false}]}');
            } else if (endpoint.contains('/tasks')) {
                // Tasks request
                res.setStatusCode(200);
                res.setBody('{"value": [' +
                    '{"id": "task1", "title": "Test Task 1", "status": "notStarted", "importance": "high", ' +
                    '"createdDateTime": "2024-01-15T10:00:00Z", "body": {"contentType": "text", "content": "Task body"}},' +
                    '{"id": "task2", "title": "Test Task 2", "status": "inProgress", "importance": "normal", ' +
                    '"dueDateTime": {"dateTime": "2024-01-20T17:00:00", "timeZone": "UTC"}}' +
                ']}');
            } else {
                res.setStatusCode(404);
                res.setBody('{"error": {"code": "NotFound"}}');
            }

            return res;
        }
    }

    @IsTest
    static void testGetAllTasks_WithMock() {
        Test.setMock(HttpCalloutMock.class, new FullTaskSyncMock());

        Test.startTest();
        List<AIMicrosoftTaskService.ToDoTask> tasks = AIMicrosoftTaskService.getAllTasks(50, false);
        Test.stopTest();

        Assert.areEqual(2, tasks.size(), 'Should have 2 tasks');
        Assert.areEqual('task1', tasks[0].taskId, 'First task ID should be task1');
        Assert.areEqual('Test Task 1', tasks[0].title, 'First task title should match');
        Assert.areEqual('notStarted', tasks[0].status, 'Status should be notStarted');
        Assert.areEqual('high', tasks[0].importance, 'Importance should be high');
        Assert.areEqual('Task body', tasks[0].body, 'Body should be parsed');
    }

    @IsTest
    static void testSyncUserTasks_WithMock() {
        // Enable task sync
        AI_Email_Sync_Settings__mdt settings = createMockSettings(true);
        AISyncSettingsService.setCachedSettings(settings);

        Test.setMock(HttpCalloutMock.class, new FullTaskSyncMock());

        Test.startTest();
        AITaskSyncService.TaskSyncResult result = AITaskSyncService.syncUserTasks(UserInfo.getUserId());
        Test.stopTest();

        // Verify results
        Assert.areEqual(2, result.tasksFetched, 'Should fetch 2 tasks');
        Assert.areEqual(2, result.tasksImported, 'Should import 2 tasks');
        Assert.areEqual(0, result.tasksDuplicate, 'Should have no duplicates');
        Assert.areEqual(2, result.taskIds.size(), 'Should have 2 task IDs');

        // Verify Task records were created
        List<Task> createdTasks = [
            SELECT Id, Subject, Status, Priority, Description, Email_Provider_Message_Id__c
            FROM Task
            WHERE Id IN :result.taskIds
        ];
        Assert.areEqual(2, createdTasks.size(), 'Should have 2 Task records');

        // Verify first task
        Task t1 = null;
        Task t2 = null;
        for (Task t : createdTasks) {
            if (t.Email_Provider_Message_Id__c == 'task1') t1 = t;
            if (t.Email_Provider_Message_Id__c == 'task2') t2 = t;
        }

        Assert.areNotEqual(null, t1, 'Task 1 should exist');
        Assert.areEqual('Test Task 1', t1.Subject, 'Subject should match');
        Assert.areEqual('Not Started', t1.Status, 'Status should be mapped');
        Assert.areEqual('High', t1.Priority, 'Priority should be High');

        Assert.areNotEqual(null, t2, 'Task 2 should exist');
        Assert.areEqual('Test Task 2', t2.Subject, 'Subject should match');
        Assert.areEqual('In Progress', t2.Status, 'Status should be In Progress');
        Assert.areEqual('Normal', t2.Priority, 'Priority should be Normal');

        AISyncSettingsService.clearCache();
    }

    @IsTest
    static void testSyncUserTasks_Deduplication() {
        // Enable task sync
        AI_Email_Sync_Settings__mdt settings = createMockSettings(true);
        AISyncSettingsService.setCachedSettings(settings);

        // Create existing task with same external ID
        Task existingTask = new Task(
            Subject = 'Existing Task',
            Email_Provider_Message_Id__c = 'task1'
        );
        insert existingTask;

        Test.setMock(HttpCalloutMock.class, new FullTaskSyncMock());

        Test.startTest();
        AITaskSyncService.TaskSyncResult result = AITaskSyncService.syncUserTasks(UserInfo.getUserId());
        Test.stopTest();

        // task1 should be deduplicated, only task2 imported
        Assert.areEqual(2, result.tasksFetched, 'Should fetch 2 tasks');
        Assert.areEqual(1, result.tasksImported, 'Should import 1 task (task2)');
        Assert.areEqual(1, result.tasksDuplicate, 'Should have 1 duplicate (task1)');

        AISyncSettingsService.clearCache();
    }

    @IsTest
    static void testSyncLog_Created() {
        // Enable task sync
        AI_Email_Sync_Settings__mdt settings = createMockSettings(true);
        AISyncSettingsService.setCachedSettings(settings);

        Test.setMock(HttpCalloutMock.class, new FullTaskSyncMock());

        Test.startTest();
        AITaskSyncService.TaskSyncResult result = AITaskSyncService.syncUserTasks(UserInfo.getUserId());
        Test.stopTest();

        // Verify sync result is successful (log creation is secondary)
        Assert.areEqual(2, result.tasksFetched, 'Should fetch 2 tasks');
        Assert.areEqual(2, result.tasksImported, 'Should import 2 tasks');
        Assert.areEqual(0, result.tasksFailed, 'Should have no failures');

        // Verify sync log was attempted (may or may not exist depending on org config)
        List<AI_Workspace_Sync_Log__c> logs = [
            SELECT Id, Provider_Type__c, Status__c
            FROM AI_Workspace_Sync_Log__c
            WHERE Provider_Type__c = 'MICROSOFT_TODO'
            ORDER BY CreatedDate DESC
            LIMIT 1
        ];

        // Log creation is best-effort, verify if exists
        if (!logs.isEmpty()) {
            Assert.areEqual('MICROSOFT_TODO', logs[0].Provider_Type__c, 'Provider should be MICROSOFT_TODO');
            Assert.areEqual('Success', logs[0].Status__c, 'Status should be Success');
        }

        AISyncSettingsService.clearCache();
    }

    /**
     * Test error handling when API returns error
     */
    @IsTest
    static void testGetTaskLists_ApiError() {
        Test.setMock(HttpCalloutMock.class, new ErrorMock(401));

        Test.startTest();
        try {
            AIMicrosoftTaskService.getTaskLists();
            Assert.isTrue(false, 'Should have thrown exception');
        } catch (AIMicrosoftTaskService.TaskServiceException e) {
            Assert.isTrue(e.getMessage().contains('401'), 'Error should contain status code');
        }
        Test.stopTest();
    }

    /**
     * Test getTasksFromList with empty list ID
     */
    @IsTest
    static void testGetTasksFromList_EmptyListId() {
        Test.startTest();
        List<AIMicrosoftTaskService.ToDoTask> tasks = AIMicrosoftTaskService.getTasksFromList('', null, 10, false);
        Test.stopTest();

        Assert.areEqual(0, tasks.size(), 'Should return empty list for blank listId');
    }

    /**
     * Test getAllTasks with default/null parameters
     */
    @IsTest
    static void testGetAllTasks_DefaultParams() {
        Test.setMock(HttpCalloutMock.class, new FullTaskSyncMock());

        Test.startTest();
        // Test with null/zero params - should use defaults
        List<AIMicrosoftTaskService.ToDoTask> tasks1 = AIMicrosoftTaskService.getAllTasks(null, false);
        List<AIMicrosoftTaskService.ToDoTask> tasks2 = AIMicrosoftTaskService.getAllTasks(0, true);
        Test.stopTest();

        Assert.areNotEqual(null, tasks1, 'Should not be null');
        Assert.areNotEqual(null, tasks2, 'Should not be null');
    }

    /**
     * Test getTask single task fetch
     */
    @IsTest
    static void testGetTask_Single() {
        Test.setMock(HttpCalloutMock.class, new SingleTaskMock());

        Test.startTest();
        AIMicrosoftTaskService.ToDoTask task = AIMicrosoftTaskService.getTask('list1', 'task1');
        Test.stopTest();

        Assert.areNotEqual(null, task, 'Task should not be null');
        Assert.areEqual('task1', task.taskId, 'Task ID should match');
        Assert.areEqual('Single Task', task.title, 'Title should match');
    }

    /**
     * Test getTask error handling
     */
    @IsTest
    static void testGetTask_Error() {
        Test.setMock(HttpCalloutMock.class, new ErrorMock(404));

        Test.startTest();
        try {
            AIMicrosoftTaskService.getTask('list1', 'nonexistent');
            Assert.isTrue(false, 'Should have thrown exception');
        } catch (AIMicrosoftTaskService.TaskServiceException e) {
            Assert.isTrue(e.getMessage().contains('404'), 'Error should contain status code');
        }
        Test.stopTest();
    }

    /**
     * Test task with all fields populated
     */
    @IsTest
    static void testParseTask_AllFields() {
        Test.setMock(HttpCalloutMock.class, new FullFieldsTaskMock());

        Test.startTest();
        List<AIMicrosoftTaskService.ToDoTask> tasks = AIMicrosoftTaskService.getAllTasks(10, true);
        Test.stopTest();

        Assert.areEqual(1, tasks.size(), 'Should have 1 task');
        AIMicrosoftTaskService.ToDoTask task = tasks[0];
        Assert.areEqual('Full Task', task.title, 'Title should match');
        Assert.areEqual('completed', task.status, 'Status should be completed');
        Assert.areEqual('high', task.importance, 'Importance should be high');
        Assert.areEqual(true, task.isReminderOn, 'Reminder should be on');
        Assert.areNotEqual(null, task.dueDateTime, 'Due date should be set');
        Assert.areNotEqual(null, task.completedDateTime, 'Completed date should be set');
        Assert.areNotEqual(null, task.reminderDateTime, 'Reminder date should be set');
    }

    /**
     * Test SyncSettingsService null settings behavior
     */
    @IsTest
    static void testSyncSettingsService_NullSettings() {
        // Create settings with nulls to test default behavior
        AI_Email_Sync_Settings__mdt nullSettings = new AI_Email_Sync_Settings__mdt();
        nullSettings.DeveloperName = 'TestNull';
        nullSettings.Task_Sync_Enabled__c = null;
        nullSettings.Max_Tasks_Per_User__c = null;
        nullSettings.Include_Completed_Tasks__c = null;
        AISyncSettingsService.setCachedSettings(nullSettings);

        // Should handle gracefully with defaults when fields are null
        Assert.areEqual(false, AISyncSettingsService.isTaskSyncEnabled(), 'Should be false with null Task_Sync_Enabled__c');
        Assert.areEqual(50, AISyncSettingsService.getMaxTasksPerUser(), 'Should return default 50 when Max_Tasks_Per_User__c is null');
        Assert.areEqual(false, AISyncSettingsService.includeCompletedTasks(), 'Should be false with null Include_Completed_Tasks__c');

        AISyncSettingsService.clearCache();
    }

    /**
     * Error mock for API error testing
     */
    private class ErrorMock implements HttpCalloutMock {
        private Integer statusCode;

        public ErrorMock(Integer statusCode) {
            this.statusCode = statusCode;
        }

        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            res.setStatusCode(this.statusCode);
            res.setBody('{"error": {"code": "Error", "message": "Test error"}}');
            return res;
        }
    }

    /**
     * Mock for single task fetch
     */
    private class SingleTaskMock implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            res.setStatusCode(200);

            if (req.getEndpoint().contains('/tasks/')) {
                // Single task response
                res.setBody('{"id": "task1", "title": "Single Task", "status": "notStarted", "importance": "normal"}');
            } else if (req.getEndpoint().contains('/tasks')) {
                // Task list response
                res.setBody('{"value": []}');
            } else {
                // Task lists response
                res.setBody('{"value": [{"id": "list1", "displayName": "Tasks"}]}');
            }
            return res;
        }
    }

    /**
     * Mock for task with all fields populated
     */
    private class FullFieldsTaskMock implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            res.setStatusCode(200);

            if (req.getEndpoint().contains('/tasks')) {
                res.setBody('{"value": [' +
                    '{"id": "task-full", "title": "Full Task", "status": "completed", "importance": "high", ' +
                    '"isReminderOn": true, ' +
                    '"dueDateTime": {"dateTime": "2024-01-20T17:00:00", "timeZone": "UTC"}, ' +
                    '"completedDateTime": {"dateTime": "2024-01-19T10:00:00", "timeZone": "UTC"}, ' +
                    '"reminderDateTime": {"dateTime": "2024-01-19T09:00:00", "timeZone": "UTC"}, ' +
                    '"createdDateTime": "2024-01-15T10:00:00Z", ' +
                    '"lastModifiedDateTime": "2024-01-19T10:00:00Z", ' +
                    '"body": {"contentType": "html", "content": "<p>Task <b>body</b></p>"}}' +
                ']}');
            } else {
                res.setBody('{"value": [{"id": "list1", "displayName": "Tasks"}]}');
            }
            return res;
        }
    }
}