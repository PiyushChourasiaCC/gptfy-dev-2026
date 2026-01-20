public with sharing class AIEmailMessageCreator {

    public class EmailImportResult {
        @AuraEnabled public Integer successCount { get; set; }
        @AuraEnabled public Integer failedCount { get; set; }
        @AuraEnabled public Integer duplicateCount { get; set; }
        @AuraEnabled public List<String> errors { get; set; }
        @AuraEnabled public List<Id> emailMessageIds { get; set; } // Track created records

        public EmailImportResult() {
            this.successCount = 0;
            this.failedCount = 0;
            this.duplicateCount = 0;
            this.errors = new List<String>();
            this.emailMessageIds = new List<Id>();
        }
    }
    
    /**
     * Creates EmailMessage records from Graph API email data
     */
    public static EmailImportResult createEmailMessages(
        List<Map<String, Object>> emailDataList,
        Id parentId,
        String providerType
    ) {
        EmailImportResult result = new EmailImportResult();
        
        // Check CRUD permissions
        if (!Schema.sObjectType.EmailMessage.isCreateable()) {
            result.errors.add('Insufficient permissions to create EmailMessage records');
            result.failedCount = emailDataList.size();
            return result;
        }

        List<EmailMessage> emailsToInsert = new List<EmailMessage>();
        Map<Integer, Id> emailIndexToParentId = new Map<Integer, Id>();

        // Bulk Deduplication: Collect Message IDs
        Set<String> messageIds = new Set<String>();
        for (Map<String, Object> emailData : emailDataList) {
            String msgId = (String) emailData.get('internetMessageId');
            if (String.isNotBlank(msgId)) {
                messageIds.add(msgId);
            }
        }

        // Bulk Deduplication: Query existing
        Set<String> existingMessageIds = new Set<String>();
        if (!messageIds.isEmpty()) {
            for (EmailMessage em : [
                SELECT MessageIdentifier
                FROM EmailMessage
                WHERE MessageIdentifier IN :messageIds
                WITH USER_MODE
            ]) {
                existingMessageIds.add(em.MessageIdentifier);
            }
        }

        for (Integer i = 0; i < emailDataList.size(); i++) {
            Map<String, Object> emailData = emailDataList[i];
            try {
                String msgId = (String) emailData.get('internetMessageId');
                
                // Deduplication check
                if (String.isBlank(msgId) || !existingMessageIds.contains(msgId)) {
                    // For direct import, we use the provided parentId
                    // If parent is Contact/Lead, we'll handle it via EmailMessageRelation later
                    // If parent is Case/Account/Opp, we set it on EmailMessage
                    EmailMessage em = mapGraphDataToEmailMessage(emailData, parentId, providerType, null);
                    emailsToInsert.add(em);
                    
                    // Track if we need to create a relation for this specific email
                    // (Only if parentId is Contact or Lead)
                    if (parentId != null) {
                        String parentType = String.valueOf(parentId.getSObjectType());
                        if (parentType == 'Contact' || parentType == 'Lead') {
                            emailIndexToParentId.put(emailsToInsert.size() - 1, parentId);
                        }
                    }
                } else {
                    result.errors.add('Duplicate email: ' + (String) emailData.get('subject'));
                    result.duplicateCount++;
                }
            } catch (Exception e) {
                result.errors.add('Error processing email: ' + e.getMessage());
                result.failedCount++;
            }
        }

        // Bulk insert EmailMessages
        if (!emailsToInsert.isEmpty()) {
            insertEmailMessagesWithRelations(emailsToInsert, emailIndexToParentId, result);
        }

        return result;
    }

    /**
     * Creates EmailMessage records with AI-powered matching
     */
    public static EmailImportResult createEmailMessagesWithAI(
        List<Map<String, Object>> emailDataList,
        List<AIEmailMatchingService.MatchResult> matchResults,
        Id contextRecordId,
        String providerType
    ) {
        return createEmailMessagesWithMatchesGeneric(emailDataList, matchResults, contextRecordId, providerType, null, null);
    }

    /**
     * Creates EmailMessage records with Quick Match results
     */
    public static EmailImportResult createEmailMessagesWithMatches(
        List<Map<String, Object>> emailDataList,
        List<AIQuickMatchService.MatchResult> matchResults,
        Id contextRecordId,
        String providerType
    ) {
        return createEmailMessagesWithMatchesGeneric(emailDataList, matchResults, contextRecordId, providerType, null, null);
    }

    /**
     * Creates EmailMessage records with match results and provider email for direction detection
     * Use this overload when you have the provider's email (for auto-sync)
     */
    public static EmailImportResult createEmailMessagesWithMatches(
        List<Map<String, Object>> emailDataList,
        List<AIQuickMatchService.MatchResult> matchResults,
        Id contextRecordId,
        String providerType,
        String userEmail
    ) {
        return createEmailMessagesWithMatchesGeneric(emailDataList, matchResults, contextRecordId, providerType, userEmail, null);
    }
    
    /**
     * Creates EmailMessage records with match results, provider email, and sync log reference
     * Use this overload for scheduled syncs where records need to be linked to the sync log
     * for proper owner tracking (since EmailMessage.CreatedById cannot be set)
     */
    public static EmailImportResult createEmailMessagesWithMatches(
        List<Map<String, Object>> emailDataList,
        List<AIQuickMatchService.MatchResult> matchResults,
        Id contextRecordId,
        String providerType,
        String userEmail,
        Id syncLogId
    ) {
        return createEmailMessagesWithMatchesGeneric(emailDataList, matchResults, contextRecordId, providerType, userEmail, syncLogId);
    }

    /**
     * Generic method to handle both AI and Quick Match results
     * IMPROVED: Now creates EmailMessageRelation for ALL matched Contacts, not just first
     * @param userEmail Provider email address for detecting sent vs received emails (optional - falls back to UserInfo.getUserEmail())
     * @param syncLogId Sync log ID to link emails to (for scheduled syncs - tracks actual owner via sync log)
     */
    private static EmailImportResult createEmailMessagesWithMatchesGeneric(
        List<Map<String, Object>> emailDataList,
        List<Object> matchResults, // Can be AIQuickMatchService.MatchResult or AIEmailMatchingService.MatchResult
        Id contextRecordId,
        String providerType,
        String userEmail,
        Id syncLogId
    ) {
        EmailImportResult result = new EmailImportResult();

        // Validate inputs
        if (emailDataList == null || matchResults == null || emailDataList.size() != matchResults.size()) {
            result.errors.add('Invalid input data or size mismatch');
            result.failedCount = emailDataList != null ? emailDataList.size() : 0;
            return result;
        }

        List<EmailMessage> emailsToInsert = new List<EmailMessage>();
        Map<Integer, List<Id>> emailIndexToRelationIds = new Map<Integer, List<Id>>(); // Map email index to ALL Contact/Lead IDs

        // Bulk Deduplication Prep
        Set<String> messageIds = new Set<String>();
        for (Map<String, Object> emailData : emailDataList) {
            String msgId = (String) emailData.get('internetMessageId');
            if (String.isNotBlank(msgId)) {
                messageIds.add(msgId);
            }
        }

        Set<String> existingMessageIds = new Set<String>();
        if (!messageIds.isEmpty()) {
            for (EmailMessage em : [
                SELECT MessageIdentifier
                FROM EmailMessage
                WHERE MessageIdentifier IN :messageIds
                WITH USER_MODE
            ]) {
                existingMessageIds.add(em.MessageIdentifier);
            }
        }

        for (Integer i = 0; i < emailDataList.size(); i++) {
            Map<String, Object> emailData = emailDataList[i];
            Object matchObj = matchResults[i];

            // Extract match data dynamically
            Id contactId = null;
            List<Id> contactIds = new List<Id>(); // ALL matched contacts
            Id leadId = null;
            Id accountId = null;
            Id opportunityId = null;
            Id caseId = null;
            Integer confidence = 0;
            Boolean isUrgent = false;
            List<String> matches = new List<String>();

            if (matchObj instanceof AIQuickMatchService.MatchResult) {
                AIQuickMatchService.MatchResult m = (AIQuickMatchService.MatchResult) matchObj;
                contactId = m.contactId;
                contactIds = m.contactIds != null ? m.contactIds : new List<Id>();
                leadId = m.leadId;
                accountId = m.accountId;
                opportunityId = m.opportunityId;
                caseId = m.caseId;
                confidence = m.confidence;
                matches = m.matchDetails;
            } else if (matchObj instanceof AIEmailMatchingService.MatchResult) {
                AIEmailMatchingService.MatchResult m = (AIEmailMatchingService.MatchResult) matchObj;
                contactId = m.contactId;
                // EmailMatchingService doesn't have contactIds yet, use single contactId
                if (m.contactId != null) {
                    contactIds.add(m.contactId);
                }
                leadId = m.leadId;
                accountId = m.accountId;
                opportunityId = m.opportunityId;
                caseId = m.caseId;
                confidence = m.overallConfidence;
                isUrgent = m.isUrgent;
                matches = m.matches;
            }

            try {
                // Determine RelatedToId (What) - Account, Opportunity, or Case
                // Priority: Opportunity > Account (Case uses ParentId instead)
                Id relatedToId = null;
                if (opportunityId != null) relatedToId = opportunityId;
                else if (accountId != null) relatedToId = accountId;

                // Determine ParentId - Only for Case
                Id parentId = caseId;

                String msgId = (String) emailData.get('internetMessageId');

                if (String.isBlank(msgId) || !existingMessageIds.contains(msgId)) {
                    EmailMessage em = mapGraphDataToEmailMessage(emailData, parentId, providerType, userEmail);

                    // Set RelatedToId (What) - Account or Opportunity
                    if (relatedToId != null) {
                        em.RelatedToId = relatedToId;
                    }

                    // Set AI fields
                    if (confidence > 0) {
                        setAIMatchFields(em, confidence, isUrgent, matches);
                    }
                    
                    // Link to sync log if provided (for scheduled syncs)
                    // This allows tracking the actual owner via Sync_Log__c.User__c
                    // since EmailMessage.CreatedById cannot be set programmatically
                    if (syncLogId != null) {
                        Map<String, Schema.SObjectField> fieldMap = Schema.SObjectType.EmailMessage.fields.getMap();
                        if (fieldMap.containsKey('Sync_Log__c') && fieldMap.get('Sync_Log__c').getDescribe().isCreateable()) {
                            em.put('Sync_Log__c', syncLogId);
                        }
                    }

                    emailsToInsert.add(em);

                    // Track ALL relations (Contacts AND Lead)
                    List<Id> relationIds = new List<Id>();
                    if (!contactIds.isEmpty()) {
                        relationIds.addAll(contactIds);
                    } else if (contactId != null) {
                        relationIds.add(contactId);
                    }
                    if (leadId != null) {
                        relationIds.add(leadId);
                    }

                    if (!relationIds.isEmpty()) {
                        emailIndexToRelationIds.put(emailsToInsert.size() - 1, relationIds);
                    }
                } else {
                    result.duplicateCount++;
                }
            } catch (Exception e) {
                result.errors.add('Error processing email: ' + e.getMessage());
                result.failedCount++;
            }
        }

        // Insert EmailMessages and Relations (now handles multiple relations per email)
        if (!emailsToInsert.isEmpty()) {
            insertEmailMessagesWithMultipleRelations(emailsToInsert, emailIndexToRelationIds, result);
        }

        return result;
    }

    /**
     * Helper to insert EmailMessages and create corresponding EmailMessageRelations
     */
    private static void insertEmailMessagesWithRelations(
        List<EmailMessage> emails, 
        Map<Integer, Id> emailIndexToRelationId, 
        EmailImportResult result
    ) {
        // 1. Insert EmailMessages
        Database.SaveResult[] results = Database.insert(emails, false);
        
        List<EmailMessageRelation> relationsToInsert = new List<EmailMessageRelation>();
        
        for (Integer i = 0; i < results.size(); i++) {
            if (results[i].isSuccess()) {
                result.successCount++;
                result.emailMessageIds.add(results[i].getId());
                
                // 2. Prepare Relation if needed
                if (emailIndexToRelationId.containsKey(i)) {
                    Id relationId = emailIndexToRelationId.get(i);

                    EmailMessageRelation emr = new EmailMessageRelation();
                    emr.EmailMessageId = results[i].getId();
                    emr.RelationId = relationId;
                    // Use 'OtherAddress' as RelationType - this is the safest option for linking
                    // Contacts/Leads as participants without requiring exact email address matching.
                    // This ensures the email appears in the Contact/Lead's activity timeline.
                    emr.RelationType = 'OtherAddress';

                    relationsToInsert.add(emr);
                }
            } else {
                result.failedCount++;
                for (Database.Error err : results[i].getErrors()) {
                    result.errors.add(emails[i].Subject + ': ' + err.getMessage());
                }
            }
        }
        
        // 3. Insert Relations
        if (!relationsToInsert.isEmpty()) {
            Database.SaveResult[] relResults = Database.insert(relationsToInsert, false);
            for (Database.SaveResult sr : relResults) {
                if (!sr.isSuccess()) {
                    for (Database.Error err : sr.getErrors()) {
                        System.debug(LoggingLevel.ERROR, 'Error creating EmailMessageRelation: ' + err.getMessage());
                        // We don't fail the whole import for this, just log
                    }
                }
            }
        }
    }

    /**
     * Helper to insert EmailMessages and create MULTIPLE EmailMessageRelations per email
     * This allows associating an email with multiple Contacts (Who) while also having
     * Account/Opportunity on RelatedToId (What)
     */
    private static void insertEmailMessagesWithMultipleRelations(
        List<EmailMessage> emails,
        Map<Integer, List<Id>> emailIndexToRelationIds,
        EmailImportResult result
    ) {
        // 1. Insert EmailMessages
        Database.SaveResult[] results = Database.insert(emails, false);

        List<EmailMessageRelation> relationsToInsert = new List<EmailMessageRelation>();

        for (Integer i = 0; i < results.size(); i++) {
            if (results[i].isSuccess()) {
                result.successCount++;
                result.emailMessageIds.add(results[i].getId());

                // 2. Prepare Relations for ALL matched Contacts/Leads
                if (emailIndexToRelationIds.containsKey(i)) {
                    List<Id> relationIds = emailIndexToRelationIds.get(i);
                    EmailMessage em = emails[i];
                    Id emailMessageId = results[i].getId();

                    for (Id relationId : relationIds) {
                        EmailMessageRelation emr = new EmailMessageRelation();
                        emr.EmailMessageId = emailMessageId;
                        emr.RelationId = relationId;
                        // Use 'OtherAddress' as RelationType - this is the safest option for linking
                        // Contacts/Leads as participants without requiring exact email address matching.
                        // This ensures the email appears in the Contact/Lead's activity timeline.
                        emr.RelationType = 'OtherAddress';

                        relationsToInsert.add(emr);
                    }
                }
            } else {
                result.failedCount++;
                for (Database.Error err : results[i].getErrors()) {
                    result.errors.add(emails[i].Subject + ': ' + err.getMessage());
                }
            }
        }

        // 3. Insert Relations
        if (!relationsToInsert.isEmpty()) {
            Database.SaveResult[] relResults = Database.insert(relationsToInsert, false);
            for (Database.SaveResult sr : relResults) {
                if (!sr.isSuccess()) {
                    for (Database.Error err : sr.getErrors()) {
                        System.debug(LoggingLevel.ERROR, 'Error creating EmailMessageRelation: ' + err.getMessage());
                        // We don't fail the whole import for this, just log
                    }
                }
            }
        }
    }

    /**
     * Maps Graph API email data to EmailMessage sObject
     * @param userEmail Provider email address for detecting sent vs received emails (optional - falls back to UserInfo.getUserEmail())
     */
    private static EmailMessage mapGraphDataToEmailMessage(
        Map<String, Object> emailData,
        Id parentId,
        String providerType,
        String userEmail
    ) {
        EmailMessage em = new EmailMessage();
        
        // Basic fields
        em.Subject = (String) emailData.get('subject');
        
        // Body content
        Map<String, Object> body = (Map<String, Object>) emailData.get('body');
        if (body != null) {
            String contentType = (String) body.get('contentType');
            String content = (String) body.get('content');

            if (contentType == 'html') {
                em.HtmlBody = AIExchangeEmailHelper.truncateField(AIExchangeEmailHelper.cleanHtml(content), 32000);
                em.TextBody = AIExchangeEmailHelper.truncateField(AIExchangeEmailHelper.stripHtmlAdvanced(content), 32000);
            } else {
                em.TextBody = AIExchangeEmailHelper.truncateField(content, 32000);
                em.HtmlBody = AIExchangeEmailHelper.truncateField('<pre>' + content + '</pre>', 32000);
            }
        }
        
        // From address
        Map<String, Object> fromObj = (Map<String, Object>) emailData.get('from');
        if (fromObj != null) {
            Map<String, Object> fromAddress = (Map<String, Object>) fromObj.get('emailAddress');
            em.FromAddress = (String) fromAddress.get('address');
            em.FromName = (String) fromAddress.get('name');
        }
        
        // Recipients
        em.ToAddress = buildRecipientString((List<Object>) emailData.get('toRecipients'), 4000);
        em.CcAddress = buildRecipientString((List<Object>) emailData.get('ccRecipients'), 4000);
        em.BccAddress = buildRecipientString((List<Object>) emailData.get('bccRecipients'), 4000);
        
        // Dates and status
        em.MessageDate = AIExchangeEmailHelper.parseDateTime((String) emailData.get('receivedDateTime'));
        em.MessageIdentifier = (String) emailData.get('internetMessageId');

        // Determine email direction: sent vs received
        // If FromAddress matches user's email (provider email or SF user email), it's a sent email
        Boolean isSentEmail = isSentByUser(em.FromAddress, userEmail);
        em.Incoming = !isSentEmail;
        em.Status = '3'; // Status 3 = "Sent" for outgoing, "Received" for incoming (same value, different meaning based on Incoming flag)
        
        // Parent relationship
        setParentRelationship(em, parentId);
        
        // Custom fields
        setCustomFields(em, emailData, providerType);
        
        return em;
    }
    
    /**
     * Sets the parent relationship based on object type
     */
    private static void setParentRelationship(EmailMessage em, Id parentId) {
        if (parentId == null) return;
        
        String parentObjectType = String.valueOf(parentId.getSObjectType());
        
        if (parentObjectType == 'Case') {
            em.ParentId = parentId;
        } else if (parentObjectType == 'Account' || parentObjectType == 'Opportunity') {
            em.RelatedToId = parentId;
        }
        // Note: We do NOT set ParentId/RelatedToId for Contact/Lead here.
        // That is handled via EmailMessageRelation.
    }
    
    /**
     * Sets custom fields if they exist in the org AND user has FLS access
     * This ensures we don't fail silently when fields exist but user lacks permissions
     */
    private static void setCustomFields(EmailMessage em, Map<String, Object> emailData, String providerType) {
        Map<String, Schema.SObjectField> fieldMap = Schema.SObjectType.EmailMessage.fields.getMap();

        // Check field exists AND is createable (FLS check)
        if (isFieldCreateable(fieldMap, 'Email_Provider_Message_Id__c')) {
            em.put('Email_Provider_Message_Id__c', emailData.get('id'));
        }
        if (isFieldCreateable(fieldMap, 'Email_Provider_Conversation_Id__c')) {
            em.put('Email_Provider_Conversation_Id__c', emailData.get('conversationId'));
        }
        if (isFieldCreateable(fieldMap, 'Email_Provider_Type__c')) {
            String pType = String.isNotBlank(providerType) ? providerType : 'MICROSOFT_GRAPH';
            em.put('Email_Provider_Type__c', pType);
        }
        if (isFieldCreateable(fieldMap, 'Email_Import_Date__c')) {
            em.put('Email_Import_Date__c', System.now());
        }
        if (isFieldCreateable(fieldMap, 'Email_Importance__c')) {
            em.put('Email_Importance__c', emailData.get('importance'));
        }
    }

    private static void setAIMatchFields(EmailMessage em, Integer confidence, Boolean isUrgent, List<String> matches) {
        Map<String, Schema.SObjectField> fieldMap = Schema.SObjectType.EmailMessage.fields.getMap();

        // Check field exists AND is createable (FLS check)
        if (isFieldCreateable(fieldMap, 'AI_Match_Confidence__c')) {
            em.put('AI_Match_Confidence__c', confidence);
        }
        if (isFieldCreateable(fieldMap, 'AI_Match_Details__c')) {
            String details = String.join(matches, '\n');
            em.put('AI_Match_Details__c', details);
        }
        if (isFieldCreateable(fieldMap, 'Is_Urgent__c')) {
            em.put('Is_Urgent__c', isUrgent);
        }
        if (isFieldCreateable(fieldMap, 'Imported_From_Email__c')) {
            em.put('Imported_From_Email__c', true);
        }
    }

    /**
     * Helper method to check if a field exists AND user has create access (FLS)
     * @param fieldMap The field map from Schema.SObjectType
     * @param fieldName The API name of the field to check
     * @return true if field exists and is createable, false otherwise
     */
    private static Boolean isFieldCreateable(Map<String, Schema.SObjectField> fieldMap, String fieldName) {
        if (!fieldMap.containsKey(fieldName)) {
            return false;
        }
        Schema.DescribeFieldResult fieldDescribe = fieldMap.get(fieldName).getDescribe();
        return fieldDescribe.isCreateable();
    }
    
    private static String buildRecipientString(List<Object> recipients, Integer maxLength) {
        if (recipients == null || recipients.isEmpty()) return null;

        List<String> addresses = new List<String>();
        for (Object recipientObj : recipients) {
            Map<String, Object> recipient = (Map<String, Object>) recipientObj;
            Map<String, Object> emailAddress = (Map<String, Object>) recipient.get('emailAddress');
            addresses.add((String) emailAddress.get('address'));
        }

        String result = String.join(addresses, ';');
        return AIExchangeEmailHelper.truncateField(result, maxLength);
    }

    /**
     * Determines if an email was sent by the specified user
     * Used to set the Incoming flag correctly (false for sent, true for received)
     * @param fromAddress The email's From address
     * @param userEmail The user's email from provider (e.g., Outlook email). Falls back to SF user email if null.
     */
    private static Boolean isSentByUser(String fromAddress, String userEmail) {
        if (String.isBlank(fromAddress)) {
            return false;
        }

        // Use provided email or fall back to SF user email
        String emailToCompare = String.isNotBlank(userEmail) ? userEmail : UserInfo.getUserEmail();
        if (String.isBlank(emailToCompare)) {
            return false;
        }

        return fromAddress.equalsIgnoreCase(emailToCompare);
    }
}