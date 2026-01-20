/**
 * Microsoft Graph API provider implementation
 * Handles email retrieval from Microsoft Exchange/Outlook via Graph API
 *
 * PERFORMANCE: Microsoft Graph supports $select to fetch only needed fields
 * in a single request, unlike Gmail which requires batch requests.
 * List view excludes body content for faster loading.
 */
public with sharing class AIMicrosoftGraphProvider extends AIEmailProviderService {

    private static final Integer DEFAULT_TIMEOUT = 120000;

    // Use NamedCredentialService for namespace-safe Named Credential access
    private static String getGraphApiEndpoint() {
        return AINamedCredentialService.getMicrosoftGraphEndpoint();
    }

    public override EmailProviderResponse getEmails(EmailProviderRequest request) {
        try {
            Long startTime = System.currentTimeMillis();

            HttpResponse response = AIExchangeEmailService.getMessages(
                request.recordLimit,
                request.offset,
                request.filterCriteria,
                request.searchTerm,
                request.folder // Pass folder (inbox, sentitems, etc.)
            );

            if (response.getStatusCode() == 200) {
                Map<String, Object> parsedResponse =
                    AIExchangeEmailService.parseEmailResponse(response.getBody());

                // Convert List<Object> to List<Map<String, Object>>
                List<Object> emailObjects = (List<Object>) parsedResponse.get('value');
                List<Map<String, Object>> emails = new List<Map<String, Object>>();

                if (emailObjects != null) {
                    for (Object emailObj : emailObjects) {
                        emails.add((Map<String, Object>) emailObj);
                    }
                }

                Long endTime = System.currentTimeMillis();
                System.debug('Outlook: Total fetch time = ' + (endTime - startTime) + 'ms for ' + emails.size() + ' emails');

                EmailProviderResponse providerResponse = new EmailProviderResponse();
                providerResponse.emails = emails;
                providerResponse.totalCount = (Integer) parsedResponse.get('totalCount');
                providerResponse.hasMore = (Boolean) parsedResponse.get('hasMore');

                return providerResponse;
            } else {
                throw new EmailProviderException(
                    'Graph API returned status: ' + response.getStatusCode()
                );
            }
        } catch (Exception e) {
            throw new EmailProviderException('Microsoft Graph error: ' + e.getMessage());
        }
    }

    public override Map<String, Object> getSingleEmail(String messageId) {
        try {
            HttpResponse response = AIExchangeEmailService.getSingleMessage(messageId);

            if (response.getStatusCode() == 200) {
                return (Map<String, Object>) JSON.deserializeUntyped(response.getBody());
            } else {
                throw new EmailProviderException(
                    'Graph API returned status: ' + response.getStatusCode()
                );
            }
        } catch (Exception e) {
            throw new EmailProviderException('Microsoft Graph error: ' + e.getMessage());
        }
    }

    public override ProviderType getProviderType() {
        return ProviderType.MICROSOFT_GRAPH;
    }

    public override Boolean isAuthenticated() {
        // Simple ping test - try to get 1 message
        try {
            HttpRequest req = new HttpRequest();
            req.setEndpoint(getGraphApiEndpoint() + '/v1.0/me/messages?$top=1');
            req.setMethod('GET');
            req.setTimeout(DEFAULT_TIMEOUT);

            Http http = new Http();
            HttpResponse response = http.send(req);

            return response.getStatusCode() == 200;
        } catch (Exception e) {
            return false;
        }
    }

    public override String getUserEmail() {
        try {
            HttpRequest req = new HttpRequest();
            req.setEndpoint(getGraphApiEndpoint() + '/v1.0/me');
            req.setMethod('GET');
            req.setTimeout(DEFAULT_TIMEOUT);

            Http http = new Http();
            HttpResponse response = http.send(req);

            if (response.getStatusCode() == 200) {
                Map<String, Object> userInfo =
                    (Map<String, Object>) JSON.deserializeUntyped(response.getBody());

                // Try userPrincipalName first, fallback to mail
                String email = (String) userInfo.get('userPrincipalName');
                if (String.isBlank(email)) {
                    email = (String) userInfo.get('mail');
                }

                return String.isNotBlank(email) ? email : '';
            }

            return '';
        } catch (Exception e) {
            System.debug('Error fetching user email: ' + e.getMessage());
            return '';
        }
    }

    /**
     * Batch fetch multiple emails using Graph API $batch endpoint.
     * Microsoft Graph supports up to 20 requests per batch.
     * This reduces callouts from N to ceil(N/20).
     */
    public override List<Map<String, Object>> getEmailsBatch(List<String> messageIds) {
        List<Map<String, Object>> results = new List<Map<String, Object>>();

        if (messageIds == null || messageIds.isEmpty()) {
            return results;
        }

        // Graph API batch limit is 20 requests per batch
        Integer batchSize = 20;
        Integer totalBatches = (Integer) Math.ceil((Decimal) messageIds.size() / batchSize);

        for (Integer batchNum = 0; batchNum < totalBatches; batchNum++) {
            Integer startIdx = batchNum * batchSize;
            Integer endIdx = Math.min(startIdx + batchSize, messageIds.size());

            // Build batch request
            List<Map<String, Object>> requests = new List<Map<String, Object>>();
            for (Integer i = startIdx; i < endIdx; i++) {
                requests.add(new Map<String, Object>{
                    'id' => String.valueOf(i),
                    'method' => 'GET',
                    'url' => '/me/messages/' + messageIds[i]
                });
            }

            Map<String, Object> batchBody = new Map<String, Object>{
                'requests' => requests
            };

            try {
                HttpRequest req = new HttpRequest();
                req.setEndpoint(getGraphApiEndpoint() + '/v1.0/$batch');
                req.setMethod('POST');
                req.setTimeout(DEFAULT_TIMEOUT);
                req.setHeader('Content-Type', 'application/json');
                req.setBody(JSON.serialize(batchBody));

                Http http = new Http();
                HttpResponse response = http.send(req);

                if (response.getStatusCode() == 200) {
                    Map<String, Object> batchResponse =
                        (Map<String, Object>) JSON.deserializeUntyped(response.getBody());
                    List<Object> responses = (List<Object>) batchResponse.get('responses');

                    // Create a map of id -> response body for ordering
                    Map<String, Map<String, Object>> responseMap = new Map<String, Map<String, Object>>();
                    for (Object respObj : responses) {
                        Map<String, Object> resp = (Map<String, Object>) respObj;
                        String respId = (String) resp.get('id');
                        Integer status = (Integer) resp.get('status');
                        if (status == 200) {
                            responseMap.put(respId, (Map<String, Object>) resp.get('body'));
                        }
                    }

                    // Add results in original order
                    for (Integer i = startIdx; i < endIdx; i++) {
                        String respId = String.valueOf(i);
                        if (responseMap.containsKey(respId)) {
                            results.add(responseMap.get(respId));
                        } else {
                            results.add(null);
                        }
                    }
                } else {
                    // Batch failed, add nulls for this batch
                    for (Integer i = startIdx; i < endIdx; i++) {
                        results.add(null);
                    }
                    System.debug('Batch request failed: ' + response.getStatusCode());
                }
            } catch (Exception e) {
                // Batch failed, add nulls for this batch
                for (Integer i = startIdx; i < endIdx; i++) {
                    results.add(null);
                }
                System.debug('Batch request error: ' + e.getMessage());
            }
        }

        return results;
    }
}