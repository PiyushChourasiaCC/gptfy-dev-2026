/**
 * AIGmailFetchService - Direct Google API calls using access token
 * 
 * This service bypasses Named Credential OAuth and uses a provided access token
 * for authentication. Used by the workspace-based sync flow where tokens are
 * stored in AI_Workspace_User__c.
 * 
 * Uses direct Named Credentials (no auth header injection):
 * - AI_Google_Gmail_Direct for Gmail API
 * - AI_Google_APIs_Direct for Calendar and Tasks APIs
 * 
 * @author GPTfy
 * @date 2026-01-16
 */
public with sharing class AIGmailFetchService {
    
    // Direct Google API endpoints
    // Note: Requires Remote Site Settings for https://gmail.googleapis.com and https://www.googleapis.com
    private static final String GMAIL_ENDPOINT = 'https://gmail.googleapis.com/gmail/v1';
    private static final String CALENDAR_ENDPOINT = 'https://www.googleapis.com/calendar/v3';
    private static final String TASKS_ENDPOINT = 'https://www.googleapis.com/tasks/v1';
    
    private static final Integer DEFAULT_TIMEOUT = 120000;
    private static final String BATCH_BOUNDARY = 'batch_gmail_boundary';
    private static final Integer MAX_BATCH_SIZE = 20;
    
    // ========================================================================
    // USER METHODS
    // ========================================================================
    
    /**
     * Get user's email address from Gmail API
     * @param accessToken Valid access token
     * @return User's email address
     */
    public static String getUserEmail(String accessToken) {
        if (String.isBlank(accessToken)) {
            throw new GmailFetchException('Access token is required');
        }
        
        try {
            HttpRequest req = new HttpRequest();
            req.setEndpoint(GMAIL_ENDPOINT + '/users/me/profile');
            req.setMethod('GET');
            req.setTimeout(DEFAULT_TIMEOUT);
            req.setHeader('Authorization', 'Bearer ' + accessToken);
            req.setHeader('Content-Type', 'application/json');
            
            Http http = new Http();
            HttpResponse response = http.send(req);
            
            if (response.getStatusCode() == 200) {
                Map<String, Object> profile = (Map<String, Object>) JSON.deserializeUntyped(response.getBody());
                String email = (String) profile.get('emailAddress');
                return String.isNotBlank(email) ? email : '';
            } else {
                throw new GmailFetchException('Failed to get user profile: ' + response.getStatusCode());
            }
        } catch (GmailFetchException e) {
            throw e;
        } catch (Exception e) {
            throw new GmailFetchException('Error fetching user email: ' + e.getMessage());
        }
    }
    
    // ========================================================================
    // EMAIL METHODS
    // ========================================================================
    
    /**
     * Fetch emails from INBOX label
     * @param accessToken Valid access token
     * @param startDate Start of date range
     * @param endDate End of date range
     * @param maxResults Maximum number of emails to return
     * @return List of email data maps
     */
    public static List<Map<String, Object>> fetchInboxEmails(
        String accessToken,
        DateTime startDate,
        DateTime endDate,
        Integer maxResults
    ) {
        return fetchEmailsFromLabel(accessToken, 'INBOX', startDate, endDate, maxResults);
    }
    
    /**
     * Fetch emails from SENT label
     * @param accessToken Valid access token
     * @param startDate Start of date range
     * @param endDate End of date range
     * @param maxResults Maximum number of emails to return
     * @return List of email data maps
     */
    public static List<Map<String, Object>> fetchSentEmails(
        String accessToken,
        DateTime startDate,
        DateTime endDate,
        Integer maxResults
    ) {
        return fetchEmailsFromLabel(accessToken, 'SENT', startDate, endDate, maxResults);
    }
    
    /**
     * Fetch emails from a specific Gmail label with date filter
     * @param accessToken Valid access token
     * @param label Gmail label (INBOX, SENT, etc.)
     * @param startDate Start of date range
     * @param endDate End of date range
     * @param maxResults Maximum number of emails to return
     * @return List of email data maps
     */
    private static List<Map<String, Object>> fetchEmailsFromLabel(
        String accessToken,
        String label,
        DateTime startDate,
        DateTime endDate,
        Integer maxResults
    ) {
        if (String.isBlank(accessToken)) {
            throw new GmailFetchException('Access token is required');
        }
        
        if (maxResults == null || maxResults <= 0) {
            maxResults = 50;
        }
        
        try {
            // Build Gmail query with date filter
            Long startTimestamp = startDate.getTime() / 1000;
            Long endTimestamp = endDate.getTime() / 1000;
            
            String labelQuery = label == 'INBOX' ? 'in:inbox' : (label == 'SENT' ? 'in:sent' : 'label:' + label);
            String dateQuery = 'after:' + startTimestamp + ' before:' + endTimestamp;
            String fullQuery = labelQuery + ' ' + dateQuery;
            
            // Step 1: Get message IDs
            String endpoint = GMAIL_ENDPOINT + '/users/me/messages'
                + '?maxResults=' + maxResults
                + '&q=' + EncodingUtil.urlEncode(fullQuery, 'UTF-8')
                + '&fields=messages(id,threadId),nextPageToken';
            
            HttpRequest req = new HttpRequest();
            req.setEndpoint(endpoint);
            req.setMethod('GET');
            req.setTimeout(DEFAULT_TIMEOUT);
            req.setHeader('Authorization', 'Bearer ' + accessToken);
            req.setHeader('Content-Type', 'application/json');
            
            Http http = new Http();
            HttpResponse response = http.send(req);
            
            if (response.getStatusCode() != 200) {
                System.debug('Gmail fetch error: ' + response.getStatusCode() + ' - ' + response.getBody());
                throw new GmailFetchException('Failed to fetch emails from ' + label + ': ' + response.getStatusCode());
            }
            
            Map<String, Object> listData = (Map<String, Object>) JSON.deserializeUntyped(response.getBody());
            List<Object> messageList = (List<Object>) listData.get('messages');
            
            if (messageList == null || messageList.isEmpty()) {
                return new List<Map<String, Object>>();
            }
            
            // Extract message IDs
            List<String> messageIds = new List<String>();
            for (Object msgObj : messageList) {
                Map<String, Object> msg = (Map<String, Object>) msgObj;
                String messageId = (String) msg.get('id');
                if (String.isNotBlank(messageId)) {
                    messageIds.add(messageId);
                }
            }
            
            // Step 2: Batch fetch message metadata
            return getMessagesBatch(accessToken, messageIds, false);
        } catch (GmailFetchException e) {
            throw e;
        } catch (Exception e) {
            throw new GmailFetchException('Error fetching emails: ' + e.getMessage());
        }
    }
    
    /**
     * Get full email details for multiple message IDs
     * @deprecated Use fetchEmailsWithBody() instead for new implementations
     * @param accessToken Valid access token
     * @param messageIds List of message IDs to fetch
     * @return List of full email data maps
     */
    public static List<Map<String, Object>> getEmailDetailsBatch(
        String accessToken,
        List<String> messageIds
    ) {
        return getMessagesBatch(accessToken, messageIds, true);
    }
    
    // ========================================================================
    // NEW: SINGLE-CALL FETCH WITH BODY (Limit-Aware Continuous Sync)
    // ========================================================================
    
    /**
     * Result wrapper for fetchEmailsWithBody - includes cursor info for pagination
     */
    public class EmailBatchResult {
        public List<Map<String, Object>> emails { get; set; }
        public DateTime lastEmailDate { get; set; }  // Date cursor for next batch
        public Boolean hasMore { get; set; }         // Whether more emails exist
        public String errorMessage { get; set; }     // Error if any (partial success)
        
        public EmailBatchResult() {
            this.emails = new List<Map<String, Object>>();
            this.hasMore = false;
        }
    }
    
    /**
     * Fetch emails from a label WITH FULL BODY in a single API flow.
     * Uses date-based cursor for pagination across queueable chains.
     * 
     * Note: Gmail API requires two steps (list + get), but this method
     * fetches full content immediately using format=full, eliminating
     * the need for a separate batch call for body content.
     * 
     * @param accessToken Valid access token
     * @param label Gmail label ('INBOX' or 'SENT')
     * @param cursorDate Start fetching from this date (exclusive). Use syncWindowStart for first batch.
     * @param endDate End of date range (inclusive)
     * @param batchSize Number of emails to fetch (default 20, max recommended 50)
     * @return EmailBatchResult with emails, cursor, and hasMore flag
     */
    public static EmailBatchResult fetchEmailsWithBody(
        String accessToken,
        String label,
        DateTime cursorDate,
        DateTime endDate,
        Integer batchSize
    ) {
        EmailBatchResult result = new EmailBatchResult();
        
        if (String.isBlank(accessToken)) {
            result.errorMessage = 'Access token is required';
            return result;
        }
        
        if (batchSize == null || batchSize <= 0) {
            batchSize = 20;
        }
        // Cap at 50 to prevent heap issues
        if (batchSize > 50) {
            batchSize = 50;
        }
        
        try {
            // Gmail uses Unix timestamps for date queries
            // Use "after:" (exclusive of the timestamp) for cursor-based pagination
            Long cursorTimestamp = cursorDate.getTime() / 1000;
            Long endTimestamp = endDate.getTime() / 1000;
            
            String labelQuery = label == 'INBOX' ? 'in:inbox' : (label == 'SENT' ? 'in:sent' : 'label:' + label);
            // Gmail "after:" is inclusive of the timestamp, so we add 1 second for exclusive behavior
            String dateQuery = 'after:' + (cursorTimestamp + 1) + ' before:' + endTimestamp;
            String fullQuery = labelQuery + ' ' + dateQuery;
            
            // Request one extra to determine if more exist
            Integer fetchCount = batchSize + 1;
            
            // Step 1: Get message IDs (sorted by date ascending is default for Gmail queries)
            String endpoint = GMAIL_ENDPOINT + '/users/me/messages'
                + '?maxResults=' + fetchCount
                + '&q=' + EncodingUtil.urlEncode(fullQuery, 'UTF-8')
                + '&fields=messages(id,threadId),nextPageToken';
            
            System.debug('Fetching Gmail emails with body from: ' + label + ', cursor: ' + cursorDate);
            
            HttpRequest req = new HttpRequest();
            req.setEndpoint(endpoint);
            req.setMethod('GET');
            req.setTimeout(DEFAULT_TIMEOUT);
            req.setHeader('Authorization', 'Bearer ' + accessToken);
            req.setHeader('Content-Type', 'application/json');
            
            Http http = new Http();
            HttpResponse response = http.send(req);
            
            if (response.getStatusCode() != 200) {
                result.errorMessage = 'Failed to fetch from ' + label + ': ' + response.getStatusCode();
                System.debug('Gmail fetch error: ' + response.getStatusCode() + ' - ' + response.getBody());
                return result;
            }
            
            Map<String, Object> listData = (Map<String, Object>) JSON.deserializeUntyped(response.getBody());
            List<Object> messageList = (List<Object>) listData.get('messages');
            
            if (messageList == null || messageList.isEmpty()) {
                result.hasMore = false;
                return result;
            }
            
            // Check if there are more messages than we need
            if (messageList.size() > batchSize) {
                result.hasMore = true;
                // Only process batchSize messages
                while (messageList.size() > batchSize) {
                    messageList.remove(messageList.size() - 1);
                }
            } else {
                // Check nextPageToken for more
                result.hasMore = listData.containsKey('nextPageToken') && listData.get('nextPageToken') != null;
            }
            
            // Extract message IDs
            List<String> messageIds = new List<String>();
            for (Object msgObj : messageList) {
                Map<String, Object> msg = (Map<String, Object>) msgObj;
                String messageId = (String) msg.get('id');
                if (String.isNotBlank(messageId)) {
                    messageIds.add(messageId);
                }
            }
            
            // Step 2: Batch fetch messages with FULL content (including body)
            // This is still one API call using the batch endpoint
            List<Map<String, Object>> fullMessages = getMessagesBatch(accessToken, messageIds, true);
            
            // Filter out nulls and find the newest date
            DateTime newestDate = cursorDate;
            for (Map<String, Object> msg : fullMessages) {
                if (msg != null) {
                    result.emails.add(msg);
                    
                    // Extract internalDate for cursor (Gmail uses milliseconds since epoch)
                    Object internalDateObj = msg.get('internalDate');
                    if (internalDateObj != null) {
                        try {
                            Long internalDateMs;
                            if (internalDateObj instanceof Long) {
                                internalDateMs = (Long) internalDateObj;
                            } else {
                                internalDateMs = Long.valueOf(String.valueOf(internalDateObj));
                            }
                            DateTime msgDate = DateTime.newInstance(internalDateMs);
                            if (msgDate > newestDate) {
                                newestDate = msgDate;
                            }
                        } catch (Exception e) {
                            // Ignore date parse errors
                        }
                    }
                }
            }
            
            result.lastEmailDate = newestDate;
            System.debug('Fetched ' + result.emails.size() + ' Gmail emails with body, hasMore: ' + result.hasMore);
            
        } catch (Exception e) {
            result.errorMessage = 'Error fetching emails: ' + e.getMessage();
            System.debug(LoggingLevel.ERROR, result.errorMessage);
        }
        
        return result;
    }
    
    /**
     * Batch fetch messages using Gmail batch API
     * @param accessToken Valid access token
     * @param messageIds List of message IDs
     * @param fullFormat Whether to fetch full content (true) or metadata only (false)
     * @return List of message data maps
     */
    private static List<Map<String, Object>> getMessagesBatch(
        String accessToken,
        List<String> messageIds,
        Boolean fullFormat
    ) {
        if (String.isBlank(accessToken) || messageIds == null || messageIds.isEmpty()) {
            return new List<Map<String, Object>>();
        }
        
        List<Map<String, Object>> allMessages = new List<Map<String, Object>>();
        
        // Split into batches
        Integer totalBatches = (Integer) Math.ceil((Decimal) messageIds.size() / MAX_BATCH_SIZE);
        
        for (Integer batchNum = 0; batchNum < totalBatches; batchNum++) {
            Integer startIdx = batchNum * MAX_BATCH_SIZE;
            Integer endIdx = Math.min(startIdx + MAX_BATCH_SIZE, messageIds.size());
            
            List<String> batchIds = new List<String>();
            for (Integer i = startIdx; i < endIdx; i++) {
                batchIds.add(messageIds[i]);
            }
            
            try {
                List<Map<String, Object>> batchMessages = executeBatch(accessToken, batchIds, fullFormat);
                allMessages.addAll(batchMessages);
            } catch (Exception e) {
                System.debug('Batch error: ' + e.getMessage());
                // Add nulls for failed batch
                for (Integer i = startIdx; i < endIdx; i++) {
                    allMessages.add(null);
                }
            }
        }
        
        return allMessages;
    }
    
    /**
     * Execute a single batch request
     */
    private static List<Map<String, Object>> executeBatch(
        String accessToken,
        List<String> messageIds,
        Boolean fullFormat
    ) {
        List<Map<String, Object>> messages = new List<Map<String, Object>>();
        
        // Build batch request body
        List<String> parts = new List<String>();
        for (Integer i = 0; i < messageIds.size(); i++) {
            String path = '/gmail/v1/users/me/messages/' + messageIds[i];
            if (fullFormat) {
                path += '?format=full';
            } else {
                path += '?format=metadata&metadataHeaders=From&metadataHeaders=Subject&metadataHeaders=Date&metadataHeaders=To&metadataHeaders=Cc&fields=id,threadId,labelIds,internalDate,snippet,payload/headers';
            }
            
            String part = '--' + BATCH_BOUNDARY + '\r\n' +
                'Content-Type: application/http\r\n' +
                'Content-ID: <item' + i + '>\r\n\r\n' +
                'GET ' + path + '\r\n';
            
            parts.add(part);
        }
        
        String batchBody = String.join(parts, '\r\n') + '\r\n--' + BATCH_BOUNDARY + '--';
        
        try {
            // Gmail batch endpoint
            String batchEndpoint = GMAIL_ENDPOINT.replace('/gmail/v1', '/batch/gmail/v1');
            
            HttpRequest req = new HttpRequest();
            req.setEndpoint(batchEndpoint);
            req.setMethod('POST');
            req.setTimeout(DEFAULT_TIMEOUT);
            req.setHeader('Authorization', 'Bearer ' + accessToken);
            req.setHeader('Content-Type', 'multipart/mixed; boundary=' + BATCH_BOUNDARY);
            req.setBody(batchBody);
            
            Http http = new Http();
            HttpResponse response = http.send(req);
            
            if (response.getStatusCode() == 200) {
                messages = parseBatchResponse(response.getBody());
            } else {
                System.debug('Batch request failed: ' + response.getStatusCode());
            }
        } catch (Exception e) {
            System.debug('Batch request error: ' + e.getMessage());
        }
        
        return messages;
    }
    
    /**
     * Parse multipart batch response
     */
    private static List<Map<String, Object>> parseBatchResponse(String responseBody) {
        List<Map<String, Object>> messages = new List<Map<String, Object>>();
        
        if (String.isBlank(responseBody)) {
            return messages;
        }
        
        // Find boundary
        Integer firstBoundary = responseBody.indexOf('--batch');
        if (firstBoundary == -1) {
            return messages;
        }
        
        Integer boundaryEnd = responseBody.indexOf('\r\n', firstBoundary);
        if (boundaryEnd == -1) {
            boundaryEnd = responseBody.indexOf('\n', firstBoundary);
        }
        if (boundaryEnd == -1) {
            return messages;
        }
        
        String boundary = responseBody.substring(firstBoundary, boundaryEnd);
        
        // Parse each part
        Integer searchStart = 0;
        while (true) {
            Integer partStart = responseBody.indexOf(boundary, searchStart);
            if (partStart == -1) {
                break;
            }
            
            Integer partEnd = responseBody.indexOf(boundary, partStart + boundary.length());
            if (partEnd == -1) {
                partEnd = responseBody.length();
            }
            
            String part = responseBody.substring(partStart + boundary.length(), partEnd);
            searchStart = partEnd;
            
            if (String.isBlank(part) || part.trim() == '--') {
                continue;
            }
            
            // Check for HTTP errors
            if (part.contains('HTTP/1.1 4') || part.contains('HTTP/1.1 5')) {
                continue;
            }
            
            // Find JSON
            Integer jsonStart = part.indexOf('{"id"');
            if (jsonStart == -1) {
                Integer altStart = part.indexOf('{');
                if (altStart >= 0 && part.indexOf('"id"', altStart) > altStart) {
                    jsonStart = altStart;
                }
            }
            
            if (jsonStart >= 0) {
                String jsonCandidate = part.substring(jsonStart);
                Integer braceDepth = 0;
                Integer jsonEnd = -1;
                
                for (Integer i = 0; i < jsonCandidate.length(); i++) {
                    String ch = jsonCandidate.substring(i, i + 1);
                    if (ch == '{') {
                        braceDepth++;
                    } else if (ch == '}') {
                        braceDepth--;
                        if (braceDepth == 0) {
                            jsonEnd = i;
                            break;
                        }
                    }
                }
                
                if (jsonEnd > 0) {
                    String jsonBody = jsonCandidate.substring(0, jsonEnd + 1);
                    try {
                        Map<String, Object> message = (Map<String, Object>) JSON.deserializeUntyped(jsonBody);
                        if (message.containsKey('id')) {
                            messages.add(message);
                        }
                    } catch (Exception e) {
                        System.debug('JSON parse error: ' + e.getMessage());
                    }
                }
            }
        }
        
        return messages;
    }
    
    // ========================================================================
    // CALENDAR METHODS
    // ========================================================================
    
    /**
     * Fetch calendar events within a date range
     * @param accessToken Valid access token
     * @param startDate Start of date range
     * @param endDate End of date range
     * @param maxResults Maximum number of events to return
     * @return List of calendar event data maps
     */
    public static List<Map<String, Object>> fetchCalendarEvents(
        String accessToken,
        DateTime startDate,
        DateTime endDate,
        Integer maxResults
    ) {
        if (String.isBlank(accessToken)) {
            throw new GmailFetchException('Access token is required');
        }
        
        if (maxResults == null || maxResults <= 0) {
            maxResults = 50;
        }
        
        try {
            // Format dates for Google Calendar API (RFC 3339)
            String timeMin = startDate.formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'');
            String timeMax = endDate.formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'');
            
            String endpoint = CALENDAR_ENDPOINT + '/calendars/primary/events'
                + '?timeMin=' + EncodingUtil.urlEncode(timeMin, 'UTF-8')
                + '&timeMax=' + EncodingUtil.urlEncode(timeMax, 'UTF-8')
                + '&maxResults=' + maxResults
                + '&singleEvents=true'
                + '&orderBy=startTime';
            
            HttpRequest req = new HttpRequest();
            req.setEndpoint(endpoint);
            req.setMethod('GET');
            req.setTimeout(DEFAULT_TIMEOUT);
            req.setHeader('Authorization', 'Bearer ' + accessToken);
            req.setHeader('Content-Type', 'application/json');
            
            Http http = new Http();
            HttpResponse response = http.send(req);
            
            if (response.getStatusCode() == 200) {
                Map<String, Object> data = (Map<String, Object>) JSON.deserializeUntyped(response.getBody());
                List<Object> items = (List<Object>) data.get('items');
                
                List<Map<String, Object>> events = new List<Map<String, Object>>();
                if (items != null) {
                    for (Object item : items) {
                        events.add((Map<String, Object>) item);
                    }
                }
                return events;
            } else {
                System.debug('Calendar fetch error: ' + response.getStatusCode() + ' - ' + response.getBody());
                throw new GmailFetchException('Failed to fetch calendar events: ' + response.getStatusCode());
            }
        } catch (GmailFetchException e) {
            throw e;
        } catch (Exception e) {
            throw new GmailFetchException('Error fetching calendar events: ' + e.getMessage());
        }
    }
    
    // ========================================================================
    // TASK METHODS (Google Tasks API)
    // ========================================================================
    
    /**
     * Fetch task lists from Google Tasks
     * @param accessToken Valid access token
     * @return List of task list data maps
     */
    public static List<Map<String, Object>> fetchTaskLists(String accessToken) {
        if (String.isBlank(accessToken)) {
            throw new GmailFetchException('Access token is required');
        }
        
        try {
            HttpRequest req = new HttpRequest();
            req.setEndpoint(TASKS_ENDPOINT + '/users/@me/lists');
            req.setMethod('GET');
            req.setTimeout(DEFAULT_TIMEOUT);
            req.setHeader('Authorization', 'Bearer ' + accessToken);
            req.setHeader('Content-Type', 'application/json');
            
            Http http = new Http();
            HttpResponse response = http.send(req);
            
            if (response.getStatusCode() == 200) {
                Map<String, Object> data = (Map<String, Object>) JSON.deserializeUntyped(response.getBody());
                List<Object> items = (List<Object>) data.get('items');
                
                List<Map<String, Object>> taskLists = new List<Map<String, Object>>();
                if (items != null) {
                    for (Object item : items) {
                        taskLists.add((Map<String, Object>) item);
                    }
                }
                return taskLists;
            } else {
                throw new GmailFetchException('Failed to fetch task lists: ' + response.getStatusCode());
            }
        } catch (GmailFetchException e) {
            throw e;
        } catch (Exception e) {
            throw new GmailFetchException('Error fetching task lists: ' + e.getMessage());
        }
    }
    
    /**
     * Fetch tasks from all task lists
     * @param accessToken Valid access token
     * @param maxResults Maximum number of tasks to return
     * @param includeCompleted Whether to include completed tasks
     * @return List of task data maps
     */
    public static List<Map<String, Object>> fetchTasks(
        String accessToken,
        Integer maxResults,
        Boolean includeCompleted
    ) {
        if (String.isBlank(accessToken)) {
            throw new GmailFetchException('Access token is required');
        }
        
        if (maxResults == null || maxResults <= 0) {
            maxResults = 50;
        }
        
        List<Map<String, Object>> allTasks = new List<Map<String, Object>>();
        
        try {
            // Get all task lists first
            List<Map<String, Object>> taskLists = fetchTaskLists(accessToken);
            
            if (taskLists.isEmpty()) {
                return allTasks;
            }
            
            // Distribute max results across lists
            Integer tasksPerList = Math.max(maxResults / taskLists.size(), 10);
            
            for (Map<String, Object> taskList : taskLists) {
                String listId = (String) taskList.get('id');
                String listTitle = (String) taskList.get('title');
                
                try {
                    List<Map<String, Object>> listTasks = fetchTasksFromList(
                        accessToken, listId, listTitle, tasksPerList, includeCompleted
                    );
                    allTasks.addAll(listTasks);
                    
                    if (allTasks.size() >= maxResults) {
                        break;
                    }
                } catch (Exception e) {
                    System.debug('Error fetching tasks from list ' + listTitle + ': ' + e.getMessage());
                    // Continue with other lists
                }
            }
            
            // Trim to max results
            if (allTasks.size() > maxResults) {
                List<Map<String, Object>> trimmed = new List<Map<String, Object>>();
                for (Integer i = 0; i < maxResults; i++) {
                    trimmed.add(allTasks[i]);
                }
                return trimmed;
            }
            
            return allTasks;
        } catch (Exception e) {
            throw new GmailFetchException('Error fetching tasks: ' + e.getMessage());
        }
    }
    
    /**
     * Fetch tasks from a specific task list
     * @param accessToken Valid access token
     * @param listId Task list ID
     * @param listTitle Task list title
     * @param maxResults Maximum number of tasks to return
     * @param includeCompleted Whether to include completed tasks
     * @return List of task data maps
     */
    private static List<Map<String, Object>> fetchTasksFromList(
        String accessToken,
        String listId,
        String listTitle,
        Integer maxResults,
        Boolean includeCompleted
    ) {
        List<Map<String, Object>> tasks = new List<Map<String, Object>>();
        
        try {
            String endpoint = TASKS_ENDPOINT + '/lists/' + EncodingUtil.urlEncode(listId, 'UTF-8') + '/tasks'
                + '?maxResults=' + maxResults
                + '&showCompleted=' + (includeCompleted ? 'true' : 'false');
            
            HttpRequest req = new HttpRequest();
            req.setEndpoint(endpoint);
            req.setMethod('GET');
            req.setTimeout(DEFAULT_TIMEOUT);
            req.setHeader('Authorization', 'Bearer ' + accessToken);
            req.setHeader('Content-Type', 'application/json');
            
            Http http = new Http();
            HttpResponse response = http.send(req);
            
            if (response.getStatusCode() == 200) {
                Map<String, Object> data = (Map<String, Object>) JSON.deserializeUntyped(response.getBody());
                List<Object> items = (List<Object>) data.get('items');
                
                if (items != null) {
                    for (Object item : items) {
                        Map<String, Object> task = (Map<String, Object>) item;
                        // Add list info
                        task.put('listId', listId);
                        task.put('listTitle', listTitle);
                        tasks.add(task);
                    }
                }
            } else {
                System.debug('Tasks API error for list ' + listId + ': ' + response.getStatusCode());
            }
        } catch (Exception e) {
            System.debug('Error fetching tasks from list: ' + e.getMessage());
        }
        
        return tasks;
    }
    
    /**
     * Custom exception for Gmail fetch errors
     */
    public class GmailFetchException extends Exception {}
}