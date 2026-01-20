public with sharing class AIExchangeEmailController {

    /**
     * Retrieves emails from configured email provider (Microsoft Graph by default)
     * @param recordLimit - Number of emails to retrieve (max 100)
     * @param offset - Pagination offset (for offset-based pagination)
     * @param filterCriteria - OData filter string
     * @param providerType - Optional provider type (defaults to MICROSOFT_GRAPH)
     * @param pageToken - Optional page token for cursor-based pagination (Gmail)
     * @return Map containing emails array, total count, hasMore flag, and nextPageToken
     */
    @AuraEnabled(cacheable=false)
    public static Map<String, Object> getExchangeEmails(
        Integer recordLimit,
        Integer offset,
        String filterCriteria,
        String searchTerm,
        String providerType,
        String pageToken
    ) {
        try {
            // Validate inputs
            if (recordLimit == null || recordLimit < 1) recordLimit = 50;
            if (recordLimit > 100) recordLimit = 100;
            if (offset == null || offset < 0) offset = 0;

            // Get provider instance
            AIEmailProviderService provider = String.isNotBlank(providerType) ?
                AIEmailProviderFactory.getProvider(providerType) :
                AIEmailProviderFactory.getDefaultProvider();

            // Build request
            AIEmailProviderService.EmailProviderRequest request =
                new AIEmailProviderService.EmailProviderRequest();
            request.recordLimit = recordLimit;
            request.offset = offset;
            request.filterCriteria = filterCriteria;
            request.searchTerm = searchTerm;
            request.providerType = providerType;
            request.pageToken = pageToken;

            // Call provider
            AIEmailProviderService.EmailProviderResponse providerResponse =
                provider.getEmails(request);

            List<Map<String, Object>> emails = providerResponse.emails;

            // Enrich emails with associations using provider-agnostic service
            if (emails != null && !emails.isEmpty()) {
                emails = AIEmailAssociationService.enrichEmailsWithAssociations(emails);
            }

            return new Map<String, Object>{
                'success' => true,
                'emails' => emails,
                'totalCount' => providerResponse.totalCount,
                'hasMore' => providerResponse.hasMore,
                'nextPageToken' => providerResponse.nextPageToken
            };
            
        } catch (Exception e) {
            // Log error for admin troubleshooting
            System.debug(LoggingLevel.ERROR, 'Error fetching emails: ' + e.getMessage());
            
            return new Map<String, Object>{
                'success' => false,
                'error' => e.getMessage(),
                'errorType' => e.getTypeName()
            };
        }
    }
    
    /**
     * Imports selected emails into Salesforce as EmailMessage records
     * @param messageIds - List of provider message IDs
     * @param parentRecordId - ID of parent Salesforce record
     * @param providerType - Optional provider type (defaults to MICROSOFT_GRAPH)
     * @return Map with success/failed counts and error messages
     */
    @AuraEnabled
    public static Map<String, Object> importSelectedEmails(
        List<String> messageIds,
        Id parentRecordId,
        String providerType
    ) {
        try {
            // Validate inputs
            if (messageIds == null || messageIds.isEmpty()) {
                throw new IllegalArgumentException('No emails selected for import');
            }

            if (parentRecordId == null) {
                throw new IllegalArgumentException('Parent record ID is required');
            }

            // Get provider instance
            AIEmailProviderService provider = String.isNotBlank(providerType) ?
                AIEmailProviderFactory.getProvider(providerType) :
                AIEmailProviderFactory.getDefaultProvider();

            // Fetch full email data from provider using BATCH API
            // This reduces callouts from N to ceil(N/batch_size), respecting governor limits
            List<Map<String, Object>> emailDataList = provider.getEmailsBatch(messageIds);

            // Filter out nulls (failed fetches)
            List<Map<String, Object>> validEmailDataList = new List<Map<String, Object>>();
            for (Map<String, Object> emailData : emailDataList) {
                if (emailData != null) {
                    validEmailDataList.add(emailData);
                }
            }

            // Apply exclusion filters (marketing, confidential, internal)
            String userEmail = provider.getUserEmail();
            AIEmailExclusionService.BatchExclusionResult exclusionResult =
                AIEmailExclusionService.filterBatch(validEmailDataList, providerType, userEmail);

            // Use only non-excluded emails
            validEmailDataList = exclusionResult.includedEmails;
            Integer excludedCount = exclusionResult.excludedEmails.size();

            // Create records based on Shared Activities setting
            Integer successCount = 0;
            Integer failedCount = 0;
            Integer duplicateCount = 0;
            List<String> errors = new List<String>();

            if (AISyncSettingsService.isUseSharedActivities()) {
                // For Shared Activities, we need to match emails first
                List<AIQuickMatchService.MatchResult> matchResults =
                    AIQuickMatchService.matchBatch(validEmailDataList);

                // Get provider email for sent/received detection
                String providerEmail = provider.getUserEmail();

                // Create Tasks with TaskRelation
                AIEmailTaskCreator.EmailImportResult taskResult =
                    AIEmailTaskCreator.createEmailTasks(
                        validEmailDataList,
                        matchResults,
                        providerType,
                        providerEmail
                    );
                successCount = taskResult.successCount;
                failedCount = taskResult.failedCount;
                duplicateCount = taskResult.duplicateCount;
                errors = taskResult.errors;
            } else {
                // Create EmailMessage records (default behavior)
                AIEmailMessageCreator.EmailImportResult result =
                    AIEmailMessageCreator.createEmailMessages(validEmailDataList, parentRecordId, providerType);
                successCount = result.successCount;
                failedCount = result.failedCount;
                duplicateCount = result.duplicateCount;
                errors = result.errors;
            }

            // Add exclusion info to errors for UI visibility
            if (excludedCount > 0) {
                Map<String, Integer> exclusionCounts = exclusionResult.exclusionCounts;
                for (String category : exclusionCounts.keySet()) {
                    Integer count = exclusionCounts.get(category);
                    if (count > 0) {
                        errors.add(count + ' ' + category.toLowerCase() + ' email(s) excluded by filter settings');
                    }
                }
            }

            return new Map<String, Object>{
                'success' => true,
                'successCount' => successCount,
                'failedCount' => failedCount,
                'duplicateCount' => duplicateCount,
                'excludedCount' => excludedCount,
                'errors' => errors
            };

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error importing emails: ' + e.getMessage());

            return new Map<String, Object>{
                'success' => false,
                'error' => e.getMessage(),
                'successCount' => 0,
                'failedCount' => messageIds != null ? messageIds.size() : 0
            };
        }
    }
    
    /**
     * Checks if user is authenticated with the configured email provider
     * @param providerType - Optional provider type (defaults to MICROSOFT_GRAPH)
     * @return Boolean indicating authentication status
     */
    @AuraEnabled
    public static Boolean checkAuthenticationStatus(String providerType) {
        try {
            AIEmailProviderService provider = String.isNotBlank(providerType) ?
                AIEmailProviderFactory.getProvider(providerType) :
                AIEmailProviderFactory.getDefaultProvider();

            return provider.isAuthenticated();

        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Authentication check failed: ' + e.getMessage());
            return false;
        }
    }

    /**
     * Gets authentication details including user email address
     * Auto-detects provider if not specified
     * @param providerType - Optional provider type
     * @return Map with isAuthenticated, userEmail, and providerType
     */
    @AuraEnabled(cacheable=true)
    public static Map<String, Object> getAuthenticationDetails(String providerType) {
        try {
            AIEmailProviderService provider;
            String detectedProviderType = providerType;

            // If no provider specified, try to auto-detect
            if (String.isBlank(providerType)) {
                List<AI_Email_Provider__mdt> activeProviders = AIEmailProviderFactory.getActiveProviders();
                
                for (AI_Email_Provider__mdt config : activeProviders) {
                    try {
                        AIEmailProviderService p = AIEmailProviderFactory.getProvider(config.Provider_Type__c);
                        Boolean isAuth = p.isAuthenticated();
                        System.debug('Provider ' + config.Provider_Type__c + ' isAuthenticated: ' + isAuth);
            
                        if (isAuth) {
                            String userEmail = p.getUserEmail();
                            System.debug('Provider ' + config.Provider_Type__c + ' userEmail: ' + userEmail);
                            
                            provider = p;
                            detectedProviderType = config.Provider_Type__c;
                            break; // Found an authenticated provider
                        } else {
                            System.debug('Provider ' + config.Provider_Type__c + ' authentication failed');
                        }
                    } catch (Exception e) {
                        System.debug(LoggingLevel.WARN,
                            'Error checking authentication for provider ' + config.Provider_Type__c + ': ' + e.getMessage()
                        );
                        continue;
                    }
                }
                
                // If still no provider found, fallback to default
                if (provider == null) {
                    provider = AIEmailProviderFactory.getDefaultProvider();
                    detectedProviderType = 'MICROSOFT_GRAPH';
                }
            } else {
                provider = AIEmailProviderFactory.getProvider(providerType);
            }

            Boolean isAuth = provider.isAuthenticated();
            String userEmail = isAuth ? provider.getUserEmail() : '';

            return new Map<String, Object>{
                'success' => true,
                'isAuthenticated' => isAuth,
                'userEmail' => userEmail,
                'providerType' => detectedProviderType
            };

        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Authentication details check failed: ' + e.getMessage());
            return new Map<String, Object>{
                'success' => false,
                'isAuthenticated' => false,
                'userEmail' => '',
                'error' => e.getMessage()
            };
        }
    }

    /**
     * Initiates OAuth authentication flow
     * @return URL for user to complete authentication
     */
    @AuraEnabled
    public static String initiateAuthentication() {
        // This would redirect user to OAuth consent page
        // Implementation depends on Named Credential configuration
        // For now, return instruction message
        return 'Please contact your administrator to configure Microsoft Exchange authentication.';
    }

    /**
     * Find smart matches for a given email
     * @param senderEmail - Sender's email address
     * @param senderName - Sender's display name
     * @param subject - Email subject
     * @return List of MatchResult objects
     */
    @AuraEnabled(cacheable=true)
    public static List<AISmartMatchingEngine.MatchResult> getSmartMatches(
        String senderEmail,
        String senderName,
        String subject
    ) {
        try {
            return AISmartMatchingEngine.findMatches(senderEmail, senderName, subject);
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error finding smart matches: ' + e.getMessage());
            return new List<AISmartMatchingEngine.MatchResult>();
        }
    }

    /**
     * Auto-match emails using 2-phase approach
     * Phase 1: Quick logical matching (synchronous) - THIS METHOD
     * Phase 2: AI enhancement (asynchronous) - scheduled after this completes
     *
     * @param messageIds - List of provider message IDs to sync
     * @param contextRecordId - Current record context for fallback matching
     * @param providerType - Email provider type (MICROSOFT_GRAPH, GMAIL, etc.)
     * @return Map with match results and sync status
     */
    @AuraEnabled
    public static Map<String, Object> autoMatch(
        List<String> messageIds,
        Id contextRecordId,
        String providerType
    ) {
        try {
            // Validate inputs
            if (messageIds == null || messageIds.isEmpty()) {
                throw new IllegalArgumentException('No emails selected for matching');
            }

            // Enforce 20-email limit for optimal performance
            if (messageIds.size() > 20) {
                throw new IllegalArgumentException(
                    'Please select 20 or fewer emails per sync. You have ' + messageIds.size() +
                    ' selected. You can run multiple syncs if needed.'
                );
            }

            // Get provider instance (works with Gmail or Exchange)
            AIEmailProviderService provider = String.isNotBlank(providerType) ?
                AIEmailProviderFactory.getProvider(providerType) :
                AIEmailProviderFactory.getDefaultProvider();

            // Fetch full email data from provider using BATCH API
            // This reduces callouts from N to ceil(N/batch_size), respecting governor limits
            List<Map<String, Object>> batchResults = provider.getEmailsBatch(messageIds);

            // Filter out nulls (failed fetches)
            List<Map<String, Object>> emailDataList = new List<Map<String, Object>>();
            for (Map<String, Object> emailData : batchResults) {
                if (emailData != null) {
                    emailDataList.add(emailData);
                }
            }

            if (emailDataList.isEmpty()) {
                throw new IllegalArgumentException('Could not fetch any emails from provider');
            }

            // Apply exclusion filters (marketing, confidential, internal)
            String userEmail = provider.getUserEmail();
            AIEmailExclusionService.BatchExclusionResult exclusionResult =
                AIEmailExclusionService.filterBatch(emailDataList, providerType, userEmail);

            // Use only non-excluded emails
            emailDataList = exclusionResult.includedEmails;
            Integer excludedByFilterCount = exclusionResult.excludedEmails.size();

            // If all emails were excluded, return early with exclusion info
            if (emailDataList.isEmpty() && excludedByFilterCount > 0) {
                List<String> exclusionErrors = new List<String>();
                Map<String, Integer> exclusionCounts = exclusionResult.exclusionCounts;
                for (String category : exclusionCounts.keySet()) {
                    Integer count = exclusionCounts.get(category);
                    if (count > 0) {
                        exclusionErrors.add(count + ' ' + category.toLowerCase() + ' email(s) excluded by filter settings');
                    }
                }
                return new Map<String, Object>{
                    'success' => true,
                    'totalEmails' => excludedByFilterCount,
                    'successCount' => 0,
                    'failedCount' => 0,
                    'duplicateCount' => 0,
                    'excludedCount' => excludedByFilterCount,
                    'unmatchedCount' => 0,
                    'matchResults' => new List<AIQuickMatchService.MatchResult>(),
                    'matchType' => 'QuickMatch',
                    'errors' => exclusionErrors
                };
            }

            // PHASE 1: Quick logical matching (< 1 second)
            List<AIQuickMatchService.MatchResult> matchResults =
                AIQuickMatchService.matchBatch(emailDataList);

            // Separate matched and unmatched emails
            List<Map<String, Object>> matchedEmails = new List<Map<String, Object>>();
            List<AIQuickMatchService.MatchResult> matchedResults = new List<AIQuickMatchService.MatchResult>();
            List<Map<String, Object>> unmatchedEmails = new List<Map<String, Object>>();
            List<AIQuickMatchService.MatchResult> unmatchedResults = new List<AIQuickMatchService.MatchResult>();

            for (Integer i = 0; i < emailDataList.size(); i++) {
                AIQuickMatchService.MatchResult match = matchResults[i];
                Map<String, Object> email = emailDataList[i];

                if (match.confidence > 0 && match.matchType != 'None') {
                    matchedEmails.add(email);
                    matchedResults.add(match);
                } else {
                    unmatchedEmails.add(email);
                    unmatchedResults.add(match);
                }
            }

            // Create records for matched emails - use Tasks or EmailMessage based on settings
            Integer successCount = 0;
            Integer failedCount = 0;
            Integer duplicateCount = 0;
            List<String> importErrors = new List<String>();
            List<Id> createdRecordIds = new List<Id>();

            if (!matchedEmails.isEmpty()) {
                // Reuse userEmail from earlier (before DML) - cannot make callouts after matchBatch DML

                if (AISyncSettingsService.isUseSharedActivities()) {
                    // Create Tasks with TaskRelation (Shared Activities pattern)
                    AIEmailTaskCreator.EmailImportResult taskResult =
                        AIEmailTaskCreator.createEmailTasks(
                            matchedEmails,
                            matchedResults,
                            providerType,
                            userEmail
                        );
                    successCount = taskResult.successCount;
                    failedCount = taskResult.failedCount;
                    duplicateCount = taskResult.duplicateCount;
                    importErrors = taskResult.errors;
                    createdRecordIds = taskResult.taskIds;
                } else {
                    // Create EmailMessage records (default behavior)
                    AIEmailMessageCreator.EmailImportResult importResult =
                        AIEmailMessageCreator.createEmailMessagesWithMatches(
                            matchedEmails,
                            matchedResults,
                            contextRecordId,
                            providerType
                        );
                    successCount = importResult.successCount;
                    failedCount = importResult.failedCount;
                    duplicateCount = importResult.duplicateCount;
                    importErrors = importResult.errors;
                    createdRecordIds = importResult.emailMessageIds;
                }
            }

            // Send notifications for matched emails
            if (!matchedEmails.isEmpty() && successCount > 0) {
                // Build a minimal result object for notifications
                AIEmailMessageCreator.EmailImportResult notifResult = new AIEmailMessageCreator.EmailImportResult();
                notifResult.successCount = successCount;
                notifResult.emailMessageIds = createdRecordIds;
                AINotificationService.sendMatchNotifications(matchedEmails, matchedResults, notifResult);
            }

            // Send notifications for UNMATCHED emails (so user knows to create Contact/Account)
            if (!unmatchedEmails.isEmpty()) {
                AINotificationService.sendUnmatchedNotifications(unmatchedEmails, unmatchedResults);
            }

            // Build response for UI with clear indication of matched vs unmatched
            Integer unmatchedCount = unmatchedEmails.size();
            List<String> allErrors = new List<String>(importErrors);

            // Add unmatched email subjects to errors list for UI visibility
            for (Map<String, Object> unmatched : unmatchedEmails) {
                String subject = String.valueOf(unmatched.get('subject'));
                String fromAddr = '';
                Object fromObj = unmatched.get('from');
                if (fromObj instanceof Map<String, Object>) {
                    Map<String, Object> fromMap = (Map<String, Object>) fromObj;
                    Object emailAddr = fromMap.get('emailAddress');
                    if (emailAddr instanceof Map<String, Object>) {
                        fromAddr = String.valueOf(((Map<String, Object>) emailAddr).get('address'));
                    }
                }
                allErrors.add('No match found for "' + subject + '" from ' + fromAddr + '. Create a Contact or Account first.');
            }

            // Add exclusion info to errors for UI visibility
            if (excludedByFilterCount > 0) {
                Map<String, Integer> exclusionCounts = exclusionResult.exclusionCounts;
                for (String category : exclusionCounts.keySet()) {
                    Integer count = exclusionCounts.get(category);
                    if (count > 0) {
                        allErrors.add(count + ' ' + category.toLowerCase() + ' email(s) excluded by filter settings');
                    }
                }
            }

            return new Map<String, Object>{
                'success' => true,
                'totalEmails' => emailDataList.size() + excludedByFilterCount, // Include excluded in total for accuracy
                'successCount' => successCount,
                'failedCount' => failedCount + unmatchedCount,
                'duplicateCount' => duplicateCount,
                'excludedCount' => excludedByFilterCount,
                'unmatchedCount' => unmatchedCount,
                'matchResults' => matchedResults,
                'matchType' => 'QuickMatch',
                'errors' => allErrors
            };

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error in auto-match: ' + e.getMessage());

            return new Map<String, Object>{
                'success' => false,
                'error' => e.getMessage(),
                'totalEmails' => messageIds != null ? messageIds.size() : 0,
                'successCount' => 0,
                'failedCount' => messageIds != null ? messageIds.size() : 0
            };
        }
    }

    /**
     * @deprecated This method uses EmailMatchingService which has SOQL-in-loop issues.
     * Use autoMatch() instead which uses the bulkified AIQuickMatchService.
     *
     * DEPRECATED - Old AI-based sync method (keeping for backwards compatibility)
     * Auto-sync emails with AI-powered matching
     * @param messageIds - List of provider message IDs to sync
     * @param contextRecordId - Optional context record (Account, Contact, etc.)
     * @param providerType - Email provider type
     * @return Map with match results and sync status
     */
    @AuraEnabled
    public static Map<String, Object> autoSyncWithAI(
        List<String> messageIds,
        Id contextRecordId,
        String providerType
    ) {
        try {
            // Validate inputs
            if (messageIds == null || messageIds.isEmpty()) {
                throw new IllegalArgumentException('No emails selected for sync');
            }

            // Enforce 20-email limit for optimal performance
            if (messageIds.size() > AIEmailMatchingService.MAX_BATCH_SIZE) {
                throw new IllegalArgumentException(
                    'Please select ' + AIEmailMatchingService.MAX_BATCH_SIZE +
                    ' or fewer emails per sync. You have ' + messageIds.size() +
                    ' selected. You can run multiple syncs if needed.'
                );
            }

            // Get provider instance
            AIEmailProviderService provider = String.isNotBlank(providerType) ?
                AIEmailProviderFactory.getProvider(providerType) :
                AIEmailProviderFactory.getDefaultProvider();

            // Fetch full email data from provider using BATCH API
            // This reduces callouts from N to ceil(N/batch_size), respecting governor limits
            List<Map<String, Object>> batchResults = provider.getEmailsBatch(messageIds);

            // Filter out nulls (failed fetches)
            List<Map<String, Object>> emailDataList = new List<Map<String, Object>>();
            for (Map<String, Object> emailData : batchResults) {
                if (emailData != null) {
                    emailDataList.add(emailData);
                }
            }

            if (emailDataList.isEmpty()) {
                throw new AIEmailMatchingService.EmailMatchingException(
                    'Could not fetch any emails from provider'
                );
            }

            // AI-powered batch matching
            List<AIEmailMatchingService.MatchResult> matchResults =
                AIEmailMatchingService.matchEmailsBatch(emailDataList, contextRecordId);

            // Create EmailMessage records with AI match data
            AIEmailMessageCreator.EmailImportResult importResult =
                AIEmailMessageCreator.createEmailMessagesWithAI(
                    emailDataList,
                    matchResults,
                    contextRecordId,
                    providerType
                );

            // Build response for UI
            return new Map<String, Object>{
                'success' => true,
                'totalEmails' => emailDataList.size(),
                'successCount' => importResult.successCount,
                'failedCount' => importResult.failedCount,
                'duplicateCount' => importResult.duplicateCount,
                'matchResults' => matchResults,
                'errors' => importResult.errors
            };

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error in AI auto-sync: ' + e.getMessage());

            return new Map<String, Object>{
                'success' => false,
                'error' => e.getMessage(),
                'totalEmails' => messageIds != null ? messageIds.size() : 0,
                'successCount' => 0,
                'failedCount' => messageIds != null ? messageIds.size() : 0
            };
        }
    }

    /**
     * @deprecated This method uses EmailMatchingService which has SOQL-in-loop issues.
     * Consider using AIQuickMatchService.matchBatch() for previewing matches.
     *
     * Preview AI matches for a single email (without creating records)
     * @param messageId - Provider message ID
     * @param contextRecordId - Optional context record
     * @param providerType - Email provider type
     * @return Match result for preview
     */
    @AuraEnabled
    public static AIEmailMatchingService.MatchResult previewAIMatch(
        String messageId,
        Id contextRecordId,
        String providerType
    ) {
        try {
            // Get provider instance
            AIEmailProviderService provider = String.isNotBlank(providerType) ?
                AIEmailProviderFactory.getProvider(providerType) :
                AIEmailProviderFactory.getDefaultProvider();

            // Fetch email data
            Map<String, Object> emailData = provider.getSingleEmail(messageId);

            if (emailData == null) {
                throw new AIEmailMatchingService.EmailMatchingException(
                    'Could not fetch email from provider'
                );
            }

            // Match email
            return AIEmailMatchingService.matchEmail(emailData, contextRecordId);

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error previewing AI match: ' + e.getMessage());
            throw new AuraHandledException('Preview failed: ' + e.getMessage());
        }
    }
    
    /**
     * Get the total count of imported emails for the CURRENT USER
     * Only counts emails imported through this app (manual import, scheduler, or Run Now)
     * Excludes manually created emails or pre-existing emails in the org
     * @return Total count of imported email records for current user
     */
    @AuraEnabled(cacheable=false)
    public static Integer getTotalImportedEmailCount() {
        Integer totalCount = 0;
        Id currentUserId = UserInfo.getUserId();
        
        // Check if using Shared Activities (Tasks) or EmailMessage
        if (AISyncSettingsService.isUseSharedActivities()) {
            // Count Tasks that were imported from email by current user
            // Email_Provider_Message_Id__c is set only for app-imported tasks
            Map<String, Schema.SObjectField> taskFields = Schema.SObjectType.Task.fields.getMap();
            if (taskFields.containsKey('email_provider_message_id__c')) {
                totalCount = [
                    SELECT COUNT()
                    FROM Task
                    WHERE Email_Provider_Message_Id__c != null
                    AND OwnerId = :currentUserId
                ];
            }
        } else {
            // Count EmailMessage records imported through this app for current user
            // For scheduled syncs, emails are created by scheduler runner but linked via Sync_Log__c.User__c
            // For manual imports, emails are created by current user (CreatedById)
            // We need to count both:
            // 1. Emails linked to sync logs where Sync_Log__c.User__c = currentUser (scheduled syncs)
            // 2. Emails where CreatedById = currentUser AND Sync_Log__c = null (manual imports)
            Map<String, Schema.SObjectField> emailFields = Schema.SObjectType.EmailMessage.fields.getMap();
            
            if (emailFields.containsKey('sync_log__c')) {
                // Count emails linked via sync log (scheduled syncs)
                Integer syncLogCount = [
                    SELECT COUNT()
                    FROM EmailMessage
                    WHERE Sync_Log__c != null
                    AND Sync_Log__r.User__c = :currentUserId
                ];
                
                // Count manually imported emails (created by user, no sync log)
                Integer manualCount = 0;
                if (emailFields.containsKey('email_import_date__c')) {
                    manualCount = [
                        SELECT COUNT()
                        FROM EmailMessage
                        WHERE Email_Import_Date__c != null
                        AND Sync_Log__c = null
                        AND CreatedById = :currentUserId
                    ];
                } else {
                    manualCount = [
                        SELECT COUNT()
                        FROM EmailMessage
                        WHERE MessageIdentifier != null
                        AND Sync_Log__c = null
                        AND CreatedById = :currentUserId
                    ];
                }
                
                totalCount = syncLogCount + manualCount;
            } else {
                // Sync_Log__c field not deployed - fall back to CreatedById only
                if (emailFields.containsKey('email_import_date__c')) {
                    totalCount = [
                        SELECT COUNT()
                        FROM EmailMessage
                        WHERE Email_Import_Date__c != null
                        AND CreatedById = :currentUserId
                    ];
                } else {
                    totalCount = [
                        SELECT COUNT()
                        FROM EmailMessage
                        WHERE MessageIdentifier != null
                        AND CreatedById = :currentUserId
                    ];
                }
            }
        }
        
        return totalCount;
    }

}