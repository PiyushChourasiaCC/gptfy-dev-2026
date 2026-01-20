/**
 * TaskSyncController
 * Apex controller for task sync LWC functionality
 *
 * Provides methods for:
 * - Fetching tasks from Microsoft To-Do
 * - Importing tasks into Salesforce
 * - Checking which tasks are already imported
 */
public with sharing class AITaskSyncController {

    /**
     * Response wrapper for tasks
     */
    public class TasksResponse {
        @AuraEnabled public List<AIMicrosoftTaskService.ToDoTask> tasks;
        @AuraEnabled public Map<String, Id> importedTasks;
        @AuraEnabled public String error;
        @AuraEnabled public Boolean isTaskAccessible;
        @AuraEnabled public String userEmail;

        public TasksResponse() {
            this.tasks = new List<AIMicrosoftTaskService.ToDoTask>();
            this.importedTasks = new Map<String, Id>();
            this.isTaskAccessible = false;
        }
    }

    /**
     * Import result wrapper
     */
    public class ImportResult {
        @AuraEnabled public Integer successCount { get; set; }
        @AuraEnabled public Integer failedCount { get; set; }
        @AuraEnabled public Integer duplicateCount { get; set; }
        @AuraEnabled public List<Id> taskIds { get; set; }
        @AuraEnabled public List<ImportedTaskInfo> importedTasks { get; set; }
        @AuraEnabled public List<String> errors { get; set; }

        public ImportResult() {
            this.successCount = 0;
            this.failedCount = 0;
            this.duplicateCount = 0;
            this.taskIds = new List<Id>();
            this.importedTasks = new List<ImportedTaskInfo>();
            this.errors = new List<String>();
        }
    }

    /**
     * Info about an imported task for UI display
     */
    public class ImportedTaskInfo {
        @AuraEnabled public Id taskId { get; set; }
        @AuraEnabled public String subject { get; set; }
        @AuraEnabled public String externalId { get; set; }
        @AuraEnabled public Id whoId { get; set; }
        @AuraEnabled public String whoName { get; set; }
        @AuraEnabled public String whoType { get; set; }
        @AuraEnabled public Id whatId { get; set; }
        @AuraEnabled public String whatName { get; set; }
        @AuraEnabled public String whatType { get; set; }
        @AuraEnabled public Integer confidence { get; set; }
    }

    /**
     * Match info for a task (similar to AICalendarEventCreator.EventMatchInfo)
     */
    public class TaskMatchInfo {
        public Id whoId;
        public String whoName;
        public String whoType;
        public Id whatId;
        public String whatName;
        public String whatType;
        public Integer confidence;
        public List<Id> allMatchedContactIds; // All matched contacts for Shared Activities
    }

    /**
     * Cache for bulkified Contact/Lead lookup
     */
    private class MatchCache {
        public Map<String, Contact> emailToContact = new Map<String, Contact>();
        public Map<String, Lead> emailToLead = new Map<String, Lead>();
    }

    /**
     * Get tasks from Microsoft To-Do
     * @param listFilter Optional filter for task list ('all', specific list ID, or null for all)
     * @param includeCompleted Whether to include completed tasks
     * @param maxResults Maximum tasks to return
     * @return TasksResponse with tasks and import status
     */
    @AuraEnabled(cacheable=false)
    public static TasksResponse getTasks(String listFilter, Boolean includeCompleted, Integer maxResults) {
        TasksResponse response = new TasksResponse();

        try {
            // Check task access
            response.isTaskAccessible = AIMicrosoftTaskService.isTaskAccessible();

            if (!response.isTaskAccessible) {
                response.error = 'Microsoft To-Do access not available. Please ensure Tasks.Read permission is granted in your Microsoft 365 configuration.';
                return response;
            }

            // Get user email for display
            response.userEmail = getUserEmail();

            // Default values
            if (maxResults == null || maxResults <= 0) {
                maxResults = AISyncSettingsService.getMaxTasksPerUser();
            }
            if (includeCompleted == null) {
                includeCompleted = AISyncSettingsService.includeCompletedTasks();
            }

            // Fetch tasks
            List<AIMicrosoftTaskService.ToDoTask> tasks;
            if (String.isNotBlank(listFilter) && listFilter != 'all') {
                // Fetch from specific list
                tasks = AIMicrosoftTaskService.getTasksFromList(listFilter, null, maxResults, includeCompleted);
            } else {
                // Fetch from all lists
                tasks = AIMicrosoftTaskService.getAllTasks(maxResults, includeCompleted);
            }

            response.tasks = tasks;

            // Check which tasks are already imported
            Set<String> taskIds = new Set<String>();
            for (AIMicrosoftTaskService.ToDoTask task : tasks) {
                if (String.isNotBlank(task.taskId)) {
                    taskIds.add(task.taskId);
                }
            }

            if (!taskIds.isEmpty()) {
                response.importedTasks = getImportedTasksMap(taskIds);

                // Get detailed info including linked records
                Map<String, ImportedTaskDetails> taskDetails = getImportedTaskDetails(taskIds);

                // Mark tasks as imported and populate linked record info
                for (AIMicrosoftTaskService.ToDoTask task : response.tasks) {
                    task.isImported = response.importedTasks.containsKey(task.taskId);
                    if (task.isImported) {
                        task.linkedRecordId = response.importedTasks.get(task.taskId);

                        // Populate linked record name and type for display
                        ImportedTaskDetails details = taskDetails.get(task.taskId);
                        if (details != null) {
                            // Prefer WhoId (Contact/Lead) over WhatId (Account/Opportunity)
                            if (details.whoId != null) {
                                task.linkedRecordId = details.whoId;
                                task.linkedRecordName = details.whoName;
                                task.linkedRecordType = details.whoType;
                            } else if (details.whatId != null) {
                                task.linkedRecordId = details.whatId;
                                task.linkedRecordName = details.whatName;
                                task.linkedRecordType = details.whatType;
                            } else {
                                // Task exists but not linked to any record - show the task itself
                                task.linkedRecordId = details.taskId;
                                task.linkedRecordName = 'View Task';
                                task.linkedRecordType = 'Task';
                            }
                        }
                    }
                }
            }

        } catch (Exception e) {
            response.error = 'Error fetching tasks: ' + e.getMessage();
            System.debug('AITaskSyncController.getTasks error: ' + e.getMessage() + '\n' + e.getStackTraceString());
        }

        return response;
    }

    /**
     * Get task lists from Microsoft To-Do
     * @return List of task lists
     */
    @AuraEnabled(cacheable=false)
    public static List<AIMicrosoftTaskService.TaskList> getTaskLists() {
        try {
            return AIMicrosoftTaskService.getTaskLists();
        } catch (Exception e) {
            throw new AuraHandledException('Failed to get task lists: ' + e.getMessage());
        }
    }

    /**
     * Import selected tasks into Salesforce
     * @param taskIds List of task IDs to import (in format "listId::taskId")
     * @return ImportResult with success/failure details
     */
    @AuraEnabled
    public static ImportResult importTasks(List<String> taskIds) {
        ImportResult result = new ImportResult();

        if (taskIds == null || taskIds.isEmpty()) {
            result.errors.add('No tasks selected for import');
            return result;
        }

        try {
            // Fetch full task details and deduplicate
            List<AIMicrosoftTaskService.ToDoTask> tasksToImport = new List<AIMicrosoftTaskService.ToDoTask>();
            Set<String> existingIds = new Set<String>();

            // Check existing tasks first
            Set<String> allTaskIds = new Set<String>();
            for (String taskIdPair : taskIds) {
                // Format: "listId::taskId" or just "taskId"
                String taskId = taskIdPair.contains('::') ? taskIdPair.substringAfter('::') : taskIdPair;
                allTaskIds.add(taskId);
            }

            Map<String, Id> alreadyImported = getImportedTasksMap(allTaskIds);
            result.duplicateCount = 0;

            for (String taskIdPair : taskIds) {
                try {
                    String listId;
                    String taskId;

                    if (taskIdPair.contains('::')) {
                        listId = taskIdPair.substringBefore('::');
                        taskId = taskIdPair.substringAfter('::');
                    } else {
                        taskId = taskIdPair;
                        // Need to find the list ID - for now skip these
                        result.errors.add('Task ' + taskId + ' is missing list ID');
                        result.failedCount++;
                        continue;
                    }

                    // Check if already imported
                    if (alreadyImported.containsKey(taskId)) {
                        result.duplicateCount++;
                        continue;
                    }

                    // Fetch full task details
                    AIMicrosoftTaskService.ToDoTask task = AIMicrosoftTaskService.getTask(listId, taskId);
                    if (task != null) {
                        task.listId = listId;
                        tasksToImport.add(task);
                    }
                } catch (Exception e) {
                    result.errors.add('Failed to fetch task: ' + e.getMessage());
                    result.failedCount++;
                }
            }

            // Import the tasks
            if (!tasksToImport.isEmpty()) {
                // BULKIFIED: Build cache of Contacts/Leads from all tasks
                MatchCache cache = buildMatchCache(tasksToImport);

                // Get authenticated user's Contact/Lead match as fallback (single API call)
                AIQuickMatchService.MatchResult userMatch = AIQuickMatchService.getAuthenticatedUserMatch();

                List<Task> sfTasks = new List<Task>();
                List<String> taskSubjects = new List<String>();
                List<TaskMatchInfo> matchInfoList = new List<TaskMatchInfo>();
                // Track all matched contacts per task for TaskRelation creation
                List<List<Id>> taskToAllMatchedIds = new List<List<Id>>();

                for (AIMicrosoftTaskService.ToDoTask toDoTask : tasksToImport) {
                    try {
                        Task t = AITaskSyncService.mapToDoTaskToSalesforceTask(toDoTask, UserInfo.getUserId());

                        // BULKIFIED: Match task using cached data (no SOQL in loop)
                        TaskMatchInfo matchInfo = matchTaskWithCache(toDoTask, t, cache);

                        // FALLBACK: If no match from task content, use authenticated user's Contact/Lead
                        if (matchInfo == null && userMatch != null && userMatch.confidence > 0) {
                            matchInfo = new TaskMatchInfo();
                            if (userMatch.contactId != null) {
                                t.WhoId = userMatch.contactId;
                                matchInfo.whoId = userMatch.contactId;
                                matchInfo.whoName = userMatch.matchDetails.isEmpty() ? 'User Contact' : userMatch.matchDetails[0];
                                matchInfo.whoType = 'Contact';
                                matchInfo.confidence = 100;
                                matchInfo.allMatchedContactIds = userMatch.contactIds;
                            } else if (userMatch.leadId != null) {
                                t.WhoId = userMatch.leadId;
                                matchInfo.whoId = userMatch.leadId;
                                matchInfo.whoName = userMatch.matchDetails.isEmpty() ? 'User Lead' : userMatch.matchDetails[0];
                                matchInfo.whoType = 'Lead';
                                matchInfo.confidence = 100;
                                matchInfo.allMatchedContactIds = new List<Id>{ userMatch.leadId };
                            }
                            // Also set WhatId if Account found
                            if (userMatch.accountId != null) {
                                t.WhatId = userMatch.accountId;
                                matchInfo.whatId = userMatch.accountId;
                                matchInfo.whatType = 'Account';
                            }
                        }

                        sfTasks.add(t);
                        taskSubjects.add(toDoTask.title);
                        matchInfoList.add(matchInfo);
                        // Store all matched IDs for TaskRelation creation
                        taskToAllMatchedIds.add(matchInfo != null && matchInfo.allMatchedContactIds != null
                            ? matchInfo.allMatchedContactIds
                            : new List<Id>());
                    } catch (Exception e) {
                        result.errors.add('Error mapping task "' + toDoTask.title + '": ' + e.getMessage());
                        result.failedCount++;
                    }
                }

                // Bulk insert
                if (!sfTasks.isEmpty()) {
                    Database.SaveResult[] saveResults = Database.insert(sfTasks, false);

                    // Collect Task IDs for TaskRelation creation
                    Map<Id, List<Id>> taskIdToRelationIds = new Map<Id, List<Id>>();

                    for (Integer i = 0; i < saveResults.size(); i++) {
                        if (saveResults[i].isSuccess()) {
                            result.successCount++;
                            Id taskId = saveResults[i].getId();
                            result.taskIds.add(taskId);

                            // Track imported task info
                            ImportedTaskInfo info = new ImportedTaskInfo();
                            info.taskId = taskId;
                            info.subject = sfTasks[i].Subject;
                            info.externalId = sfTasks[i].Email_Provider_Message_Id__c;

                            // Add match info
                            TaskMatchInfo matchInfo = matchInfoList[i];
                            if (matchInfo != null) {
                                info.whoId = matchInfo.whoId;
                                info.whoName = matchInfo.whoName;
                                info.whoType = matchInfo.whoType;
                                info.whatId = matchInfo.whatId;
                                info.whatName = matchInfo.whatName;
                                info.whatType = matchInfo.whatType;
                                info.confidence = matchInfo.confidence;
                            }

                            result.importedTasks.add(info);

                            // Collect additional contacts for TaskRelation (beyond WhoId)
                            List<Id> allMatchedIds = taskToAllMatchedIds[i];
                            if (allMatchedIds != null && allMatchedIds.size() > 1) {
                                // First ID is already set as WhoId, create TaskRelation for the rest
                                List<Id> additionalIds = new List<Id>();
                                Task insertedTask = sfTasks[i];
                                for (Id matchedId : allMatchedIds) {
                                    // Skip the one already set as WhoId
                                    if (matchedId != insertedTask.WhoId) {
                                        additionalIds.add(matchedId);
                                    }
                                }
                                if (!additionalIds.isEmpty()) {
                                    taskIdToRelationIds.put(taskId, additionalIds);
                                }
                            }
                        } else {
                            result.failedCount++;
                            for (Database.Error err : saveResults[i].getErrors()) {
                                result.errors.add(sfTasks[i].Subject + ': ' + err.getMessage());
                            }
                        }
                    }

                    // Create TaskRelation records for Shared Activities
                    if (!taskIdToRelationIds.isEmpty()) {
                        createTaskRelations(taskIdToRelationIds);
                    }

                    // Send notifications for successfully imported tasks
                    if (result.successCount > 0) {
                        sendTaskImportNotifications(result.importedTasks);
                    }
                }
            }

        } catch (Exception e) {
            result.errors.add('Error importing tasks: ' + e.getMessage());
            System.debug('AITaskSyncController.importTasks error: ' + e.getMessage());
        }

        // Create sync log for the import
        createTaskSyncLog(result, taskIds != null ? taskIds.size() : 0);

        return result;
    }

    /**
     * Create a sync log record for task import
     */
    private static void createTaskSyncLog(ImportResult result, Integer totalRequested) {
        try {
            if (!Schema.sObjectType.AI_Workspace_Sync_Log__c.isCreateable()) {
                return;
            }

            String status = 'Success';
            if (result.failedCount > 0 && result.successCount == 0) {
                status = 'Failed';
            } else if (result.failedCount > 0) {
                status = 'Partial';
            }

            AI_Workspace_Sync_Log__c syncLog = new AI_Workspace_Sync_Log__c();
            syncLog.User__c = UserInfo.getUserId();
            syncLog.Provider_Type__c = 'MICROSOFT_TODO';
            syncLog.Record_Type__c = 'Task';
            syncLog.Sync_Type__c = 'Manual';
            syncLog.Status__c = status;
            syncLog.Start_Time__c = DateTime.now();
            syncLog.End_Time__c = DateTime.now();

            // Use email fields for task counts (repurposing fields)
            syncLog.Emails_Fetched__c = totalRequested;
            syncLog.Emails_Imported__c = result.successCount;
            syncLog.Emails_Duplicate__c = result.duplicateCount;

            // Error handling
            if (!result.errors.isEmpty()) {
                syncLog.Error_Message__c = AIExchangeEmailHelper.truncateField(String.join(result.errors, '\n'), 32000);
            }

            insert syncLog;
            System.debug('Created task sync log: ' + status + ' for user ' + UserInfo.getUserId());
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error creating task sync log: ' + e.getMessage());
        }
    }

    /**
     * Build cache of Contacts/Leads from all email addresses in tasks
     * BULKIFIED: Single SOQL query for Contacts, single for Leads
     * NO REGEX - uses simple string parsing
     */
    private static MatchCache buildMatchCache(List<AIMicrosoftTaskService.ToDoTask> tasks) {
        MatchCache cache = new MatchCache();

        // Collect all email addresses from task titles and bodies
        Set<String> allEmails = new Set<String>();

        for (AIMicrosoftTaskService.ToDoTask task : tasks) {
            String searchText = (task.title != null ? task.title : '') + ' ' +
                               (task.body != null ? task.body : '');
            // Use simple email extraction - no regex
            Set<String> extractedEmails = extractEmailsSimple(searchText);
            allEmails.addAll(extractedEmails);
        }

        if (allEmails.isEmpty()) {
            return cache;
        }

        // Query 1: Bulk fetch Contacts by email
        for (Contact c : [
            SELECT Id, Name, Email, AccountId
            FROM Contact
            WHERE Email IN :allEmails
        ]) {
            if (String.isNotBlank(c.Email)) {
                cache.emailToContact.put(c.Email.toLowerCase(), c);
            }
        }

        // Query 2: Bulk fetch Leads by email (only non-converted)
        for (Lead l : [
            SELECT Id, Name, Email, Company
            FROM Lead
            WHERE Email IN :allEmails
            AND IsConverted = false
        ]) {
            if (String.isNotBlank(l.Email)) {
                cache.emailToLead.put(l.Email.toLowerCase(), l);
            }
        }

        return cache;
    }

    /**
     * Match task content to Contact/Lead using cached data (no SOQL in loop)
     * Sets WhoId on Task and collects ALL matched contacts for TaskRelation
     * NO REGEX - uses simple string parsing
     * @param toDoTask The Microsoft To-Do task
     * @param sfTask The Salesforce Task to update with WhoId
     * @param cache Pre-built cache of email -> Contact/Lead mappings
     * @return TaskMatchInfo with primary match and all matched contact IDs
     */
    private static TaskMatchInfo matchTaskWithCache(
        AIMicrosoftTaskService.ToDoTask toDoTask,
        Task sfTask,
        MatchCache cache
    ) {
        // Extract any email addresses from task title or body
        String searchText = (toDoTask.title != null ? toDoTask.title : '') + ' ' +
                           (toDoTask.body != null ? toDoTask.body : '');

        // Use simple email extraction - no regex
        Set<String> extractedEmails = extractEmailsSimple(searchText);

        // Collect ALL matching Contacts and Leads from emails in task
        List<Id> allMatchedContactIds = new List<Id>();
        List<Id> allMatchedLeadIds = new List<Id>();
        Contact primaryContact = null;
        Lead primaryLead = null;

        for (String email : extractedEmails) {
            // Check for Contact match
            if (cache.emailToContact.containsKey(email)) {
                Contact c = cache.emailToContact.get(email);
                allMatchedContactIds.add(c.Id);
                if (primaryContact == null) {
                    primaryContact = c;
                }
            }
            // Check for Lead match (only if no Contact for this email)
            else if (cache.emailToLead.containsKey(email)) {
                Lead l = cache.emailToLead.get(email);
                allMatchedLeadIds.add(l.Id);
                if (primaryLead == null) {
                    primaryLead = l;
                }
            }
        }

        // No email matches found
        if (allMatchedContactIds.isEmpty() && allMatchedLeadIds.isEmpty()) {
            return null;
        }

        // Build match info
        TaskMatchInfo matchInfo = new TaskMatchInfo();
        matchInfo.confidence = 95; // Direct email match

        // Prefer Contacts over Leads for primary WhoId
        if (primaryContact != null) {
            sfTask.WhoId = primaryContact.Id;
            matchInfo.whoId = primaryContact.Id;
            matchInfo.whoName = primaryContact.Name;
            matchInfo.whoType = 'Contact';
            // Store ALL matched Contact IDs for TaskRelation
            matchInfo.allMatchedContactIds = allMatchedContactIds;
        } else if (primaryLead != null) {
            sfTask.WhoId = primaryLead.Id;
            matchInfo.whoId = primaryLead.Id;
            matchInfo.whoName = primaryLead.Name;
            matchInfo.whoType = 'Lead';
            // Store ALL matched Lead IDs for TaskRelation
            matchInfo.allMatchedContactIds = allMatchedLeadIds;
        }

        return matchInfo;
    }

    /**
     * Create TaskRelation records for Shared Activities
     * Links additional Contacts/Leads beyond the primary WhoId
     * @param taskIdToRelationIds Map of Task ID to list of Contact/Lead IDs
     */
    private static void createTaskRelations(Map<Id, List<Id>> taskIdToRelationIds) {
        if (taskIdToRelationIds == null || taskIdToRelationIds.isEmpty()) {
            return;
        }

        List<SObject> relationsToInsert = new List<SObject>();
        Schema.SObjectType taskRelationType = Schema.getGlobalDescribe().get('TaskRelation');

        // TaskRelation may not exist in all orgs (requires Shared Activities enabled)
        if (taskRelationType == null) {
            System.debug('TaskRelation object not available - Shared Activities may not be enabled');
            return;
        }

        for (Id taskId : taskIdToRelationIds.keySet()) {
            for (Id relationId : taskIdToRelationIds.get(taskId)) {
                SObject tr = taskRelationType.newSObject();
                tr.put('TaskId', taskId);
                tr.put('RelationId', relationId);
                tr.put('IsWhat', false);
                relationsToInsert.add(tr);
            }
        }

        if (!relationsToInsert.isEmpty()) {
            // Use partial success to handle any permission issues
            Database.SaveResult[] results = Database.insert(relationsToInsert, false);
            Integer successCount = 0;
            for (Database.SaveResult sr : results) {
                if (sr.isSuccess()) {
                    successCount++;
                }
            }
            System.debug('Created ' + successCount + ' TaskRelation records for Shared Activities');
        }
    }

    /**
     * Send bell notifications for imported tasks
     */
    private static void sendTaskImportNotifications(List<ImportedTaskInfo> importedTasks) {
        try {
            // Query for the Custom Notification Type
            List<CustomNotificationType> notifTypes = [
                SELECT Id FROM CustomNotificationType
                WHERE DeveloperName = 'AI_Email_Match_Notification'
                LIMIT 1
            ];

            if (notifTypes.isEmpty()) {
                System.debug('CustomNotificationType "AI_Email_Match_Notification" not found - skipping task notifications');
                return;
            }

            CustomNotificationType notifType = notifTypes[0];

            for (ImportedTaskInfo taskInfo : importedTasks) {
                try {
                    Messaging.CustomNotification notification = new Messaging.CustomNotification();

                    // Truncate subject for title
                    String truncatedSubject = taskInfo.subject.length() > 40
                        ? taskInfo.subject.substring(0, 40) + '...'
                        : taskInfo.subject;

                    notification.setTitle('✅ Task imported: ' + truncatedSubject);
                    notification.setBody('Task imported from Microsoft To-Do.\nClick to view the task.');
                    notification.setNotificationTypeId(notifType.Id);
                    notification.setTargetId(taskInfo.taskId);

                    notification.send(new Set<String>{UserInfo.getUserId()});
                } catch (Exception e) {
                    System.debug('Failed to send task notification: ' + e.getMessage());
                }
            }
        } catch (Exception e) {
            System.debug('Error sending task import notifications: ' + e.getMessage());
        }
    }

    /**
     * Check if task sync is available for current user
     * @param providerType The task provider to check (MICROSOFT_GRAPH or GOOGLE_TASKS)
     * @return Map with access status and any error message
     */
    @AuraEnabled(cacheable=false)
    public static Map<String, Object> checkTaskAccess(String providerType) {
        Map<String, Object> result = new Map<String, Object>();

        try {
            // Default to Microsoft if not specified
            if (String.isBlank(providerType)) {
                providerType = 'MICROSOFT_GRAPH';
            }

            Boolean isAccessible = false;
            String errorMessage = '';

            if (providerType == 'GOOGLE_TASKS') {
                // Google Tasks not yet implemented
                isAccessible = false;
                errorMessage = 'Google Tasks integration is not yet available. Please use Microsoft To-Do or check back later.';
            } else {
                // Microsoft To-Do
                isAccessible = AIMicrosoftTaskService.isTaskAccessible();
                if (!isAccessible) {
                    errorMessage = 'Microsoft To-Do access not available. Please ensure Tasks.Read permission is granted.';
                }
            }

            result.put('isAccessible', isAccessible);
            result.put('providerType', providerType);

            if (isAccessible) {
                result.put('userEmail', getUserEmail());
            } else {
                result.put('error', errorMessage);
            }
        } catch (Exception e) {
            result.put('isAccessible', false);
            result.put('error', 'Error checking task access: ' + e.getMessage());
        }

        return result;
    }

    /**
     * Details about an imported task including linked records
     */
    public class ImportedTaskDetails {
        public Id taskId;
        public Id whoId;
        public String whoName;
        public String whoType;
        public Id whatId;
        public String whatName;
        public String whatType;
    }

    /**
     * Get map of imported tasks by external ID with full details
     */
    private static Map<String, Id> getImportedTasksMap(Set<String> externalIds) {
        Map<String, Id> importedMap = new Map<String, Id>();

        if (externalIds == null || externalIds.isEmpty()) {
            return importedMap;
        }

        try {
            // Query Tasks with Email_Provider_Message_Id__c (used for deduplication)
            // Removed USER_MODE for namespace compatibility - OwnerId filter ensures proper scoping
            for (Task t : [
                SELECT Id, Email_Provider_Message_Id__c
                FROM Task
                WHERE Email_Provider_Message_Id__c IN :externalIds
                AND OwnerId = :UserInfo.getUserId()
            ]) {
                if (String.isNotBlank(t.Email_Provider_Message_Id__c)) {
                    importedMap.put(t.Email_Provider_Message_Id__c, t.Id);
                }
            }
        } catch (Exception e) {
            System.debug('Error querying imported tasks: ' + e.getMessage());
        }

        return importedMap;
    }

    /**
     * Get detailed info about imported tasks including linked records
     */
    private static Map<String, ImportedTaskDetails> getImportedTaskDetails(Set<String> externalIds) {
        Map<String, ImportedTaskDetails> detailsMap = new Map<String, ImportedTaskDetails>();

        if (externalIds == null || externalIds.isEmpty()) {
            return detailsMap;
        }

        try {
            // Removed USER_MODE for namespace compatibility - OwnerId filter ensures proper scoping
            for (Task t : [
                SELECT Id, Email_Provider_Message_Id__c, WhoId, Who.Name, WhatId, What.Name
                FROM Task
                WHERE Email_Provider_Message_Id__c IN :externalIds
                AND OwnerId = :UserInfo.getUserId()
            ]) {
                if (String.isNotBlank(t.Email_Provider_Message_Id__c)) {
                    ImportedTaskDetails details = new ImportedTaskDetails();
                    details.taskId = t.Id;

                    // Get WhoId details (Contact or Lead)
                    if (t.WhoId != null) {
                        details.whoId = t.WhoId;
                        details.whoName = t.Who.Name;
                        String prefix = String.valueOf(t.WhoId).substring(0, 3);
                        details.whoType = (prefix == '003') ? 'Contact' : 'Lead';
                    }

                    // Get WhatId details (Account, Opportunity, etc.)
                    if (t.WhatId != null) {
                        details.whatId = t.WhatId;
                        details.whatName = t.What.Name;
                        String prefix = String.valueOf(t.WhatId).substring(0, 3);
                        if (prefix == '001') {
                            details.whatType = 'Account';
                        } else if (prefix == '006') {
                            details.whatType = 'Opportunity';
                        } else if (prefix == '500') {
                            details.whatType = 'Case';
                        } else {
                            details.whatType = 'Record';
                        }
                    }

                    detailsMap.put(t.Email_Provider_Message_Id__c, details);
                }
            }
        } catch (Exception e) {
            System.debug('Error querying imported task details: ' + e.getMessage());
        }

        return detailsMap;
    }

    /**
     * Get user email from Microsoft Graph
     */
    private static String getUserEmail() {
        try {
            HttpRequest req = new HttpRequest();
            req.setEndpoint(AINamedCredentialService.getMicrosoftGraphEndpoint() + '/v1.0/me');
            req.setMethod('GET');
            req.setTimeout(30000);

            Http http = new Http();
            HttpResponse response = http.send(req);

            if (response.getStatusCode() == 200) {
                Map<String, Object> userInfo = (Map<String, Object>) JSON.deserializeUntyped(response.getBody());
                String email = (String) userInfo.get('userPrincipalName');
                if (String.isBlank(email)) {
                    email = (String) userInfo.get('mail');
                }
                return email;
            }
        } catch (Exception e) {
            System.debug('Error getting user email: ' + e.getMessage());
        }
        return '';
    }

    /**
     * Extract email addresses from text without using regex
     * NO REGEX - avoids "regex too complicated" errors
     * @param text The text to search for email addresses
     * @return Set of lowercase email addresses found
     */
    private static Set<String> extractEmailsSimple(String text) {
        Set<String> emails = new Set<String>();
        if (String.isBlank(text)) {
            return emails;
        }

        // Extract words by scanning character by character - NO REGEX
        List<String> words = splitByDelimiters(text);

        for (String word : words) {
            word = word.trim();
            if (isValidEmail(word)) {
                emails.add(word.toLowerCase());
            }
        }

        return emails;
    }

    /**
     * Split text by common delimiters without regex
     */
    private static List<String> splitByDelimiters(String text) {
        List<String> words = new List<String>();
        String currentWord = '';
        String delimiters = ' \t\n\r,;:<>()[]{}"\'\\/|';

        for (Integer i = 0; i < text.length(); i++) {
            String ch = text.substring(i, i + 1);
            if (delimiters.contains(ch)) {
                if (String.isNotBlank(currentWord)) {
                    words.add(currentWord);
                    currentWord = '';
                }
            } else {
                currentWord += ch;
            }
        }

        if (String.isNotBlank(currentWord)) {
            words.add(currentWord);
        }

        return words;
    }

    /**
     * Check if a string looks like a valid email address
     * NO REGEX - simple character validation
     */
    private static Boolean isValidEmail(String word) {
        if (String.isBlank(word) || word.length() < 5) {
            return false;
        }

        // Must contain exactly one @
        Integer atPos = word.indexOf('@');
        if (atPos < 1 || atPos == word.length() - 1) {
            return false;
        }

        // Check for multiple @
        if (word.indexOf('@', atPos + 1) > -1) {
            return false;
        }

        // Domain must have at least one dot
        String domain = word.substring(atPos + 1);
        Integer dotPos = domain.lastIndexOf('.');
        if (dotPos < 1 || dotPos == domain.length() - 1) {
            return false;
        }

        // TLD must be at least 2 characters
        String tld = domain.substring(dotPos + 1);
        if (tld.length() < 2) {
            return false;
        }

        // Basic character validation - no spaces or obvious invalid chars
        String invalidChars = ' \t\n\r<>()[]{}';
        for (Integer i = 0; i < invalidChars.length(); i++) {
            if (word.contains(invalidChars.substring(i, i + 1))) {
                return false;
            }
        }

        return true;
    }
    
    /**
     * Get the total count of imported tasks for the CURRENT USER
     * Only counts tasks imported through this app (manual import, scheduler, or Run Now)
     * Excludes manually created tasks or pre-existing tasks in the org
     * @return Total count of imported Task records for current user
     */
    @AuraEnabled(cacheable=false)
    public static Integer getTotalImportedTaskCount() {
        Integer totalCount = 0;
        Id currentUserId = UserInfo.getUserId();
        
        // Count Task records imported through this app by current user
        // Email_Provider_Message_Id__c is set only when tasks are imported through this app
        Map<String, Schema.SObjectField> taskFields = Schema.SObjectType.Task.fields.getMap();
        if (taskFields.containsKey('email_provider_message_id__c')) {
            totalCount = [
                SELECT COUNT()
                FROM Task
                WHERE Email_Provider_Message_Id__c != null
                AND OwnerId = :currentUserId
            ];
        }
        
        return totalCount;
    }
}