/**
 * EmailSyncService - Core service for automated email synchronization
 * PROVIDER-AGNOSTIC: Works with Exchange, Gmail, and any future providers
 *
 * Key Design:
 * - Queries AI_Workspace_Sync_Log__c to determine where last sync left off (per provider)
 * - Creates SEPARATE sync log records for each provider (if user has multiple)
 * - Each provider's sync window is independent
 * - Uses Named Credentials with "Per User" principal for OAuth
 */
public with sharing class AIEmailSyncService {

    private static AI_Email_Sync_Settings__mdt settings;

    /**
     * NEW: Entry point for workspace-based sync (with access token).
     * Used by AIWorkspaceSyncQueueable when syncing via stored refresh tokens.
     * Does NOT rely on Named Credentials or user context.
     * 
     * @param userId The user whose mailbox should be synced
     * @param provider 'Outlook' or 'Gmail' (from AI_Workspace_User__c.Provider__c)
     * @param accessToken Fresh access token from OAuth refresh
     */
    public static void syncUserEmailsWithToken(Id userId, String provider, String accessToken) {
        loadSettings();
        
        // Map provider picklist value to provider type
        String providerType = provider == 'Outlook' ? 'MICROSOFT_GRAPH' : 'GMAIL';
        DateTime startTime = DateTime.now();
        
        // Validate inputs early
        if (String.isBlank(provider) || String.isBlank(accessToken)) {
            createFailedSyncLog(userId, providerType, startTime, 'Provider and access token are required');
            return;
        }
        
        try {
            // Get user email from provider API using the access token
            String userEmail = getUserEmailFromProvider(provider, accessToken);
            
            // Create a token-based provider context
            TokenBasedProviderContext ctx = new TokenBasedProviderContext(provider, providerType, accessToken);
            
            // Sync with token-based context
            syncProviderForUserWithToken(userId, ctx, userEmail);
        } catch (Exception e) {
            // If we fail before sync log is created, create one now
            System.debug(LoggingLevel.ERROR, 'Error in syncUserEmailsWithToken: ' + e.getMessage() + '\n' + e.getStackTraceString());
            createFailedSyncLog(userId, providerType, startTime, e.getMessage());
        }
    }
    
    /**
     * Create a failed sync log when sync fails before normal log creation
     */
    private static void createFailedSyncLog(Id userId, String providerType, DateTime startTime, String errorMessage) {
        try {
            AI_Workspace_Sync_Log__c syncLog = new AI_Workspace_Sync_Log__c(
                User__c = userId,
                Provider_Type__c = providerType,
                Sync_Type__c = 'Scheduled',
                Status__c = 'Failed',
                Start_Time__c = startTime,
                End_Time__c = DateTime.now(),
                Error_Message__c = AIExchangeEmailHelper.truncateField(errorMessage, 32000)
            );
            syncLog.Processing_Time_Seconds__c = 
                (syncLog.End_Time__c.getTime() - syncLog.Start_Time__c.getTime()) / 1000.0;
            insert syncLog;
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Failed to create error sync log: ' + e.getMessage());
        }
    }
    
    /**
     * Get user email from provider API using access token
     */
    private static String getUserEmailFromProvider(String provider, String accessToken) {
        if (provider == 'Outlook') {
            return AIOutlookFetchService.getUserEmail(accessToken);
        } else {
            return AIGmailFetchService.getUserEmail(accessToken);
        }
    }
    
    /**
     * Token-based provider context for workspace sync
     */
    public class TokenBasedProviderContext {
        public String provider { get; set; }      // 'Outlook' or 'Gmail'
        public String providerType { get; set; }  // 'MICROSOFT_GRAPH' or 'GMAIL'
        public String accessToken { get; set; }
        
        public TokenBasedProviderContext(String provider, String providerType, String accessToken) {
            this.provider = provider;
            this.providerType = providerType;
            this.accessToken = accessToken;
        }
    }
    
    /**
     * Sync emails for a specific provider using token-based authentication.
     * Creates its own AI_Workspace_Sync_Log__c record.
     */
    private static void syncProviderForUserWithToken(Id userId, TokenBasedProviderContext ctx, String userEmail) {
        DateTime startTime = DateTime.now();
        
        // Initialize sync log for this provider
        AI_Workspace_Sync_Log__c syncLog = new AI_Workspace_Sync_Log__c(
            User__c = userId,
            Provider_Type__c = ctx.providerType,
            Sync_Type__c = 'Scheduled',
            Status__c = 'In Progress',
            Start_Time__c = startTime
        );
        
        try {
            // Query last successful sync log for THIS provider to determine start time
            DateTime syncWindowStart = getLastSyncTime(userId, ctx.providerType);
            DateTime syncWindowEnd = DateTime.now();
            
            syncLog.Sync_Window_Start__c = syncWindowStart;
            syncLog.Sync_Window_End__c = syncWindowEnd;
            
            // Process sync with token-based fetching
            processSyncForUserWithToken(userId, ctx, userEmail, syncWindowStart, syncWindowEnd, syncLog);
            
            // Mark success if still in progress (no errors)
            if (syncLog.Status__c == 'In Progress') {
                syncLog.Status__c = 'Success';
            }
            
        } catch (Exception e) {
            syncLog.Status__c = 'Failed';
            syncLog.Error_Message__c = e.getMessage();
            System.debug(LoggingLevel.ERROR, 'Email sync error: ' + e.getMessage() + '\n' + e.getStackTraceString());
        }
        
        // Finalize sync log
        syncLog.End_Time__c = DateTime.now();
        syncLog.Processing_Time_Seconds__c =
            (syncLog.End_Time__c.getTime() - syncLog.Start_Time__c.getTime()) / 1000.0;
        
        insert syncLog;
        
        // Send failure notification if sync failed
        if (settings.Notify_Users__c && (syncLog.Status__c == 'Failed' || syncLog.Status__c == 'Partial')) {
            sendErrorNotification(userId, syncLog);
        }
    }
    
    /**
     * Process sync for user using token-based fetching
     */
    private static void processSyncForUserWithToken(
        Id userId,
        TokenBasedProviderContext ctx,
        String userEmail,
        DateTime syncWindowStart,
        DateTime syncWindowEnd,
        AI_Workspace_Sync_Log__c syncLog
    ) {
        // Fetch emails from BOTH inbox and sent folders using token-based fetch services
        List<Map<String, Object>> fetchedEmails = new List<Map<String, Object>>();
        
        // Define folders to sync based on provider type
        List<FolderConfig> foldersToSync = getFoldersToSync(ctx.providerType);
        
        // Track folder-level errors for granular reporting
        List<String> folderErrors = new List<String>();
        List<String> foldersSucceeded = new List<String>();
        
        // Calculate emails per folder
        Integer emailsPerFolder = (Integer) settings.Max_Emails_Per_User__c / foldersToSync.size();
        
        for (FolderConfig folderConfig : foldersToSync) {
            try {
                List<Map<String, Object>> folderEmails;
                
                if (ctx.provider == 'Outlook') {
                    if (folderConfig.folderName == 'inbox') {
                        folderEmails = AIOutlookFetchService.fetchInboxEmails(
                            ctx.accessToken, syncWindowStart, syncWindowEnd, emailsPerFolder
                        );
                    } else {
                        folderEmails = AIOutlookFetchService.fetchSentEmails(
                            ctx.accessToken, syncWindowStart, syncWindowEnd, emailsPerFolder
                        );
                    }
                } else {
                    // Gmail
                    if (folderConfig.folderName == 'INBOX') {
                        folderEmails = AIGmailFetchService.fetchInboxEmails(
                            ctx.accessToken, syncWindowStart, syncWindowEnd, emailsPerFolder
                        );
                    } else {
                        folderEmails = AIGmailFetchService.fetchSentEmails(
                            ctx.accessToken, syncWindowStart, syncWindowEnd, emailsPerFolder
                        );
                    }
                    
                    // Transform Gmail emails to Graph format for compatibility
                    List<Map<String, Object>> transformedEmails = new List<Map<String, Object>>();
                    for (Map<String, Object> email : folderEmails) {
                        transformedEmails.add(AIGmailEmailTransformerFixed.transformToGraphFormat(email));
                    }
                    folderEmails = transformedEmails;
                }
                
                if (folderEmails != null) {
                    fetchedEmails.addAll(folderEmails);
                }
                foldersSucceeded.add(folderConfig.folderName);
                System.debug('Fetched ' + (folderEmails != null ? folderEmails.size() : 0) + ' emails from ' + folderConfig.folderName);
            } catch (Exception e) {
                String errorMsg = 'Failed to fetch from ' + folderConfig.folderName + ': ' + e.getMessage();
                folderErrors.add(errorMsg);
                System.debug(LoggingLevel.ERROR, errorMsg);
            }
        }
        
        // If ANY folder failed, mark sync as Partial
        if (!folderErrors.isEmpty()) {
            String existingErrors = syncLog.Error_Message__c != null ? syncLog.Error_Message__c + '\n' : '';
            syncLog.Error_Message__c = existingErrors + String.join(folderErrors, '\n');
            
            if (!fetchedEmails.isEmpty() || !foldersSucceeded.isEmpty()) {
                syncLog.Status__c = 'Partial';
            }
        }
        
        syncLog.Emails_Fetched__c = fetchedEmails.size();
        
        if (fetchedEmails.isEmpty()) {
            syncLog.Emails_Imported__c = 0;
            return;
        }
        
        // Update Sync_Window_End__c to the date of the newest email fetched
        // This ensures the next sync starts from where we left off (not when the sync ran)
        // IMPORTANT: This fixes the issue where emails are skipped when batch limit is reached
        DateTime newestEmailDate = findNewestEmailDate(fetchedEmails);
        if (newestEmailDate != null) {
            syncLog.Sync_Window_End__c = newestEmailDate;
        }
        
        // Step 1: Deduplicate - remove already-imported emails
        DeduplicationResult dedupeResult = deduplicateEmails(fetchedEmails);
        syncLog.Emails_Duplicate__c = dedupeResult.duplicateCount;
        
        if (dedupeResult.newEmails.isEmpty()) {
            syncLog.Emails_Imported__c = 0;
            return;
        }
        
        // Step 2: Apply exclusion filters
        AIEmailExclusionService.BatchExclusionResult exclusionResult =
            AIEmailExclusionService.filterBatch(dedupeResult.newEmails, ctx.providerType, userEmail);
        
        syncLog.Emails_Excluded__c = exclusionResult.excludedEmails.size();
        syncLog.Exclusion_Summary__c = AIEmailExclusionService.toExclusionSummaryJson(exclusionResult.exclusionCounts);
        
        if (exclusionResult.includedEmails.isEmpty()) {
            syncLog.Emails_Imported__c = 0;
            return;
        }
        
        // Step 3: Fetch full email details (including body) BEFORE matching
        List<Map<String, Object>> fullEmails = fetchFullEmailDetailsWithToken(
            exclusionResult.includedEmails, ctx.provider, ctx.accessToken
        );
        
        // Step 4: Match emails to CRM records
        List<AIQuickMatchService.MatchResult> matchResults =
            AIQuickMatchService.matchBatch(fullEmails);
        
        // Step 5: Filter to only matched emails
        List<Map<String, Object>> fullEmailsToImport = new List<Map<String, Object>>();
        List<AIQuickMatchService.MatchResult> matchesToImport = new List<AIQuickMatchService.MatchResult>();
        Integer unmatchedCount = 0;
        
        for (Integer i = 0; i < fullEmails.size(); i++) {
            AIQuickMatchService.MatchResult match = matchResults[i];
            if (match.confidence > 0) {
                fullEmailsToImport.add(fullEmails[i]);
                matchesToImport.add(match);
            } else {
                unmatchedCount++;
            }
        }
        
        syncLog.Emails_Matched__c = fullEmailsToImport.size();
        syncLog.Emails_Unmatched__c = unmatchedCount;
        
        if (fullEmailsToImport.isEmpty()) {
            syncLog.Emails_Imported__c = 0;
            return;
        }
        
        // Step 6: Create records based on feature flag
        Integer successCount = 0;
        Integer failedCount = 0;
        List<String> importErrors = new List<String>();
        List<Id> createdRecordIds = new List<Id>();
        
        if (AISyncSettingsService.isUseSharedActivities()) {
            AIEmailTaskCreator.EmailImportResult taskResult =
                AIEmailTaskCreator.createEmailTasks(
                    fullEmailsToImport,
                    matchesToImport,
                    ctx.providerType,
                    userEmail
                );
            successCount = taskResult.successCount;
            failedCount = taskResult.failedCount;
            importErrors = taskResult.errors;
            createdRecordIds = taskResult.taskIds;
        } else {
            AIEmailMessageCreator.EmailImportResult importResult =
                AIEmailMessageCreator.createEmailMessagesWithMatches(
                    fullEmailsToImport,
                    matchesToImport,
                    null,
                    ctx.providerType,
                    userEmail
                );
            successCount = importResult.successCount;
            failedCount = importResult.failedCount;
            importErrors = importResult.errors;
            createdRecordIds = importResult.emailMessageIds;
            
            if (!createdRecordIds.isEmpty()) {
                updateEmailsWithSyncLog(createdRecordIds, syncLog.Id);
            }
        }
        
        syncLog.Emails_Imported__c = successCount;
        
        // Send individual notifications
        if (settings.Notify_Users__c && !createdRecordIds.isEmpty()) {
            sendEmailNotifications(userId, fullEmailsToImport, matchesToImport, createdRecordIds);
        }
        
        // Log any import errors
        if (!importErrors.isEmpty()) {
            String existingErrors = syncLog.Error_Message__c != null ? syncLog.Error_Message__c + '\n' : '';
            syncLog.Error_Message__c = existingErrors + String.join(importErrors, '\n');
            
            if (failedCount > 0) {
                syncLog.Status__c = 'Partial';
            }
        }
    }
    
    /**
     * Fetch full email details using token-based services
     */
    private static List<Map<String, Object>> fetchFullEmailDetailsWithToken(
        List<Map<String, Object>> emails,
        String provider,
        String accessToken
    ) {
        if (emails == null || emails.isEmpty()) {
            return new List<Map<String, Object>>();
        }
        
        // Collect message IDs
        List<String> messageIds = new List<String>();
        for (Map<String, Object> email : emails) {
            String emailId = (String) email.get('id');
            if (String.isNotBlank(emailId)) {
                messageIds.add(emailId);
            }
        }
        
        if (messageIds.isEmpty()) {
            return emails;
        }
        
        try {
            List<Map<String, Object>> fullEmails;
            
            if (provider == 'Outlook') {
                fullEmails = AIOutlookFetchService.getEmailDetailsBatch(accessToken, messageIds);
            } else {
                fullEmails = AIGmailFetchService.getEmailDetailsBatch(accessToken, messageIds);
                
                // Transform Gmail emails to Graph format
                List<Map<String, Object>> transformedEmails = new List<Map<String, Object>>();
                for (Map<String, Object> email : fullEmails) {
                    if (email != null) {
                        transformedEmails.add(AIGmailEmailTransformerFixed.transformToGraphFormat(email));
                    } else {
                        transformedEmails.add(null);
                    }
                }
                fullEmails = transformedEmails;
            }
            
            // Filter out nulls and return
            List<Map<String, Object>> result = new List<Map<String, Object>>();
            for (Integer i = 0; i < fullEmails.size(); i++) {
                Map<String, Object> fullEmail = fullEmails[i];
                if (fullEmail != null) {
                    result.add(fullEmail);
                } else if (i < emails.size()) {
                    result.add(emails[i]);
                }
            }
            return result;
        } catch (Exception e) {
            System.debug('Token-based fetch failed, using original data: ' + e.getMessage());
            return emails;
        }
    }

    /**
     * Main entry point - sync emails for one user.
     * Detects ALL authenticated providers and syncs each independently.
     * Creates separate AI_Workspace_Sync_Log__c record for each provider.
     *
     * @param userId The user whose mailbox should be synced
     */
    public static void syncUserEmails(Id userId) {
        loadSettings();

        // Detect ALL providers the user has authenticated with
        List<ProviderContext> authenticatedProviders = detectAllUserProviders(userId);

        if (authenticatedProviders.isEmpty()) {
            // Create a single "Skipped" log entry
            AI_Workspace_Sync_Log__c skipLog = new AI_Workspace_Sync_Log__c(
                User__c = userId,
                Sync_Type__c = 'Scheduled',
                Status__c = 'Skipped',
                Start_Time__c = DateTime.now(),
                End_Time__c = DateTime.now(),
                Error_Message__c = 'No authenticated email provider found'
            );
            insert skipLog;
            return;
        }

        // Process EACH authenticated provider independently
        for (ProviderContext ctx : authenticatedProviders) {
            syncProviderForUser(userId, ctx);
        }
    }

    /**
     * Sync emails for a specific provider.
     * Creates its own AI_Workspace_Sync_Log__c record.
     */
    private static void syncProviderForUser(Id userId, ProviderContext ctx) {
        DateTime startTime = DateTime.now();

        // Initialize sync log for this provider
        AI_Workspace_Sync_Log__c syncLog = new AI_Workspace_Sync_Log__c(
            User__c = userId,
            Provider_Type__c = ctx.providerType,
            Sync_Type__c = 'Scheduled',
            Status__c = 'In Progress',
            Start_Time__c = startTime
        );

        try {
            // Query last successful sync log for THIS provider to determine start time
            DateTime syncWindowStart = getLastSyncTime(userId, ctx.providerType);
            DateTime syncWindowEnd = DateTime.now();

            syncLog.Sync_Window_Start__c = syncWindowStart;
            syncLog.Sync_Window_End__c = syncWindowEnd;

            // Process sync
            processSyncForUser(userId, ctx, syncWindowStart, syncWindowEnd, syncLog);

            // Mark success if still in progress (no errors)
            if (syncLog.Status__c == 'In Progress') {
                syncLog.Status__c = 'Success';
            }

        } catch (Exception e) {
            syncLog.Status__c = 'Failed';
            syncLog.Error_Message__c = e.getMessage();
            System.debug(LoggingLevel.ERROR, 'Email sync error: ' + e.getMessage() + '\n' + e.getStackTraceString());
        }

        // Finalize sync log
        syncLog.End_Time__c = DateTime.now();
        syncLog.Processing_Time_Seconds__c =
            (syncLog.End_Time__c.getTime() - syncLog.Start_Time__c.getTime()) / 1000.0;

        insert syncLog;

        // Send failure notification if sync failed (individual email notifications are sent in processSyncForUser)
        if (settings.Notify_Users__c && (syncLog.Status__c == 'Failed' || syncLog.Status__c == 'Partial')) {
            sendErrorNotification(userId, syncLog);
        }
    }

    /**
     * Core processing logic - completely provider-agnostic.
     * Works with any provider that implements AIEmailProviderService.
     * Fetches from BOTH inbox (received) and sentitems (sent) folders.
     */
    /**
     * Processes a batch of raw emails from Microsoft Graph (Delta Sync)
     */
    public static void processDeltaEmails(List<Object> rawEmails, Id userId) {
        if (rawEmails == null || rawEmails.isEmpty()) return;

        // Convert List<Object> to List<Map<String, Object>>
        List<Map<String, Object>> fetchedEmails = new List<Map<String, Object>>();
        for (Object obj : rawEmails) {
            fetchedEmails.add((Map<String, Object>) obj);
        }

        // IMPORTANT: Get provider and make any callouts BEFORE any DML operations
        // Salesforce doesn't allow callouts after uncommitted DML
        loadSettings();
        AIEmailProviderService provider = AIEmailProviderFactory.getProvider('MICROSOFT_GRAPH');
        String userEmail = provider.getUserEmail();

        // Initialize a sync log for this delta batch
        AI_Workspace_Sync_Log__c syncLog = new AI_Workspace_Sync_Log__c(
            User__c = userId,
            Provider_Type__c = 'MICROSOFT_GRAPH', // Assume Graph for now as this is Delta Sync
            Sync_Type__c = 'Delta',
            Status__c = 'In Progress',
            Start_Time__c = DateTime.now()
        );
        insert syncLog; // Insert after callouts are done

        try {
            syncLog.Emails_Fetched__c = fetchedEmails.size();

            // Deduplicate
            DeduplicationResult dedupeResult = deduplicateEmails(fetchedEmails);
            syncLog.Emails_Duplicate__c = dedupeResult.duplicateCount;

            if (!dedupeResult.newEmails.isEmpty()) {

                // Exclude
                AIEmailExclusionService.BatchExclusionResult exclusionResult =
                    AIEmailExclusionService.filterBatch(dedupeResult.newEmails, 'MICROSOFT_GRAPH', userEmail);
                
                syncLog.Emails_Excluded__c = exclusionResult.excludedEmails.size();
                
                if (!exclusionResult.includedEmails.isEmpty()) {
                    // Fetch Full Details BEFORE matching
                    // IMPORTANT: Must do this before matchBatch() because matchBatch() may create Leads (DML)
                    // and Salesforce doesn't allow callouts after uncommitted DML
                    List<Map<String, Object>> fullEmails = fetchFullEmailDetails(exclusionResult.includedEmails, provider);

                    // Match (may create Leads - DML)
                    List<AIQuickMatchService.MatchResult> matchResults =
                        AIQuickMatchService.matchBatch(fullEmails);

                    // Filter Matched
                    List<Map<String, Object>> fullEmailsToImport = new List<Map<String, Object>>();
                    List<AIQuickMatchService.MatchResult> matchesToImport = new List<AIQuickMatchService.MatchResult>();
                    Integer unmatchedCount = 0;

                    for (Integer i = 0; i < fullEmails.size(); i++) {
                        AIQuickMatchService.MatchResult match = matchResults[i];
                        if (match.confidence > 0) {
                            fullEmailsToImport.add(fullEmails[i]);
                            matchesToImport.add(match);
                        } else {
                            unmatchedCount++;
                        }
                    }
                    syncLog.Emails_Matched__c = fullEmailsToImport.size();
                    syncLog.Emails_Unmatched__c = unmatchedCount;

                    if (!fullEmailsToImport.isEmpty()) {
                         
                         // Create Records
                         Integer successCount = 0;
                         List<Id> createdRecordIds = new List<Id>();
                         List<String> importErrors = new List<String>();

                         if (AISyncSettingsService.isUseSharedActivities()) {
                            AIEmailTaskCreator.EmailImportResult taskResult =
                                AIEmailTaskCreator.createEmailTasks(fullEmailsToImport, matchesToImport, 'MICROSOFT_GRAPH', userEmail);
                            successCount = taskResult.successCount;
                             createdRecordIds = taskResult.taskIds;
                             importErrors = taskResult.errors;
                         } else {
                            AIEmailMessageCreator.EmailImportResult importResult =
                                AIEmailMessageCreator.createEmailMessagesWithMatches(fullEmailsToImport, matchesToImport, null, 'MICROSOFT_GRAPH', userEmail);
                            successCount = importResult.successCount;
                            createdRecordIds = importResult.emailMessageIds;
                            importErrors = importResult.errors;
                            
                            if (!createdRecordIds.isEmpty()) {
                                updateEmailsWithSyncLog(createdRecordIds, syncLog.Id);
                            }
                         }
                         
                         syncLog.Emails_Imported__c = successCount;
                         
                         // Notifications
                         if (settings.Notify_Users__c && !createdRecordIds.isEmpty()) {
                             sendEmailNotifications(userId, fullEmailsToImport, matchesToImport, createdRecordIds);
                         }
                    }
                }
            }
            
            syncLog.Status__c = 'Success';

        } catch (Exception e) {
            syncLog.Status__c = 'Failed';
            syncLog.Error_Message__c = e.getMessage();
            System.debug(LoggingLevel.ERROR, 'Delta email sync error: ' + e.getMessage() + '\n' + e.getStackTraceString());
        } finally {
            syncLog.End_Time__c = DateTime.now();
            update syncLog;
        }
    }

    private static void processSyncForUser(
        Id userId,
        ProviderContext ctx,
        DateTime syncWindowStart,
        DateTime syncWindowEnd,
        AI_Workspace_Sync_Log__c syncLog
    ) {
        // Fetch emails from BOTH inbox and sent folders
        List<Map<String, Object>> fetchedEmails = new List<Map<String, Object>>();

        // Define folders to sync based on provider type
        List<FolderConfig> foldersToSync = getFoldersToSync(ctx.providerType);

        // Track folder-level errors for granular reporting
        List<String> folderErrors = new List<String>();
        List<String> foldersSucceeded = new List<String>();

        for (FolderConfig folderConfig : foldersToSync) {
            AIEmailProviderService.EmailProviderRequest request = new AIEmailProviderService.EmailProviderRequest();
            // Split limit between folders (half for inbox, half for sent)
            request.recordLimit = (Integer) settings.Max_Emails_Per_User__c / foldersToSync.size();
            request.folder = folderConfig.folderName;

            // Build date filter based on provider type and folder
            String dateFilter = buildDateFilter(ctx.providerType, syncWindowStart, syncWindowEnd, folderConfig.dateField);
            request.filterCriteria = dateFilter;

            try {
                AIEmailProviderService.EmailProviderResponse response = ctx.provider.getEmails(request);
                if (response.emails != null) {
                    fetchedEmails.addAll(response.emails);
                }
                foldersSucceeded.add(folderConfig.folderName);
                System.debug('Fetched ' + (response.emails != null ? response.emails.size() : 0) + ' emails from ' + folderConfig.folderName);
            } catch (Exception e) {
                String errorMsg = 'Failed to fetch from ' + folderConfig.folderName + ': ' + e.getMessage();
                folderErrors.add(errorMsg);
                System.debug(LoggingLevel.ERROR, errorMsg);
                // Continue with other folders but track the error
            }
        }

        // If ANY folder failed, mark sync as Partial (not complete failure)
        // This ensures users know some data may be missing
        if (!folderErrors.isEmpty()) {
            String existingErrors = syncLog.Error_Message__c != null ? syncLog.Error_Message__c + '\n' : '';
            syncLog.Error_Message__c = existingErrors + String.join(folderErrors, '\n');

            // Only mark as Partial if we got SOME emails (otherwise it's truly Failed)
            if (!fetchedEmails.isEmpty() || !foldersSucceeded.isEmpty()) {
                syncLog.Status__c = 'Partial';
            }
        }

        syncLog.Emails_Fetched__c = fetchedEmails.size();

        if (fetchedEmails.isEmpty()) {
            syncLog.Emails_Imported__c = 0;
            return;
        }
        
        // Update Sync_Window_End__c to the date of the newest email fetched
        // This ensures the next sync starts from where we left off (not when the sync ran)
        DateTime newestEmailDate = findNewestEmailDate(fetchedEmails);
        if (newestEmailDate != null) {
            syncLog.Sync_Window_End__c = newestEmailDate;
        }

        // Get user's email for exclusion checks
        String userEmail = ctx.provider.getUserEmail();

        // Step 1: Deduplicate - remove already-imported emails
        DeduplicationResult dedupeResult = deduplicateEmails(fetchedEmails);
        syncLog.Emails_Duplicate__c = dedupeResult.duplicateCount;

        if (dedupeResult.newEmails.isEmpty()) {
            syncLog.Emails_Imported__c = 0;
            return;
        }

        // Step 2: Apply exclusion filters
        AIEmailExclusionService.BatchExclusionResult exclusionResult =
            AIEmailExclusionService.filterBatch(dedupeResult.newEmails, ctx.providerType, userEmail);

        syncLog.Emails_Excluded__c = exclusionResult.excludedEmails.size();
        syncLog.Exclusion_Summary__c = AIEmailExclusionService.toExclusionSummaryJson(exclusionResult.exclusionCounts);

        if (exclusionResult.includedEmails.isEmpty()) {
            syncLog.Emails_Imported__c = 0;
            return;
        }

        // Step 3: Fetch full email details (including body) BEFORE matching
        // IMPORTANT: Must do this before matchBatch() because matchBatch() may create Leads (DML)
        // and Salesforce doesn't allow callouts after uncommitted DML
        List<Map<String, Object>> fullEmails = fetchFullEmailDetails(exclusionResult.includedEmails, ctx.provider);

        // Step 4: Match emails to CRM records
        // Note: matchBatch may create Leads (DML) so no callouts allowed after this
        List<AIQuickMatchService.MatchResult> matchResults =
            AIQuickMatchService.matchBatch(fullEmails);

        // Step 5: Filter to only matched emails (MVP: only import matched)
        List<Map<String, Object>> fullEmailsToImport = new List<Map<String, Object>>();
        List<AIQuickMatchService.MatchResult> matchesToImport = new List<AIQuickMatchService.MatchResult>();
        Integer unmatchedCount = 0;

        for (Integer i = 0; i < fullEmails.size(); i++) {
            AIQuickMatchService.MatchResult match = matchResults[i];
            if (match.confidence > 0) {
                fullEmailsToImport.add(fullEmails[i]);
                matchesToImport.add(match);
            } else {
                unmatchedCount++;
            }
        }

        syncLog.Emails_Matched__c = fullEmailsToImport.size();
        syncLog.Emails_Unmatched__c = unmatchedCount;

        if (fullEmailsToImport.isEmpty()) {
            syncLog.Emails_Imported__c = 0;
            return;
        }

        // Step 6: Create records based on feature flag
        // Use Shared Activities (Tasks) or EmailMessage based on settings
        Integer successCount = 0;
        Integer failedCount = 0;
        List<String> importErrors = new List<String>();
        List<Id> createdRecordIds = new List<Id>();

        if (AISyncSettingsService.isUseSharedActivities()) {
            // Create Tasks with TaskRelation (Shared Activities pattern)
            AIEmailTaskCreator.EmailImportResult taskResult =
                AIEmailTaskCreator.createEmailTasks(
                    fullEmailsToImport,
                    matchesToImport,
                    ctx.providerType,
                    userEmail
                );
            successCount = taskResult.successCount;
            failedCount = taskResult.failedCount;
            importErrors = taskResult.errors;
            createdRecordIds = taskResult.taskIds;
        } else {
            // Create EmailMessage records (default behavior)
            AIEmailMessageCreator.EmailImportResult importResult =
                AIEmailMessageCreator.createEmailMessagesWithMatches(
                    fullEmailsToImport,
                    matchesToImport,
                    null, // No context record for auto-sync
                    ctx.providerType,
                    userEmail // Provider email for sent/received detection
                );
            successCount = importResult.successCount;
            failedCount = importResult.failedCount;
            importErrors = importResult.errors;
            createdRecordIds = importResult.emailMessageIds;

            // Update sync log reference on imported emails (EmailMessage only)
            if (!createdRecordIds.isEmpty()) {
                updateEmailsWithSyncLog(createdRecordIds, syncLog.Id);
            }
        }

        syncLog.Emails_Imported__c = successCount;

        // Send individual notifications for each imported email (matching manual import behavior)
        if (settings.Notify_Users__c && !createdRecordIds.isEmpty()) {
            sendEmailNotifications(userId, fullEmailsToImport, matchesToImport, createdRecordIds);
        }

        // Log any import errors
        if (!importErrors.isEmpty()) {
            String existingErrors = syncLog.Error_Message__c != null ? syncLog.Error_Message__c + '\n' : '';
            syncLog.Error_Message__c = existingErrors + String.join(importErrors, '\n');

            if (failedCount > 0) {
                syncLog.Status__c = 'Partial';
            }
        }
    }

    /**
     * Get the last successful sync time for a user + provider combination.
     * Queries AI_Workspace_Sync_Log__c to find where we left off.
     *
     * NOTE: Sync_Window_End__c now stores the date of the newest email that was actually
     * fetched (not when the sync ran). This ensures that if the batch limit is reached 
     * before all emails are processed, the next sync will pick up where we left off
     * instead of skipping emails.
     *
     * @param userId The user being synced
     * @param providerType The provider (MICROSOFT_GRAPH or GMAIL)
     * @return DateTime of last synced email, or default lookback if no prior sync
     */
    private static DateTime getLastSyncTime(Id userId, String providerType) {
        List<AI_Workspace_Sync_Log__c> lastLogs = [
            SELECT Id, End_Time__c, Sync_Window_End__c
            FROM AI_Workspace_Sync_Log__c
            WHERE User__c = :userId
              AND Provider_Type__c = :providerType
              AND Status__c IN ('Success', 'Partial')
            WITH USER_MODE
            ORDER BY End_Time__c DESC
            LIMIT 1
        ];

        if (!lastLogs.isEmpty() && lastLogs[0].Sync_Window_End__c != null) {
            // Use Sync_Window_End__c which now contains the date of the newest email fetched
            return lastLogs[0].Sync_Window_End__c;
        }

        // No prior successful sync - use default lookback
        return DateTime.now().addHours(-((Integer) settings.Lookback_Hours__c));
    }
    
    /**
     * Find the newest email date from a list of fetched emails.
     * Used to determine the checkpoint for the next sync run.
     *
     * @param emails List of email data maps
     * @return DateTime of the newest email, or null if no valid dates found
     */
    private static DateTime findNewestEmailDate(List<Map<String, Object>> emails) {
        DateTime newestDate = null;
        
        for (Map<String, Object> email : emails) {
            // Try receivedDateTime first (for inbox), then sentDateTime (for sent)
            String dateStr = (String) email.get('receivedDateTime');
            if (String.isBlank(dateStr)) {
                dateStr = (String) email.get('sentDateTime');
            }
            
            if (String.isNotBlank(dateStr)) {
                try {
                    // Parse ISO 8601 date format (e.g., "2026-01-12T03:50:49Z")
                    DateTime emailDate = parseISODateTime(dateStr);
                    if (emailDate != null && (newestDate == null || emailDate > newestDate)) {
                        newestDate = emailDate;
                    }
                } catch (Exception e) {
                    System.debug('Failed to parse email date: ' + dateStr);
                }
            }
        }
        
        return newestDate;
    }
    
    /**
     * Parse an ISO 8601 date string to DateTime.
     * Handles formats like "2026-01-12T03:50:49Z" and "2026-01-12T03:50:49.000Z"
     */
    private static DateTime parseISODateTime(String isoString) {
        if (String.isBlank(isoString)) {
            return null;
        }
        
        try {
            // Remove the 'Z' suffix and milliseconds if present
            String cleanStr = isoString.replace('Z', '').replace('+00:00', '');
            
            // Handle milliseconds
            if (cleanStr.contains('.')) {
                cleanStr = cleanStr.substringBefore('.');
            }
            
            // Parse: yyyy-MM-ddTHH:mm:ss
            List<String> parts = cleanStr.split('T');
            if (parts.size() != 2) return null;
            
            List<String> dateParts = parts[0].split('-');
            List<String> timeParts = parts[1].split(':');
            
            if (dateParts.size() != 3 || timeParts.size() < 2) return null;
            
            Integer year = Integer.valueOf(dateParts[0]);
            Integer month = Integer.valueOf(dateParts[1]);
            Integer day = Integer.valueOf(dateParts[2]);
            Integer hour = Integer.valueOf(timeParts[0]);
            Integer minute = Integer.valueOf(timeParts[1]);
            Integer second = timeParts.size() > 2 ? Integer.valueOf(timeParts[2]) : 0;
            
            return DateTime.newInstanceGmt(year, month, day, hour, minute, second);
        } catch (Exception e) {
            System.debug('Error parsing ISO date: ' + isoString + ' - ' + e.getMessage());
            return null;
        }
    }

    /**
     * Wrapper class for provider context
     */
    private class ProviderContext {
        public AIEmailProviderService provider { get; set; }
        public String providerType { get; set; }

        public ProviderContext(AIEmailProviderService provider, String providerType) {
            this.provider = provider;
            this.providerType = providerType;
        }
    }

    /**
     * Detect ALL providers the user has authenticated with.
     * Returns list of all authenticated providers (could be multiple).
     *
     * @param userId The user to check authentication for
     */
    private static List<ProviderContext> detectAllUserProviders(Id userId) {
        List<ProviderContext> authenticatedProviders = new List<ProviderContext>();
        List<AI_Email_Provider__mdt> activeProviders = AIEmailProviderFactory.getActiveProviders();

        for (AI_Email_Provider__mdt config : activeProviders) {
            try {
                AIEmailProviderService provider = AIEmailProviderFactory.getProvider(config.Provider_Type__c);

                // Check if THIS user has authenticated with this provider
                // Named Credentials with "Per User" principal handles per-user OAuth
                if (provider.isAuthenticated()) {
                    authenticatedProviders.add(new ProviderContext(provider, config.Provider_Type__c));
                }
            } catch (Exception e) {
                // Provider not configured or error - try next
                System.debug('Provider ' + config.Provider_Type__c + ' check failed: ' + e.getMessage());
            }
        }

        return authenticatedProviders;
    }

    /**
     * Folder configuration for syncing
     */
    private class FolderConfig {
        public String folderName { get; set; }
        public String dateField { get; set; }

        public FolderConfig(String folderName, String dateField) {
            this.folderName = folderName;
            this.dateField = dateField;
        }
    }

    /**
     * Get list of folders to sync based on provider type
     */
    private static List<FolderConfig> getFoldersToSync(String providerType) {
        List<FolderConfig> folders = new List<FolderConfig>();

        if (providerType == 'MICROSOFT_GRAPH') {
            // Inbox uses receivedDateTime, Sent uses sentDateTime
            folders.add(new FolderConfig('inbox', 'receivedDateTime'));
            folders.add(new FolderConfig('sentitems', 'sentDateTime'));
        } else if (providerType == 'GMAIL') {
            // Gmail uses labels instead of folders
            folders.add(new FolderConfig('INBOX', 'internalDate'));
            folders.add(new FolderConfig('SENT', 'internalDate'));
        }

        return folders;
    }

    /**
     * Build date filter string based on provider type and date field
     */
    private static String buildDateFilter(String providerType, DateTime startDate, DateTime endDate, String dateField) {
        if (providerType == 'MICROSOFT_GRAPH') {
            // OData filter format for Microsoft Graph
            String startStr = startDate.formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'');
            String endStr = endDate.formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'');
            return dateField + ' ge ' + startStr + ' and ' + dateField + ' le ' + endStr;
        } else if (providerType == 'GMAIL') {
            // Gmail search query format
            Long startEpoch = startDate.getTime() / 1000;
            Long endEpoch = endDate.getTime() / 1000;
            return 'after:' + startEpoch + ' before:' + endEpoch;
        }
        return null;
    }

    /**
     * Deduplication result wrapper
     */
    public class DeduplicationResult {
        public List<Map<String, Object>> newEmails { get; set; }
        public Integer duplicateCount { get; set; }

        public DeduplicationResult() {
            this.newEmails = new List<Map<String, Object>>();
            this.duplicateCount = 0;
        }
    }

    /**
     * Remove emails that have already been imported
     */
    public static DeduplicationResult deduplicateEmails(List<Map<String, Object>> emails) {
        DeduplicationResult result = new DeduplicationResult();

        // Collect message IDs
        Set<String> messageIds = new Set<String>();
        for (Map<String, Object> email : emails) {
            String msgId = (String) email.get('internetMessageId');
            if (String.isNotBlank(msgId)) {
                messageIds.add(msgId);
            }
        }

        // Query existing EmailMessages
        Set<String> existingMessageIds = new Set<String>();
        if (!messageIds.isEmpty()) {
            for (EmailMessage em : [
                SELECT MessageIdentifier
                FROM EmailMessage
                WHERE MessageIdentifier IN :messageIds
                WITH USER_MODE
            ]) {
                if (String.isNotBlank(em.MessageIdentifier)) {
                    existingMessageIds.add(em.MessageIdentifier);
                }
            }
        }

        // Filter out duplicates
        for (Map<String, Object> email : emails) {
            String msgId = (String) email.get('internetMessageId');
            if (String.isBlank(msgId) || !existingMessageIds.contains(msgId)) {
                result.newEmails.add(email);
            } else {
                result.duplicateCount++;
            }
        }

        return result;
    }

    /**
     * Fetch full email details (including body) for emails to import.
     * The list view API excludes body for performance.
     * OPTIMIZED: Uses batch API to reduce callouts from N to ceil(N/20).
     *
     * @param emails List of email data (with 'id' field)
     * @param provider The email provider to use for fetching
     * @return List of full email data including body content
     */
    private static List<Map<String, Object>> fetchFullEmailDetails(
        List<Map<String, Object>> emails,
        AIEmailProviderService provider
    ) {
        List<Map<String, Object>> fullEmails = new List<Map<String, Object>>();

        if (emails == null || emails.isEmpty()) {
            return fullEmails;
        }

        // Collect all message IDs
        List<String> messageIds = new List<String>();
        Map<Integer, Map<String, Object>> originalEmailsByIndex = new Map<Integer, Map<String, Object>>();

        for (Integer i = 0; i < emails.size(); i++) {
            Map<String, Object> email = emails[i];
            String emailId = (String) email.get('id');
            if (String.isNotBlank(emailId)) {
                messageIds.add(emailId);
                originalEmailsByIndex.put(i, email);
            }
        }

        if (messageIds.isEmpty()) {
            return emails; // Return originals if no IDs found
        }

        try {
            // Use batch API to fetch all emails efficiently
            List<Map<String, Object>> batchResults = provider.getEmailsBatch(messageIds);

            // Process results, falling back to original data if batch fetch failed
            for (Integer i = 0; i < batchResults.size(); i++) {
                Map<String, Object> fullEmail = batchResults[i];
                if (fullEmail != null) {
                    fullEmails.add(fullEmail);
                } else {
                    // Fallback to original data (no body)
                    Map<String, Object> original = originalEmailsByIndex.get(i);
                    fullEmails.add(original != null ? original : new Map<String, Object>());
                }
            }
        } catch (Exception e) {
            System.debug('Batch fetch failed, using original data: ' + e.getMessage());
            // Fallback to original emails if batch completely fails
            fullEmails.addAll(emails);
        }

        return fullEmails;
    }

    /**
     * Update imported EmailMessages with sync log reference
     */
    private static void updateEmailsWithSyncLog(List<Id> emailMessageIds, Id syncLogId) {
        // Note: syncLogId will be null at this point since we haven't inserted yet
        // We'll need to do this in a separate step after the sync log is inserted
        // For now, we set Auto_Synced__c flag
        List<EmailMessage> emailsToUpdate = new List<EmailMessage>();

        for (Id emId : emailMessageIds) {
            EmailMessage em = new EmailMessage(Id = emId);
            em.put('Auto_Synced__c', true);
            // Sync_Log__c will be set after sync log is inserted
            emailsToUpdate.add(em);
        }

        if (!emailsToUpdate.isEmpty()) {
            update emailsToUpdate;
        }
    }

    /**
     * Send individual notifications for each imported email (matches manual import behavior).
     * Clicking notification navigates to the matched CRM record (Contact/Account/etc.)
     */
    private static void sendEmailNotifications(
        Id userId,
        List<Map<String, Object>> emails,
        List<AIQuickMatchService.MatchResult> matches,
        List<Id> emailMessageIds
    ) {
        try {
            // Get notification type - try AI_Email_Match_Notification first, fall back to AI_Email_Sync_Notification
            List<CustomNotificationType> notifTypes = [
                SELECT Id FROM CustomNotificationType
                WHERE DeveloperName IN ('AI_Email_Match_Notification', 'AI_Email_Sync_Notification')
                LIMIT 1
            ];

            if (notifTypes.isEmpty()) {
                System.debug('No notification type configured - skipping notifications');
                return;
            }

            Id notifTypeId = notifTypes[0].Id;

            // Collect all record IDs to query names
            Set<Id> contactIds = new Set<Id>();
            Set<Id> leadIds = new Set<Id>();
            Set<Id> accountIds = new Set<Id>();

            for (AIQuickMatchService.MatchResult match : matches) {
                if (match.contactId != null) contactIds.add(match.contactId);
                if (match.leadId != null) leadIds.add(match.leadId);
                if (match.accountId != null) accountIds.add(match.accountId);
            }

            // Query names
            Map<Id, String> recordNames = new Map<Id, String>();
            for (Contact c : [SELECT Id, Name FROM Contact WHERE Id IN :contactIds WITH USER_MODE]) {
                recordNames.put(c.Id, c.Name);
            }
            for (Lead l : [SELECT Id, Name FROM Lead WHERE Id IN :leadIds WITH USER_MODE]) {
                recordNames.put(l.Id, l.Name);
            }
            for (Account a : [SELECT Id, Name FROM Account WHERE Id IN :accountIds WITH USER_MODE]) {
                recordNames.put(a.Id, a.Name);
            }

            // Send notification for each email
            for (Integer i = 0; i < emails.size() && i < matches.size() && i < emailMessageIds.size(); i++) {
                Map<String, Object> email = emails[i];
                AIQuickMatchService.MatchResult match = matches[i];

                // Determine target record for notification click
                Id targetId = null;
                String targetType = '';
                String targetName = '';

                if (match.contactId != null) {
                    targetId = match.contactId;
                    targetType = 'Contact';
                    targetName = recordNames.get(match.contactId);
                } else if (match.leadId != null) {
                    targetId = match.leadId;
                    targetType = 'Lead';
                    targetName = recordNames.get(match.leadId);
                } else if (match.accountId != null) {
                    targetId = match.accountId;
                    targetType = 'Account';
                    targetName = recordNames.get(match.accountId);
                }

                // Skip if no target found
                if (targetId == null) {
                    continue;
                }

                if (String.isBlank(targetName)) {
                    targetName = targetType;
                }

                // Build notification
                String subject = (String) email.get('subject');
                if (String.isBlank(subject)) subject = '(No Subject)';
                String truncatedSubject = subject.length() > 40 ? subject.substring(0, 40) + '...' : subject;

                Messaging.CustomNotification notification = new Messaging.CustomNotification();
                notification.setTitle('✉️ ' + truncatedSubject);
                notification.setBody('Auto-synced to ' + targetType + ': ' + targetName + '\nConfidence: ' + match.confidence + '%');
                notification.setNotificationTypeId(notifTypeId);
                notification.setTargetId(targetId);

                try {
                    notification.send(new Set<String>{ userId });
                } catch (Exception e) {
                    System.debug('Failed to send notification for email: ' + subject + ' - ' + e.getMessage());
                }
            }
        } catch (Exception e) {
            System.debug('Error sending email notifications: ' + e.getMessage());
        }
    }

    /**
     * Send notification for sync errors/failures
     */
    private static void sendErrorNotification(Id userId, AI_Workspace_Sync_Log__c syncLog) {
        try {
            List<CustomNotificationType> notifTypes = [
                SELECT Id FROM CustomNotificationType
                WHERE DeveloperName IN ('AI_Email_Match_Notification', 'AI_Email_Sync_Notification')
                LIMIT 1
            ];

            if (notifTypes.isEmpty()) {
                return;
            }

            Messaging.CustomNotification notification = new Messaging.CustomNotification();

            String title = syncLog.Status__c == 'Failed' ? '❌ Email Sync Failed' : '⚠️ Email Sync Partial';
            String body = syncLog.Status__c == 'Failed'
                ? 'Sync from ' + syncLog.Provider_Type__c + ' failed. Check sync logs.'
                : syncLog.Emails_Imported__c + ' emails synced (some errors occurred)';

            notification.setTitle(title);
            notification.setBody(body);
            notification.setNotificationTypeId(notifTypes[0].Id);
            notification.setTargetId(syncLog.Id);

            notification.send(new Set<String>{ userId });
        } catch (Exception e) {
            System.debug('Error sending error notification: ' + e.getMessage());
        }
    }

    /**
     * Load settings from Custom Metadata
     */
    private static void loadSettings() {
        if (settings == null) {
            settings = AI_Email_Sync_Settings__mdt.getInstance('Default');
            if (settings == null) {
                throw new EmailSyncException('AI_Email_Sync_Settings__mdt.Default not configured');
            }
        }
    }

    /**
     * Custom exception for sync errors
     */
    public class EmailSyncException extends Exception {}
}