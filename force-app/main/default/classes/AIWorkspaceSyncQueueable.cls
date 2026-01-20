/**
 * AIWorkspaceSyncQueueable - Queueable job for workspace-based sync
 * 
 * Processes sync for workspace users sequentially using stored refresh tokens.
 * Handles Email, Calendar, and Task sync for both Outlook and Gmail.
 * 
 * Design:
 * - Processes ONE workspace user at a time
 * - Uses Finalizer to chain to next user (avoids "too many queueable jobs" error)
 * - Handles auth failures gracefully with notifications
 * - Supports both scheduler (all users) and run-now (current user) modes
 * 
 * @author GPTfy
 * @date 2026-01-16
 */
public class AIWorkspaceSyncQueueable implements Queueable, Database.AllowsCallouts, Finalizer {
    
    public enum SyncType { EMAIL, CALENDAR, TASK }
    
    private List<Id> workspaceUserIds;
    private Integer currentIndex;
    private SyncType currentSyncType;
    private Boolean isRunNowMode;
    
    // State for finalizer to determine next action
    private SyncType nextSyncType;
    private Integer nextIndex;
    private Boolean shouldChain = false;
    
    // Test support
    @TestVisible
    private static Boolean disableChaining = false;
    
    /**
     * Constructor for scheduler mode (processes all users)
     * @param workspaceUserIds List of AI_Workspace_User__c record IDs
     * @param startIndex Starting index in the list
     */
    public AIWorkspaceSyncQueueable(List<Id> workspaceUserIds, Integer startIndex) {
        this.workspaceUserIds = workspaceUserIds;
        this.currentIndex = startIndex;
        this.currentSyncType = SyncType.EMAIL;
        this.isRunNowMode = false;
    }
    
    /**
     * Constructor with sync type
     * @param workspaceUserIds List of AI_Workspace_User__c record IDs
     * @param startIndex Starting index
     * @param syncType Current sync type to execute
     */
    public AIWorkspaceSyncQueueable(List<Id> workspaceUserIds, Integer startIndex, SyncType syncType) {
        this.workspaceUserIds = workspaceUserIds;
        this.currentIndex = startIndex;
        this.currentSyncType = syncType;
        this.isRunNowMode = false;
    }
    
    /**
     * Constructor for run-now mode (current user only)
     * @param workspaceUserIds List of AI_Workspace_User__c record IDs
     * @param startIndex Starting index
     * @param syncType Current sync type
     * @param runNowMode If true, won't chain to other users
     */
    public AIWorkspaceSyncQueueable(List<Id> workspaceUserIds, Integer startIndex, SyncType syncType, Boolean runNowMode) {
        this.workspaceUserIds = workspaceUserIds;
        this.currentIndex = startIndex;
        this.currentSyncType = syncType;
        this.isRunNowMode = runNowMode;
    }
    
    /**
     * Main execute method
     */
    public void execute(QueueableContext context) {
        // Attach finalizer to handle chaining without hitting queueable limits
        if (!Test.isRunningTest()) {
            System.attachFinalizer(this);
        }
        
        if (workspaceUserIds == null || workspaceUserIds.isEmpty() || currentIndex >= workspaceUserIds.size()) {
            System.debug('Workspace sync chain complete.');
            return;
        }
        
        Id workspaceUserId = workspaceUserIds[currentIndex];
        
        // 1. Get workspace user record
        AI_Workspace_User__c workspaceUser = getWorkspaceUser(workspaceUserId);
        if (workspaceUser == null) {
            prepareChainToNext();
            return;
        }
        
        // 2. Decrypt refresh token using existing controller methods
        String refreshToken = decryptRefreshToken(workspaceUser);
        
        if (String.isBlank(refreshToken)) {
            handleAuthFailure(workspaceUser, 'No refresh token found');
            prepareChainToNext();
            return;
        }
        
        // 3. Get fresh access token
        TokenResult tokenResult = refreshAccessToken(workspaceUser.Provider__c, refreshToken);
        
        if (!tokenResult.isSuccess) {
            handleAuthFailure(workspaceUser, tokenResult.errorMessage);
            sendReAuthNotification(workspaceUser);
            prepareChainToNext();
            return;
        }
        
        // 4. Execute current sync type FIRST (before any DML to avoid "uncommitted work" error)
        // Salesforce doesn't allow callouts after DML in the same transaction
        executeSync(workspaceUser, tokenResult.accessToken);
        
        // 5. Update refresh token if rotated (Microsoft rotates tokens)
        // This DML must happen AFTER all callouts are complete
        if (String.isNotBlank(tokenResult.refreshToken)) {
            updateRefreshToken(workspaceUser.Id, tokenResult.refreshToken, workspaceUser.Provider__c);
        }
        
        // 6. Prepare to chain to next sync type or user (via Finalizer)
        prepareChainToNext();
    }
    
    /**
     * Finalizer execute - Called after queueable completes
     * Uses finalizer to chain, which avoids "too many queueable jobs" error
     */
    public void execute(FinalizerContext context) {
        if (shouldChain && !disableChaining) {
            System.debug('Finalizer: Chaining to next workspace sync. Index: ' + nextIndex + ', SyncType: ' + nextSyncType);
            
            AIWorkspaceSyncQueueable nextJob = new AIWorkspaceSyncQueueable(
                workspaceUserIds, nextIndex, nextSyncType, isRunNowMode
            );
            
            // Use delay when moving to next user
            Integer delayMinutes = (nextIndex > currentIndex) ? AISyncSettingsService.getQueueableDelayMinutes() : 0;
            
            if (delayMinutes > 0) {
                System.enqueueJob(nextJob, delayMinutes);
            } else {
                System.enqueueJob(nextJob);
            }
        }
    }
    
    /**
     * Get workspace user record
     * Note: Refresh_Token__c is encrypted so we can't filter on it in SOQL
     */
    private AI_Workspace_User__c getWorkspaceUser(Id workspaceUserId) {
        List<AI_Workspace_User__c> users = [
            SELECT Id, User__c, Provider__c, Refresh_Token__c
            FROM AI_Workspace_User__c
            WHERE Id = :workspaceUserId
            LIMIT 1
        ];
        
        if (users.isEmpty()) {
            return null;
        }
        
        // Check if refresh token exists (filter in Apex since encrypted field)
        AI_Workspace_User__c user = users[0];
        return String.isNotBlank(user.Refresh_Token__c) ? user : null;
    }
    
    /**
     * Decrypt refresh token using the appropriate OAuth controller
     */
    private String decryptRefreshToken(AI_Workspace_User__c workspaceUser) {
        if (String.isBlank(workspaceUser.Refresh_Token__c)) {
            return null;
        }
        
        try {
            if (workspaceUser.Provider__c == 'Outlook') {
                return AIOutlookOAuthController.decryptRefreshToken(workspaceUser.Refresh_Token__c);
            } else {
                return AIGmailOAuthController.decryptRefreshToken(workspaceUser.Refresh_Token__c);
            }
        } catch (Exception e) {
            System.debug('Error decrypting refresh token: ' + e.getMessage());
            return null;
        }
    }
    
    /**
     * Refresh access token using the appropriate OAuth browser service
     */
    private TokenResult refreshAccessToken(String provider, String refreshToken) {
        if (provider == 'Outlook') {
            AIOutlookOAuthBrowserService.TokenResult result = 
                AIOutlookOAuthBrowserService.refreshAccessToken(refreshToken);
            return new TokenResult(result.isSuccess, result.accessToken, result.refreshToken, result.errorMessage);
        } else {
            AIGmailOAuthBrowserService.TokenResult result = 
                AIGmailOAuthBrowserService.refreshAccessToken(refreshToken);
            return new TokenResult(result.isSuccess, result.accessToken, result.refreshToken, result.errorMessage);
        }
    }
    
    /**
     * Execute the current sync type
     */
    private void executeSync(AI_Workspace_User__c workspaceUser, String accessToken) {
        try {
            switch on currentSyncType {
                when EMAIL {
                    if (AISyncSettingsService.isSyncEnabled()) {
                        // Use the new limit-aware chainable sync for emails
                        startChainableEmailSync(workspaceUser, accessToken);
                    }
                }
                when CALENDAR {
                    if (AISyncSettingsService.isCalendarSyncEnabled()) {
                        AICalendarSyncService.syncUserCalendarWithToken(
                            workspaceUser.User__c,
                            workspaceUser.Provider__c,
                            accessToken
                        );
                    }
                }
                when TASK {
                    if (AISyncSettingsService.isTaskSyncEnabled()) {
                        AITaskSyncService.syncUserTasksWithToken(
                            workspaceUser.User__c,
                            workspaceUser.Provider__c,
                            accessToken
                        );
                    }
                }
            }
        } catch (Exception e) {
            logSyncError(workspaceUser, currentSyncType, e);
        }
    }
    
    /**
     * Start the chainable email sync process
     * Creates sync log and enqueues the first chainable job
     */
    private void startChainableEmailSync(AI_Workspace_User__c workspaceUser, String accessToken) {
        String provider = workspaceUser.Provider__c;
        String providerType = provider == 'Outlook' ? 'MICROSOFT_GRAPH' : 'GMAIL';
        DateTime startTime = DateTime.now();
        
        try {
            // Get user email from provider
            String userEmail;
            if (provider == 'Outlook') {
                userEmail = AIOutlookFetchService.getUserEmail(accessToken);
            } else {
                userEmail = AIGmailFetchService.getUserEmail(accessToken);
            }
            
            // Determine sync window
            DateTime syncWindowStart = getLastSyncTime(workspaceUser.User__c, providerType);
            DateTime syncWindowEnd = DateTime.now();
            
            // Create sync log record (In Progress)
            AI_Workspace_Sync_Log__c syncLog = new AI_Workspace_Sync_Log__c(
                User__c = workspaceUser.User__c,
                Provider_Type__c = providerType,
                Sync_Type__c = 'Scheduled',
                Status__c = 'In Progress',
                Start_Time__c = startTime,
                Sync_Window_Start__c = syncWindowStart,
                Sync_Window_End__c = syncWindowEnd
            );
            insert syncLog;
            
            // Start the chainable queueable (runs in fresh transaction with new limits)
            // This is safe because the Finalizer will handle the next user chain
            // Pass workspaceUser.User__c as targetUserId so records are owned by the workspace user
            if (!Test.isRunningTest() && !disableChaining) {
                AIEmailSyncChainableQueueable chainableJob = new AIEmailSyncChainableQueueable(
                    syncLog.Id,
                    workspaceUser.Id,
                    workspaceUser.User__c, // Target User ID - records will be owned by this user
                    accessToken,
                    provider,
                    userEmail,
                    syncWindowStart,
                    syncWindowEnd
                );
                System.enqueueJob(chainableJob);
            } else {
                // In tests, run synchronously (limited but testable)
                AIEmailSyncChainableQueueable chainableJob = new AIEmailSyncChainableQueueable(
                    syncLog.Id,
                    workspaceUser.Id,
                    workspaceUser.User__c, // Target User ID - records will be owned by this user
                    accessToken,
                    provider,
                    userEmail,
                    syncWindowStart,
                    syncWindowEnd
                );
                // Explicitly cast null to QueueableContext to resolve method ambiguity
                chainableJob.execute((QueueableContext) null);
            }
            
        } catch (Exception e) {
            // Create failed sync log
            AI_Workspace_Sync_Log__c failedLog = new AI_Workspace_Sync_Log__c(
                User__c = workspaceUser.User__c,
                Provider_Type__c = providerType,
                Sync_Type__c = 'Scheduled',
                Status__c = 'Failed',
                Start_Time__c = startTime,
                End_Time__c = DateTime.now(),
                Error_Message__c = e.getMessage()
            );
            insert failedLog;
            System.debug(LoggingLevel.ERROR, 'Failed to start chainable email sync: ' + e.getMessage());
        }
    }
    
    /**
     * Get the last sync time from previous successful sync log
     */
    private DateTime getLastSyncTime(Id userId, String providerType) {
        List<AI_Workspace_Sync_Log__c> lastLogs = [
            SELECT Id, Sync_Window_End__c
            FROM AI_Workspace_Sync_Log__c
            WHERE User__c = :userId
              AND Provider_Type__c = :providerType
              AND Status__c IN ('Success', 'Partial')
            ORDER BY End_Time__c DESC
            LIMIT 1
        ];
        
        if (!lastLogs.isEmpty() && lastLogs[0].Sync_Window_End__c != null) {
            return lastLogs[0].Sync_Window_End__c;
        }
        
        // No prior successful sync - use default lookback
        return DateTime.now().addHours(-AISyncSettingsService.getLookbackHours());
    }
    
    /**
     * Update refresh token if rotated
     */
    private void updateRefreshToken(Id workspaceUserId, String newRefreshToken, String provider) {
        try {
            String encryptedToken;
            if (provider == 'Outlook') {
                encryptedToken = AIOutlookOAuthController.encryptRefreshToken(newRefreshToken);
            } else {
                encryptedToken = AIGmailOAuthController.encryptRefreshToken(newRefreshToken);
            }
            
            AI_Workspace_User__c workspaceUser = new AI_Workspace_User__c(
                Id = workspaceUserId,
                Refresh_Token__c = encryptedToken
            );
            update workspaceUser;
            
            System.debug('Updated rotated refresh token for workspace user: ' + workspaceUserId);
        } catch (Exception e) {
            System.debug('Error updating refresh token: ' + e.getMessage());
        }
    }
    
    /**
     * Handle authentication failure
     */
    private void handleAuthFailure(AI_Workspace_User__c workspaceUser, String errorMessage) {
        System.debug('Auth failure for workspace user ' + workspaceUser.Id + ': ' + errorMessage);
        
        // Create a failed sync log entry
        AI_Workspace_Sync_Log__c syncLog = new AI_Workspace_Sync_Log__c(
            User__c = workspaceUser.User__c,
            Provider_Type__c = workspaceUser.Provider__c == 'Outlook' ? 'MICROSOFT_GRAPH' : 'GMAIL',
            Sync_Type__c = 'Scheduled',
            Status__c = 'Failed',
            Start_Time__c = DateTime.now(),
            End_Time__c = DateTime.now(),
            Error_Message__c = 'Authentication failed: ' + errorMessage
        );
        
        try {
            insert syncLog;
        } catch (Exception e) {
            System.debug('Error creating sync log: ' + e.getMessage());
        }
    }
    
    /**
     * Log sync error
     */
    private void logSyncError(AI_Workspace_User__c workspaceUser, SyncType syncType, Exception e) {
        System.debug(LoggingLevel.ERROR, 'Sync error for ' + syncType + ': ' + e.getMessage());
        
        // The individual sync services should have already logged their own errors
        // This is just for unexpected exceptions
    }
    
    /**
     * Prepare chain to next sync type or user
     * Sets state for the Finalizer to handle
     */
    private void prepareChainToNext() {
        if (disableChaining || Test.isRunningTest()) {
            return;
        }
        
        // Determine next sync type and index
        nextIndex = currentIndex;
        
        switch on currentSyncType {
            when EMAIL {
                if (AISyncSettingsService.isCalendarSyncEnabled()) {
                    nextSyncType = SyncType.CALENDAR;
                } else if (AISyncSettingsService.isTaskSyncEnabled()) {
                    nextSyncType = SyncType.TASK;
                } else {
                    nextIndex = currentIndex + 1;
                    nextSyncType = SyncType.EMAIL;
                }
            }
            when CALENDAR {
                if (AISyncSettingsService.isTaskSyncEnabled()) {
                    nextSyncType = SyncType.TASK;
                } else {
                    nextIndex = currentIndex + 1;
                    nextSyncType = SyncType.EMAIL;
                }
            }
            when TASK {
                nextIndex = currentIndex + 1;
                nextSyncType = SyncType.EMAIL;
            }
        }
        
        // In run-now mode, only process current user (don't chain to other users)
        if (isRunNowMode && nextIndex > currentIndex) {
            System.debug('Run-now mode complete for current user.');
            shouldChain = false;
            return;
        }
        
        // Check if more users to process
        if (nextIndex >= workspaceUserIds.size()) {
            System.debug('All workspace users processed.');
            shouldChain = false;
            return;
        }
        
        // Mark for chaining via Finalizer
        shouldChain = true;
    }
    
    /**
     * Send re-authentication notification to user
     */
    private void sendReAuthNotification(AI_Workspace_User__c workspaceUser) {
        try {
            // Get notification type
            List<CustomNotificationType> notifTypes = [
                SELECT Id FROM CustomNotificationType
                WHERE DeveloperName = 'AI_Email_Sync_Notification'
                LIMIT 1
            ];
            
            if (notifTypes.isEmpty()) {
                System.debug('Notification type not found, skipping notification');
                return;
            }
            
            Messaging.CustomNotification notification = new Messaging.CustomNotification();
            notification.setTitle('Action Required: Re-authenticate ' + workspaceUser.Provider__c);
            notification.setBody('Your ' + workspaceUser.Provider__c + ' connection has expired. Please re-authenticate to continue syncing.');
            notification.setNotificationTypeId(notifTypes[0].Id);
            notification.setTargetId(workspaceUser.User__c);
            
            notification.send(new Set<String>{ workspaceUser.User__c });
        } catch (Exception e) {
            System.debug('Failed to send re-auth notification: ' + e.getMessage());
        }
    }
    
    /**
     * Internal token result wrapper
     */
    private class TokenResult {
        public Boolean isSuccess;
        public String accessToken;
        public String refreshToken;
        public String errorMessage;
        
        public TokenResult(Boolean success, String access, String refresh, String error) {
            this.isSuccess = success;
            this.accessToken = access;
            this.refreshToken = refresh;
            this.errorMessage = error;
        }
    }
}