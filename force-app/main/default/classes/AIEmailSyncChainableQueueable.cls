/**
 * AIEmailSyncChainableQueueable - Limit-Aware Continuous Email Sync Engine
 * 
 * This queueable fetches emails in batches using a two-phase approach:
 * Phase 1: Fetch as many batches as possible (callouts)
 * Phase 2: Process all fetched emails (DML)
 * Then chain to continue if more emails exist AND max limit not reached.
 * 
 * Key Features:
 * - Two-phase design avoids DML-before-callout issues
 * - Respects Max_Emails_Per_User__c limit
 * - Uses Transaction Finalizer to chain without depth limits
 * - Date-based cursor for resilient pagination (FIFO order)
 * - Updates Sync_Window_End__c with last processed email date
 * - Sets correct owner on imported records (targetUserId)
 * 
 * @author GPTfy
 * @date 2026-01-19
 */
public class AIEmailSyncChainableQueueable implements Queueable, Database.AllowsCallouts, Finalizer {
    
    // Limit reserves
    private static final Integer RESERVE_CALLOUTS = 5;
    private static final Integer MAX_ERROR_LENGTH = 32000;
    private static final Integer MAX_BATCHES_PER_EXECUTION = 4; // Fetch up to 4 batches per run
    
    // State passed between chained jobs
    private Id syncLogId;
    private Id workspaceUserId;
    private Id targetUserId; // The Salesforce User ID who owns the workspace - records should belong to this user
    private String accessToken;
    private String provider;
    private DateTime inboxCursor;
    private DateTime sentCursor;
    private DateTime syncWindowEnd;
    private Boolean inboxComplete;
    private Boolean sentComplete;
    private Boolean isLastFolderInbox;
    private String userEmail;
    
    // Max emails limit from custom metadata
    private Integer maxEmailsLimit;
    
    // Running totals
    private Integer totalFetched;
    private Integer totalDuplicate;
    private Integer totalExcluded;
    private Integer totalMatched;
    private Integer totalUnmatched;
    private Integer totalImported;
    private Integer totalFailed;
    
    // Track the newest email date processed (for Sync_Window_End__c)
    private DateTime newestProcessedEmailDate;
    
    // Flag for finalizer to know if chaining is needed
    private Boolean needsChaining = false;
    
    // Test support
    @TestVisible
    private static Boolean disableChaining = false;
    
    /**
     * Constructor for initial sync start
     * @param targetUserId The Salesforce User ID who owns the workspace - imported records will be owned by this user
     */
    public AIEmailSyncChainableQueueable(
        Id syncLogId,
        Id workspaceUserId,
        Id targetUserId,
        String accessToken,
        String provider,
        String userEmail,
        DateTime syncWindowStart,
        DateTime syncWindowEnd
    ) {
        this.syncLogId = syncLogId;
        this.workspaceUserId = workspaceUserId;
        this.targetUserId = targetUserId;
        this.accessToken = accessToken;
        this.provider = provider;
        this.userEmail = userEmail;
        this.inboxCursor = syncWindowStart;
        this.sentCursor = syncWindowStart;
        this.syncWindowEnd = syncWindowEnd;
        this.inboxComplete = false;
        this.sentComplete = false;
        this.isLastFolderInbox = false;
        this.totalFetched = 0;
        this.totalDuplicate = 0;
        this.totalExcluded = 0;
        this.totalMatched = 0;
        this.totalUnmatched = 0;
        this.totalImported = 0;
        this.totalFailed = 0;
        this.newestProcessedEmailDate = syncWindowStart;
        // Get max emails limit from custom metadata
        this.maxEmailsLimit = AISyncSettingsService.getMaxEmailsPerUser();
    }
    
    /**
     * Constructor for chained continuation
     */
    public AIEmailSyncChainableQueueable(
        Id syncLogId,
        Id workspaceUserId,
        Id targetUserId,
        String accessToken,
        String provider,
        String userEmail,
        DateTime inboxCursor,
        DateTime sentCursor,
        DateTime syncWindowEnd,
        Boolean inboxComplete,
        Boolean sentComplete,
        Boolean isLastFolderInbox,
        Integer totalFetched,
        Integer totalDuplicate,
        Integer totalExcluded,
        Integer totalMatched,
        Integer totalUnmatched,
        Integer totalImported,
        Integer totalFailed,
        DateTime newestProcessedEmailDate,
        Integer maxEmailsLimit
    ) {
        this.syncLogId = syncLogId;
        this.workspaceUserId = workspaceUserId;
        this.targetUserId = targetUserId;
        this.accessToken = accessToken;
        this.provider = provider;
        this.userEmail = userEmail;
        this.inboxCursor = inboxCursor;
        this.sentCursor = sentCursor;
        this.syncWindowEnd = syncWindowEnd;
        this.inboxComplete = inboxComplete;
        this.sentComplete = sentComplete;
        this.isLastFolderInbox = isLastFolderInbox;
        this.totalFetched = totalFetched;
        this.totalDuplicate = totalDuplicate;
        this.totalExcluded = totalExcluded;
        this.totalMatched = totalMatched;
        this.totalUnmatched = totalUnmatched;
        this.totalImported = totalImported;
        this.totalFailed = totalFailed;
        this.newestProcessedEmailDate = newestProcessedEmailDate;
        this.maxEmailsLimit = maxEmailsLimit;
    }
    
    /**
     * Main execute method - Two Phase Approach
     * 
     * Phase 1: Fetch multiple batches (all callouts)
     * Phase 2: Process all fetched emails (all DML)
     * 
     * This ensures we never violate the "no callouts after DML" rule.
     */
    public void execute(QueueableContext context) {
        // Attach finalizer to handle chaining without depth limits
        if (!Test.isRunningTest()) {
            System.attachFinalizer(this);
        }
        
        Integer batchSize = AISyncSettingsService.getEmailsPerBatch();
        String providerType = provider == 'Outlook' ? 'MICROSOFT_GRAPH' : 'GMAIL';
        
        try {
            if (isSyncComplete()) {
                finalizeSyncLog('Success');
                return;
            }
            
            // ========== PHASE 1: FETCH (Callouts) ==========
            List<FetchedBatch> fetchedBatches = new List<FetchedBatch>();
            Integer batchesFetched = 0;
            
            // Calculate how many more emails we can fetch before hitting the limit
            Integer remainingQuota = maxEmailsLimit - totalFetched;
            
            while (!isSyncComplete() && hasEnoughCallouts() && batchesFetched < MAX_BATCHES_PER_EXECUTION && remainingQuota > 0) {
                String folderToProcess = getNextFolder();
                if (folderToProcess == null) break;
                
                // Limit batch size to remaining quota
                Integer effectiveBatchSize = Math.min(batchSize, remainingQuota);
                
                FetchedBatch batch = fetchBatch(folderToProcess, effectiveBatchSize, providerType);
                if (batch != null && !batch.emails.isEmpty()) {
                    fetchedBatches.add(batch);
                    totalFetched += batch.emails.size();
                    remainingQuota -= batch.emails.size();
                    
                    // Track the newest email date from this batch
                    updateNewestProcessedDate(batch.emails);
                }
                batchesFetched++;
            }
            
            // ========== PHASE 2: PROCESS (DML) ==========
            for (FetchedBatch batch : fetchedBatches) {
                processEmails(batch.emails, providerType);
            }
            
            // Update sync log with current totals
            updateSyncLog();
            
            // Determine if we need to chain
            if (isSyncComplete()) {
                finalizeSyncLog('Success');
            } else {
                needsChaining = true;
            }
            
        } catch (Exception e) {
            appendError('Critical error: ' + e.getMessage());
            finalizeSyncLog('Failed');
            System.debug(LoggingLevel.ERROR, 'AIEmailSyncChainableQueueable error: ' + e.getMessage() + '\n' + e.getStackTraceString());
        }
    }
    
    /**
     * Update the newest processed email date from a batch of emails
     * Since we're fetching in FIFO order (oldest first), the last email in each batch is the newest
     */
    private void updateNewestProcessedDate(List<Map<String, Object>> emails) {
        if (emails == null || emails.isEmpty()) return;
        
        for (Map<String, Object> email : emails) {
            DateTime emailDate = parseEmailDate(email);
            if (emailDate != null && (newestProcessedEmailDate == null || emailDate > newestProcessedEmailDate)) {
                newestProcessedEmailDate = emailDate;
            }
        }
    }
    
    /**
     * Parse email date from email map
     */
    private DateTime parseEmailDate(Map<String, Object> email) {
        try {
            // Try receivedDateTime first (Outlook format)
            String dateStr = (String) email.get('receivedDateTime');
            if (String.isBlank(dateStr)) {
                // Try internalDate for Gmail (milliseconds timestamp)
                Object internalDate = email.get('internalDate');
                if (internalDate != null) {
                    Long millis = Long.valueOf(String.valueOf(internalDate));
                    return DateTime.newInstance(millis);
                }
            }
            
            if (String.isNotBlank(dateStr)) {
                // Parse ISO 8601 format
                return (DateTime) JSON.deserialize('"' + dateStr + '"', DateTime.class);
            }
        } catch (Exception e) {
            System.debug('Error parsing email date: ' + e.getMessage());
        }
        return null;
    }
    
    /**
     * Finalizer execute - Called after queueable completes
     * Uses finalizer to chain, which avoids stack depth issues
     */
    public void execute(FinalizerContext context) {
        if (needsChaining && !disableChaining) {
            System.debug('Finalizer: Chaining to next queueable. Total fetched: ' + totalFetched + ', Max limit: ' + maxEmailsLimit);
            
            AIEmailSyncChainableQueueable nextJob = new AIEmailSyncChainableQueueable(
                syncLogId,
                workspaceUserId,
                targetUserId,
                accessToken,
                provider,
                userEmail,
                inboxCursor,
                sentCursor,
                syncWindowEnd,
                inboxComplete,
                sentComplete,
                isLastFolderInbox,
                totalFetched,
                totalDuplicate,
                totalExcluded,
                totalMatched,
                totalUnmatched,
                totalImported,
                totalFailed,
                newestProcessedEmailDate,
                maxEmailsLimit
            );
            
            System.enqueueJob(nextJob);
        }
    }
    
    /**
     * Wrapper class for fetched batch data
     */
    private class FetchedBatch {
        public String folder;
        public List<Map<String, Object>> emails;
        
        public FetchedBatch(String folder, List<Map<String, Object>> emails) {
            this.folder = folder;
            this.emails = emails;
        }
    }
    
    /**
     * Get the next folder to process (alternating)
     */
    private String getNextFolder() {
        if (inboxComplete && sentComplete) return null;
        
        Boolean processInbox = shouldProcessInbox();
        
        if (processInbox && !inboxComplete) {
            return 'inbox';
        } else if (!sentComplete) {
            return 'sent';
        } else if (!inboxComplete) {
            return 'inbox';
        }
        return null;
    }
    
    /**
     * Fetch a single batch from a folder (CALLOUT)
     */
    private FetchedBatch fetchBatch(String folder, Integer batchSize, String providerType) {
        DateTime cursor = folder == 'inbox' ? inboxCursor : sentCursor;
        String apiFolder = getApiFolder(folder);
        
        try {
            List<Map<String, Object>> emails;
            DateTime newCursor;
            Boolean hasMore;
            
            if (provider == 'Outlook') {
                AIOutlookFetchService.EmailBatchResult result = 
                    AIOutlookFetchService.fetchEmailsWithBody(accessToken, apiFolder, cursor, syncWindowEnd, batchSize);
                
                if (String.isNotBlank(result.errorMessage)) {
                    appendError(folder + ': ' + result.errorMessage);
                    markFolderComplete(folder);
                    return null;
                }
                
                emails = result.emails;
                newCursor = result.lastEmailDate;
                hasMore = result.hasMore;
            } else {
                AIGmailFetchService.EmailBatchResult result = 
                    AIGmailFetchService.fetchEmailsWithBody(accessToken, apiFolder, cursor, syncWindowEnd, batchSize);
                
                if (String.isNotBlank(result.errorMessage)) {
                    appendError(folder + ': ' + result.errorMessage);
                    markFolderComplete(folder);
                    return null;
                }
                
                // Transform Gmail emails to Graph format
                emails = new List<Map<String, Object>>();
                for (Map<String, Object> email : result.emails) {
                    emails.add(AIGmailEmailTransformerFixed.transformToGraphFormat(email));
                }
                newCursor = result.lastEmailDate;
                hasMore = result.hasMore;
            }
            
            // Update cursor and completion status
            if (folder == 'inbox') {
                inboxCursor = newCursor != null ? newCursor : inboxCursor;
                inboxComplete = !hasMore;
            } else {
                sentCursor = newCursor != null ? newCursor : sentCursor;
                sentComplete = !hasMore;
            }
            
            // Toggle folder for alternation
            isLastFolderInbox = (folder == 'inbox');
            
            return new FetchedBatch(folder, emails != null ? emails : new List<Map<String, Object>>());
            
        } catch (Exception e) {
            appendError(folder + ' fetch error: ' + e.getMessage());
            return null;
        }
    }
    
    /**
     * Process fetched emails: dedupe, exclude, match, import (DML)
     */
    private void processEmails(List<Map<String, Object>> emails, String providerType) {
        if (emails == null || emails.isEmpty()) return;
        
        // Step 1: Deduplicate
        AIEmailSyncService.DeduplicationResult dedupeResult = AIEmailSyncService.deduplicateEmails(emails);
        totalDuplicate += dedupeResult.duplicateCount;
        
        if (dedupeResult.newEmails.isEmpty()) return;
        
        // Step 2: Apply exclusion filters
        AIEmailExclusionService.BatchExclusionResult exclusionResult =
            AIEmailExclusionService.filterBatch(dedupeResult.newEmails, providerType, userEmail);
        
        totalExcluded += exclusionResult.excludedEmails.size();
        
        if (exclusionResult.includedEmails.isEmpty()) return;
        
        // Step 3: Match emails to CRM records
        List<AIQuickMatchService.MatchResult> matchResults =
            AIQuickMatchService.matchBatch(exclusionResult.includedEmails);
        
        // Step 4: Filter to matched emails only
        List<Map<String, Object>> emailsToImport = new List<Map<String, Object>>();
        List<AIQuickMatchService.MatchResult> matchesToImport = new List<AIQuickMatchService.MatchResult>();
        
        for (Integer i = 0; i < exclusionResult.includedEmails.size(); i++) {
            AIQuickMatchService.MatchResult match = matchResults[i];
            if (match.confidence > 0) {
                emailsToImport.add(exclusionResult.includedEmails[i]);
                matchesToImport.add(match);
            } else {
                totalUnmatched++;
            }
        }
        
        totalMatched += emailsToImport.size();
        
        if (emailsToImport.isEmpty()) return;
        
        // Step 5: Import emails with correct owner
        try {
            if (AISyncSettingsService.isUseSharedActivities()) {
                // Pass targetUserId to set as OwnerId on Task records
                AIEmailTaskCreator.EmailImportResult taskResult =
                    AIEmailTaskCreator.createEmailTasks(emailsToImport, matchesToImport, providerType, userEmail, targetUserId);
                totalImported += taskResult.successCount;
                totalFailed += taskResult.errors.size();
            } else {
                // Pass syncLogId to link EmailMessage - owner tracked via Sync_Log__c.User__c
                AIEmailMessageCreator.EmailImportResult importResult =
                    AIEmailMessageCreator.createEmailMessagesWithMatches(emailsToImport, matchesToImport, null, providerType, userEmail, syncLogId);
                totalImported += importResult.successCount;
                totalFailed += importResult.errors.size();
            }
        } catch (Exception e) {
            appendError('Import error: ' + e.getMessage());
            totalFailed += emailsToImport.size();
        }
    }
    
    /**
     * Check if we have enough callouts remaining
     */
    private Boolean hasEnoughCallouts() {
        Integer remaining = Limits.getLimitCallouts() - Limits.getCallouts();
        return remaining > RESERVE_CALLOUTS;
    }
    
    /**
     * Check if sync is complete
     * Complete when:
     * 1. Both folders are done, OR
     * 2. We've hit the max emails limit
     */
    private Boolean isSyncComplete() {
        // Check if max emails limit reached
        if (totalFetched >= maxEmailsLimit) {
            System.debug('Max emails limit reached: ' + totalFetched + ' >= ' + maxEmailsLimit);
            return true;
        }
        // Check if both folders are done
        return inboxComplete && sentComplete;
    }
    
    /**
     * Determine which folder to process next
     */
    private Boolean shouldProcessInbox() {
        if (inboxComplete) return false;
        if (sentComplete) return true;
        return !isLastFolderInbox;
    }
    
    /**
     * Mark a folder as complete
     */
    private void markFolderComplete(String folder) {
        if (folder == 'inbox') {
            inboxComplete = true;
        } else {
            sentComplete = true;
        }
    }
    
    /**
     * Get API folder name
     */
    private String getApiFolder(String folder) {
        if (provider == 'Outlook') {
            return folder == 'inbox' ? 'inbox' : 'sentitems';
        } else {
            return folder == 'inbox' ? 'INBOX' : 'SENT';
        }
    }
    
    /**
     * Append error to sync log
     */
    private void appendError(String errorMessage) {
        try {
            AI_Workspace_Sync_Log__c syncLog = [
                SELECT Id, Error_Message__c 
                FROM AI_Workspace_Sync_Log__c 
                WHERE Id = :syncLogId 
                LIMIT 1
            ];
            
            String existing = syncLog.Error_Message__c;
            if (String.isBlank(existing)) existing = '';
            
            String newError = DateTime.now().format('HH:mm:ss') + ': ' + errorMessage;
            String combined = String.isBlank(existing) ? newError : existing + '\n' + newError;
            
            if (combined.length() <= MAX_ERROR_LENGTH) {
                syncLog.Error_Message__c = combined;
                syncLog.Status__c = 'Partial';
                update syncLog;
            }
        } catch (Exception e) {
            System.debug('Error appending error message: ' + e.getMessage());
        }
    }
    
    /**
     * Update sync log with current totals
     */
    private void updateSyncLog() {
        try {
            AI_Workspace_Sync_Log__c syncLog = new AI_Workspace_Sync_Log__c(
                Id = syncLogId,
                Emails_Fetched__c = totalFetched,
                Emails_Duplicate__c = totalDuplicate,
                Emails_Excluded__c = totalExcluded,
                Emails_Matched__c = totalMatched,
                Emails_Unmatched__c = totalUnmatched,
                Emails_Imported__c = totalImported,
                // Use the newest processed email date for Sync_Window_End__c
                // This ensures next sync starts from where we left off
                Sync_Window_End__c = newestProcessedEmailDate
            );
            update syncLog;
        } catch (Exception e) {
            System.debug('Error updating sync log: ' + e.getMessage());
        }
    }
    
    /**
     * Finalize sync log
     */
    private void finalizeSyncLog(String status) {
        try {
            AI_Workspace_Sync_Log__c syncLog = [
                SELECT Id, Error_Message__c, Status__c, Start_Time__c
                FROM AI_Workspace_Sync_Log__c 
                WHERE Id = :syncLogId 
                LIMIT 1
            ];
            
            syncLog.Emails_Fetched__c = totalFetched;
            syncLog.Emails_Duplicate__c = totalDuplicate;
            syncLog.Emails_Excluded__c = totalExcluded;
            syncLog.Emails_Matched__c = totalMatched;
            syncLog.Emails_Unmatched__c = totalUnmatched;
            syncLog.Emails_Imported__c = totalImported;
            // Use newestProcessedEmailDate for Sync_Window_End__c
            // This is the date of the LAST (newest) email we processed
            // Next sync will start from this date
            syncLog.Sync_Window_End__c = newestProcessedEmailDate;
            syncLog.End_Time__c = DateTime.now();
            
            if (status == 'Success' && String.isNotBlank(syncLog.Error_Message__c)) {
                syncLog.Status__c = 'Partial';
            } else {
                syncLog.Status__c = status;
            }
            
            if (syncLog.Start_Time__c != null) {
                syncLog.Processing_Time_Seconds__c = 
                    (DateTime.now().getTime() - syncLog.Start_Time__c.getTime()) / 1000.0;
            }
            
            update syncLog;
            
            System.debug('Sync finalized. Status: ' + status + 
                        ', Fetched: ' + totalFetched + 
                        ', Max Limit: ' + maxEmailsLimit +
                        ', Sync_Window_End: ' + newestProcessedEmailDate);
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error finalizing sync log: ' + e.getMessage());
        }
    }
}