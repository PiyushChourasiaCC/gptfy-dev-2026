/**
 * TaskSyncService - Service for syncing Microsoft To-Do tasks to Salesforce Tasks
 *
 * This service imports tasks from Microsoft To-Do as Salesforce Task records.
 * Uses the Shared Activities pattern when enabled for multi-contact relationships.
 *
 * Key Features:
 * - Imports tasks from all Microsoft To-Do lists
 * - Deduplicates using external task ID
 * - Maps priority and status appropriately
 * - Creates sync log records for audit trail
 * - Supports partial success on bulk operations
 */
public with sharing class AITaskSyncService {

    // Custom field for task deduplication (reuse email field since it's on Activity)
    private static final String EXTERNAL_ID_FIELD = 'Email_Provider_Message_Id__c';

    /**
     * Result wrapper for task sync operations
     */
    public class TaskSyncResult {
        @AuraEnabled public Integer tasksFetched { get; set; }
        @AuraEnabled public Integer tasksImported { get; set; }
        @AuraEnabled public Integer tasksDuplicate { get; set; }
        @AuraEnabled public Integer tasksFailed { get; set; }
        @AuraEnabled public List<String> errors { get; set; }
        @AuraEnabled public List<Id> taskIds { get; set; }

        public TaskSyncResult() {
            this.tasksFetched = 0;
            this.tasksImported = 0;
            this.tasksDuplicate = 0;
            this.tasksFailed = 0;
            this.errors = new List<String>();
            this.taskIds = new List<Id>();
        }
    }

    /**
     * NEW: Entry point for workspace-based sync (with access token).
     * Used by AIWorkspaceSyncQueueable when syncing via stored refresh tokens.
     * Supports both Outlook (Microsoft To-Do) and Gmail (Google Tasks).
     * 
     * @param userId The user whose tasks should be synced
     * @param provider 'Outlook' or 'Gmail' (from AI_Workspace_User__c.Provider__c)
     * @param accessToken Fresh access token from OAuth refresh
     * @return TaskSyncResult with statistics and created Task IDs
     */
    public static TaskSyncResult syncUserTasksWithToken(Id userId, String provider, String accessToken) {
        TaskSyncResult result = new TaskSyncResult();
        DateTime startTime = DateTime.now();
        String providerType = provider == 'Outlook' ? 'MICROSOFT_TODO' : 'GOOGLE_TASKS';
        
        // Check if task sync is enabled
        if (!AISyncSettingsService.isTaskSyncEnabled()) {
            result.errors.add('Task sync is not enabled');
            logSyncResultWithProvider(userId, 'Skipped', startTime, result, 'Task sync is not enabled', providerType);
            return result;
        }
        
        try {
            // Get settings
            Integer maxTasks = AISyncSettingsService.getMaxTasksPerUser();
            Boolean includeCompleted = AISyncSettingsService.includeCompletedTasks();
            
            // Fetch tasks using token-based fetch service
            List<Map<String, Object>> fetchedTasks;
            if (provider == 'Outlook') {
                fetchedTasks = AIOutlookFetchService.fetchTasks(accessToken, maxTasks, includeCompleted);
            } else {
                fetchedTasks = AIGmailFetchService.fetchTasks(accessToken, maxTasks, includeCompleted);
            }
            
            result.tasksFetched = fetchedTasks != null ? fetchedTasks.size() : 0;
            System.debug('Fetched ' + result.tasksFetched + ' tasks using token-based auth');
            
            if (fetchedTasks == null || fetchedTasks.isEmpty()) {
                logSyncResultWithProvider(userId, 'Success', startTime, result, null, providerType);
                return result;
            }
            
            // Convert raw task maps to ToDoTask objects
            List<AIMicrosoftTaskService.ToDoTask> toDoTasks = convertToTaskObjects(fetchedTasks, provider);
            
            // Deduplicate - check which tasks already exist
            DeduplicationResult dedupeResult = deduplicateTasks(toDoTasks);
            result.tasksDuplicate = dedupeResult.duplicateCount;
            
            if (dedupeResult.newTasks.isEmpty()) {
                logSyncResultWithProvider(userId, 'Success', startTime, result, null, providerType);
                return result;
            }
            
            // Import new tasks as Salesforce Tasks
            importTasks(dedupeResult.newTasks, userId, result);
            
            // Log result
            String status = result.tasksFailed > 0 ? 'Partial' : 'Success';
            logSyncResultWithProvider(userId, status, startTime, result, null, providerType);
            
        } catch (Exception e) {
            result.errors.add(e.getMessage());
            logSyncResultWithProvider(userId, 'Failed', startTime, result, e.getMessage(), providerType);
            System.debug(LoggingLevel.ERROR, 'Task sync error: ' + e.getMessage() + '\n' + e.getStackTraceString());
        }
        
        return result;
    }
    
    /**
     * Convert raw task maps to ToDoTask objects
     * Handles both Outlook and Google Tasks formats
     * 
     * @param rawTasks List of task data maps from fetch service
     * @param provider 'Outlook' or 'Gmail'
     * @return List of ToDoTask objects
     */
    private static List<AIMicrosoftTaskService.ToDoTask> convertToTaskObjects(
        List<Map<String, Object>> rawTasks, 
        String provider
    ) {
        List<AIMicrosoftTaskService.ToDoTask> tasks = new List<AIMicrosoftTaskService.ToDoTask>();
        
        for (Map<String, Object> taskMap : rawTasks) {
            try {
                AIMicrosoftTaskService.ToDoTask t = new AIMicrosoftTaskService.ToDoTask();
                
                if (provider == 'Outlook') {
                    // Microsoft To-Do format
                    t.taskId = (String) taskMap.get('id');
                    t.listId = (String) taskMap.get('listId');
                    t.listName = (String) taskMap.get('listName');
                    t.title = (String) taskMap.get('title');
                    t.status = (String) taskMap.get('status');
                    t.importance = (String) taskMap.get('importance');
                    t.isReminderOn = taskMap.get('isReminderOn') == true;
                    
                    // Parse body
                    Map<String, Object> bodyMap = (Map<String, Object>) taskMap.get('body');
                    if (bodyMap != null) {
                        String content = (String) bodyMap.get('content');
                        String contentType = (String) bodyMap.get('contentType');
                        if (contentType == 'html' && String.isNotBlank(content)) {
                            t.body = content.stripHtmlTags();
                        } else {
                            t.body = content;
                        }
                    }
                    
                    // Parse dates
                    Map<String, Object> dueMap = (Map<String, Object>) taskMap.get('dueDateTime');
                    if (dueMap != null) {
                        t.dueDateTime = parseGraphDateTime((String) dueMap.get('dateTime'));
                    }
                    
                    Map<String, Object> completedMap = (Map<String, Object>) taskMap.get('completedDateTime');
                    if (completedMap != null) {
                        t.completedDateTime = parseGraphDateTime((String) completedMap.get('dateTime'));
                    }
                    
                    Map<String, Object> reminderMap = (Map<String, Object>) taskMap.get('reminderDateTime');
                    if (reminderMap != null) {
                        t.reminderDateTime = parseGraphDateTime((String) reminderMap.get('dateTime'));
                    }
                    
                    t.createdDateTime = parseSimpleDateTime((String) taskMap.get('createdDateTime'));
                    t.lastModifiedDateTime = parseSimpleDateTime((String) taskMap.get('lastModifiedDateTime'));
                    
                } else {
                    // Google Tasks format
                    t.taskId = (String) taskMap.get('id');
                    t.listId = (String) taskMap.get('listId');
                    t.listName = (String) taskMap.get('listTitle');
                    t.title = (String) taskMap.get('title');
                    t.body = (String) taskMap.get('notes');
                    
                    // Map Google status to Microsoft format
                    String googleStatus = (String) taskMap.get('status');
                    if (googleStatus == 'completed') {
                        t.status = 'completed';
                    } else {
                        t.status = 'notStarted';
                    }
                    
                    // Google Tasks don't have importance, default to normal
                    t.importance = 'normal';
                    
                    // Parse due date (Google uses RFC 3339 format)
                    String dueDateStr = (String) taskMap.get('due');
                    if (String.isNotBlank(dueDateStr)) {
                        t.dueDateTime = parseRfc3339DateTime(dueDateStr);
                    }
                    
                    // Parse completed date
                    String completedStr = (String) taskMap.get('completed');
                    if (String.isNotBlank(completedStr)) {
                        t.completedDateTime = parseRfc3339DateTime(completedStr);
                    }
                    
                    // Parse updated time
                    String updatedStr = (String) taskMap.get('updated');
                    if (String.isNotBlank(updatedStr)) {
                        t.lastModifiedDateTime = parseRfc3339DateTime(updatedStr);
                    }
                }
                
                t.provider = provider == 'Outlook' ? 'MICROSOFT_TODO' : 'GOOGLE_TASKS';
                tasks.add(t);
                
            } catch (Exception e) {
                System.debug('Error converting task: ' + e.getMessage());
                // Continue with other tasks
            }
        }
        
        return tasks;
    }
    
    /**
     * Parse Microsoft Graph datetime string
     */
    private static DateTime parseGraphDateTime(String dateTimeStr) {
        if (String.isBlank(dateTimeStr)) {
            return null;
        }
        
        try {
            if (dateTimeStr.contains('.')) {
                dateTimeStr = dateTimeStr.substringBefore('.');
            }
            dateTimeStr = dateTimeStr.replace('Z', '');
            return DateTime.valueOfGmt(dateTimeStr.replace('T', ' '));
        } catch (Exception e) {
            System.debug('Error parsing datetime: ' + dateTimeStr);
            return null;
        }
    }
    
    /**
     * Parse simple ISO datetime string
     */
    private static DateTime parseSimpleDateTime(String dateTimeStr) {
        if (String.isBlank(dateTimeStr)) {
            return null;
        }
        
        try {
            if (dateTimeStr.contains('Z')) {
                dateTimeStr = dateTimeStr.replace('Z', '');
            }
            if (dateTimeStr.contains('.')) {
                dateTimeStr = dateTimeStr.substringBefore('.');
            }
            return DateTime.valueOfGmt(dateTimeStr.replace('T', ' '));
        } catch (Exception e) {
            System.debug('Error parsing datetime: ' + dateTimeStr);
            return null;
        }
    }
    
    /**
     * Parse RFC 3339 datetime string (used by Google)
     */
    private static DateTime parseRfc3339DateTime(String dateTimeStr) {
        if (String.isBlank(dateTimeStr)) {
            return null;
        }
        
        try {
            // Handle timezone offset
            if (dateTimeStr.contains('+')) {
                dateTimeStr = dateTimeStr.substringBefore('+');
            } else if (dateTimeStr.endsWith('Z')) {
                dateTimeStr = dateTimeStr.removeEnd('Z');
            }
            
            // Handle milliseconds
            if (dateTimeStr.contains('.')) {
                dateTimeStr = dateTimeStr.substringBefore('.');
            }
            
            return DateTime.valueOfGmt(dateTimeStr.replace('T', ' '));
        } catch (Exception e) {
            System.debug('Error parsing datetime: ' + dateTimeStr);
            return null;
        }
    }
    
    /**
     * Log sync result with specific provider type
     */
    private static void logSyncResultWithProvider(
        Id userId,
        String status,
        DateTime startTime,
        TaskSyncResult result,
        String errorMessage,
        String providerType
    ) {
        try {
            if (!Schema.sObjectType.AI_Workspace_Sync_Log__c.isCreateable()) {
                System.debug('Cannot create sync log: insufficient permissions');
                return;
            }

            AI_Workspace_Sync_Log__c syncLog = new AI_Workspace_Sync_Log__c();
            syncLog.User__c = userId;
            syncLog.Provider_Type__c = providerType;
            syncLog.Record_Type__c = 'Task';
            syncLog.Sync_Type__c = 'Scheduled';
            syncLog.Status__c = status;
            syncLog.Start_Time__c = startTime;
            syncLog.End_Time__c = DateTime.now();
            syncLog.Processing_Time_Seconds__c =
                (syncLog.End_Time__c.getTime() - syncLog.Start_Time__c.getTime()) / 1000.0;

            // Use email fields for task counts (repurposing fields)
            syncLog.Emails_Fetched__c = result.tasksFetched;
            syncLog.Emails_Imported__c = result.tasksImported;
            syncLog.Emails_Duplicate__c = result.tasksDuplicate;

            // Error handling
            if (String.isNotBlank(errorMessage)) {
                syncLog.Error_Message__c = AIExchangeEmailHelper.truncateField(errorMessage, 32000);
            } else if (!result.errors.isEmpty()) {
                syncLog.Error_Message__c = AIExchangeEmailHelper.truncateField(String.join(result.errors, '\n'), 32000);
            }

            insert syncLog;
            System.debug('Created task sync log: ' + status + ' for user ' + userId + ' (' + providerType + ')');
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error logging task sync result: ' + e.getMessage());
        }
    }

    /**
     * Sync tasks for a user from Microsoft To-Do
     * Main entry point for task synchronization
     *
     * @param userId The user whose tasks should be synced
     * @return TaskSyncResult with statistics and created Task IDs
     */
    public static TaskSyncResult syncUserTasks(Id userId) {
        TaskSyncResult result = new TaskSyncResult();
        DateTime startTime = DateTime.now();

        // Check if task sync is enabled
        if (!AISyncSettingsService.isTaskSyncEnabled()) {
            result.errors.add('Task sync is not enabled');
            logSyncResult(userId, 'Skipped', startTime, result, 'Task sync is not enabled');
            return result;
        }

        // Check if Microsoft To-Do is accessible
        if (!AIMicrosoftTaskService.isTaskAccessible()) {
            result.errors.add('Microsoft To-Do is not accessible - check authentication');
            logSyncResult(userId, 'Skipped', startTime, result, 'Microsoft To-Do not accessible');
            return result;
        }

        try {
            // Get settings
            Integer maxTasks = AISyncSettingsService.getMaxTasksPerUser();
            Boolean includeCompleted = AISyncSettingsService.includeCompletedTasks();

            // Fetch tasks from Microsoft To-Do
            List<AIMicrosoftTaskService.ToDoTask> fetchedTasks =
                AIMicrosoftTaskService.getAllTasks(maxTasks, includeCompleted);

            result.tasksFetched = fetchedTasks.size();

            if (fetchedTasks.isEmpty()) {
                logSyncResult(userId, 'Success', startTime, result, null);
                return result;
            }

            // Deduplicate - check which tasks already exist
            DeduplicationResult dedupeResult = deduplicateTasks(fetchedTasks);
            result.tasksDuplicate = dedupeResult.duplicateCount;

            if (dedupeResult.newTasks.isEmpty()) {
                logSyncResult(userId, 'Success', startTime, result, null);
                return result;
            }

            // Import new tasks as Salesforce Tasks
            importTasks(dedupeResult.newTasks, userId, result);

            // Log result
            String status = result.tasksFailed > 0 ? 'Partial' : 'Success';
            logSyncResult(userId, status, startTime, result, null);

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Task sync error: ' + e.getMessage() + '\n' + e.getStackTraceString());
            result.errors.add(e.getMessage());
            logSyncResult(userId, 'Failed', startTime, result, e.getMessage());
        }

        return result;
    }

    /**
     * Processes a batch of raw tasks from Microsoft Graph (Delta Sync)
     */
    public static void processDeltaTasks(List<Object> rawTasks, Id userId) {
        if (rawTasks == null || rawTasks.isEmpty()) return;

        TaskSyncResult result = new TaskSyncResult();
        DateTime startTime = DateTime.now();

        try {
            // Convert to ToDoTask objects
            List<AIMicrosoftTaskService.ToDoTask> toDoTasks = new List<AIMicrosoftTaskService.ToDoTask>();
            for (Object obj : rawTasks) {
                Map<String, Object> taskMap = (Map<String, Object>) obj;
                AIMicrosoftTaskService.ToDoTask t = new AIMicrosoftTaskService.ToDoTask();
                t.taskId = (String) taskMap.get('id');
                t.title = (String) taskMap.get('title');
                t.status = (String) taskMap.get('status');
                t.importance = (String) taskMap.get('importance');
                t.isReminderOn = (Boolean) taskMap.get('isReminderOn');
                
                // Parse dates if present (simplified)
                if (taskMap.containsKey('dueDateTime')) {
                     Map<String, Object> dueMap = (Map<String, Object>) taskMap.get('dueDateTime');
                     String dtStr = (String) dueMap.get('dateTime');
                     if (dtStr != null) t.dueDateTime = (DateTime) JSON.deserialize('"' + dtStr + '"', DateTime.class);
                }
                
                String bodyContent = '';
                if (taskMap.containsKey('body')) {
                    Map<String, Object> bodyMap = (Map<String, Object>) taskMap.get('body');
                    bodyContent = (String) bodyMap.get('content');
                }
                t.body = bodyContent;

                toDoTasks.add(t);
            }
            
            result.tasksFetched = toDoTasks.size();

            // Deduplicate
            DeduplicationResult dedupeResult = deduplicateTasks(toDoTasks);
            result.tasksDuplicate = dedupeResult.duplicateCount;

            // Import
            if (!dedupeResult.newTasks.isEmpty()) {
                importTasks(dedupeResult.newTasks, userId, result);
            }
            
            String status = result.tasksFailed > 0 ? 'Partial' : 'Success';
            logSyncResult(userId, status, startTime, result, null);

        } catch (Exception e) {
            logSyncResult(userId, 'Failed', startTime, result, e.getMessage());
        }
    }

    /**
     * Deduplication result wrapper
     */
    private class DeduplicationResult {
        public List<AIMicrosoftTaskService.ToDoTask> newTasks { get; set; }
        public Integer duplicateCount { get; set; }

        public DeduplicationResult() {
            this.newTasks = new List<AIMicrosoftTaskService.ToDoTask>();
            this.duplicateCount = 0;
        }
    }

    /**
     * Deduplicate tasks against existing Salesforce Tasks
     */
    private static DeduplicationResult deduplicateTasks(List<AIMicrosoftTaskService.ToDoTask> tasks) {
        DeduplicationResult result = new DeduplicationResult();

        // Collect external task IDs
        Set<String> externalIds = new Set<String>();
        for (AIMicrosoftTaskService.ToDoTask task : tasks) {
            if (String.isNotBlank(task.taskId)) {
                externalIds.add(task.taskId);
            }
        }

        // Query existing Tasks with these external IDs
        Set<String> existingIds = new Set<String>();
        if (!externalIds.isEmpty()) {
            // Use the Email_Provider_Message_Id__c field for deduplication
            // This field is on Activity object and works for Tasks
            String query = 'SELECT Email_Provider_Message_Id__c FROM Task WHERE Email_Provider_Message_Id__c IN :externalIds';
            for (Task t : Database.query(query)) {
                if (String.isNotBlank(t.Email_Provider_Message_Id__c)) {
                    existingIds.add(t.Email_Provider_Message_Id__c);
                }
            }
        }

        // Filter out duplicates
        for (AIMicrosoftTaskService.ToDoTask task : tasks) {
            if (String.isBlank(task.taskId) || !existingIds.contains(task.taskId)) {
                result.newTasks.add(task);
            } else {
                result.duplicateCount++;
            }
        }

        return result;
    }

    /**
     * Import tasks as Salesforce Task records
     */
    private static void importTasks(
        List<AIMicrosoftTaskService.ToDoTask> toDoTasks,
        Id userId,
        TaskSyncResult result
    ) {
        List<Task> tasksToInsert = new List<Task>();

        for (AIMicrosoftTaskService.ToDoTask toDoTask : toDoTasks) {
            try {
                Task t = mapToDoTaskToSalesforceTask(toDoTask, userId);
                tasksToInsert.add(t);
            } catch (Exception e) {
                result.errors.add('Error mapping task "' + toDoTask.title + '": ' + e.getMessage());
                result.tasksFailed++;
            }
        }

        // Bulk insert
        if (!tasksToInsert.isEmpty()) {
            Database.SaveResult[] saveResults = Database.insert(tasksToInsert, false);

            for (Integer i = 0; i < saveResults.size(); i++) {
                if (saveResults[i].isSuccess()) {
                    result.tasksImported++;
                    result.taskIds.add(saveResults[i].getId());
                } else {
                    result.tasksFailed++;
                    for (Database.Error err : saveResults[i].getErrors()) {
                        result.errors.add(tasksToInsert[i].Subject + ': ' + err.getMessage());
                    }
                }
            }
        }
    }

    /**
     * Map Microsoft To-Do task to Salesforce Task
     * Public method to allow reuse from AITaskSyncController
     */
    public static Task mapToDoTaskToSalesforceTask(AIMicrosoftTaskService.ToDoTask toDoTask, Id userId) {
        Task t = new Task();

        // Subject (required)
        t.Subject = String.isNotBlank(toDoTask.title)
            ? AIExchangeEmailHelper.truncateField(toDoTask.title, 255)
            : '(No Title)';

        // Description with list info
        String description = '';
        if (String.isNotBlank(toDoTask.listName)) {
            description += 'From List: ' + toDoTask.listName + '\n---\n';
        }
        if (String.isNotBlank(toDoTask.body)) {
            description += toDoTask.body;
        }
        t.Description = AIExchangeEmailHelper.truncateField(description, 32000);

        // External ID for deduplication
        t.Email_Provider_Message_Id__c = toDoTask.taskId;

        // Owner is the syncing user
        t.OwnerId = userId;

        // Due date
        if (toDoTask.dueDateTime != null) {
            t.ActivityDate = toDoTask.dueDateTime.date();
        }

        // Status mapping
        t.Status = mapStatus(toDoTask.status);

        // Priority mapping
        t.Priority = mapPriority(toDoTask.importance);

        // TaskSubtype = 'Task' (default, not 'Email')
        // No need to set explicitly as it defaults correctly

        // If reminder is on, set reminder
        if (toDoTask.isReminderOn && toDoTask.reminderDateTime != null) {
            t.IsReminderSet = true;
            t.ReminderDateTime = toDoTask.reminderDateTime;
        }

        return t;
    }

    /**
     * Map Microsoft To-Do status to Salesforce Task status
     */
    private static String mapStatus(String toDoStatus) {
        if (String.isBlank(toDoStatus)) {
            return 'Not Started';
        }

        switch on toDoStatus.toLowerCase() {
            when 'notstarted' {
                return 'Not Started';
            }
            when 'inprogress' {
                return 'In Progress';
            }
            when 'completed' {
                return 'Completed';
            }
            when 'waitingonothers' {
                return 'Waiting on someone else';
            }
            when 'deferred' {
                return 'Deferred';
            }
            when else {
                return 'Not Started';
            }
        }
    }

    /**
     * Map Microsoft To-Do importance to Salesforce Task priority
     */
    private static String mapPriority(String toDoImportance) {
        if (String.isBlank(toDoImportance)) {
            return 'Normal';
        }

        switch on toDoImportance.toLowerCase() {
            when 'high' {
                return 'High';
            }
            when 'low' {
                return 'Low';
            }
            when else {
                return 'Normal';
            }
        }
    }

    /**
     * Log sync result to AI_Workspace_Sync_Log__c
     * (Reusing AI_Workspace_Sync_Log__c for all sync types with different provider type)
     */
    private static void logSyncResult(
        Id userId,
        String status,
        DateTime startTime,
        TaskSyncResult result,
        String errorMessage
    ) {
        try {
            if (!Schema.sObjectType.AI_Workspace_Sync_Log__c.isCreateable()) {
                System.debug('Cannot create sync log: insufficient permissions');
                return;
            }

            AI_Workspace_Sync_Log__c syncLog = new AI_Workspace_Sync_Log__c();
            syncLog.User__c = userId;
            syncLog.Provider_Type__c = 'MICROSOFT_TODO';
            syncLog.Record_Type__c = 'Task';
            syncLog.Sync_Type__c = 'Scheduled';
            syncLog.Status__c = status;
            syncLog.Start_Time__c = startTime;
            syncLog.End_Time__c = DateTime.now();
            syncLog.Processing_Time_Seconds__c =
                (syncLog.End_Time__c.getTime() - syncLog.Start_Time__c.getTime()) / 1000.0;

            // Use email fields for task counts (repurposing fields)
            syncLog.Emails_Fetched__c = result.tasksFetched;
            syncLog.Emails_Imported__c = result.tasksImported;
            syncLog.Emails_Duplicate__c = result.tasksDuplicate;

            // Error handling
            if (String.isNotBlank(errorMessage)) {
                syncLog.Error_Message__c = AIExchangeEmailHelper.truncateField(errorMessage, 32000);
            } else if (!result.errors.isEmpty()) {
                syncLog.Error_Message__c = AIExchangeEmailHelper.truncateField(String.join(result.errors, '\n'), 32000);
            }

            insert syncLog;
            System.debug('Created task sync log: ' + status + ' for user ' + userId);
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error logging task sync result: ' + e.getMessage());
        }
    }
}