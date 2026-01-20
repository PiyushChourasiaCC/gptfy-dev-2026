/**
 * @description Standalone service class for Microsoft Outlook OAuth authentication (Research)
 * Handles authentication using Resource Owner Password Credentials (ROPC) flow
 * and manages refresh tokens without database dependencies
 * 
 * IMPORTANT NOTES:
 * - This is a research/standalone implementation
 * - ROPC flow has limitations (deprecated by Microsoft):
 *   * Not recommended for production
 *   * Doesn't work with MFA-enabled accounts
 *   * Doesn't work with federated accounts
 * - For production, use Authorization Code Flow with browser-based authentication
 * 
 * @author GPTfy
 * @date 2026-01-15
 */
public with sharing class AIOutlookAuthResearchService {
    
    // Microsoft Graph API Configuration
    private static final String GRAPH_API_BASE = 'https://graph.microsoft.com';
    // Use /organizations endpoint for ROPC flow (not /common)
    private static final String TOKEN_ENDPOINT = 'https://login.microsoftonline.com/organizations/oauth2/v2.0/token';
    private static final String GRANT_TYPE_PASSWORD = 'password';
    private static final String GRANT_TYPE_REFRESH = 'refresh_token';
    private static final String SCOPE = 'https://graph.microsoft.com/.default offline_access';
    
    // OAuth Credentials
    private static final String CLIENT_ID = '2db5a07b-f3ad-48b0-ab8d-de47b13f17f1';
    private static final String CLIENT_SECRET = 'Oe78Q~zoeiRIqxZlQinCSlCpfgsF9mhkVxITRatA';
    
    /**
     * @description Authenticates user with Microsoft using email and password
     * Returns both access token and refresh token
     * 
     * @param email User's Outlook email address
     * @param password User's Outlook password
     * @return AuthResult containing tokens and status
     * 
     * @example
     * AIOutlookAuthResearchService.AuthResult result = 
     *     AIOutlookAuthResearchService.authenticate('user@example.com', 'password123');
     * if (result.isSuccess) {
     *     System.debug('Access Token: ' + result.accessToken);
     *     System.debug('Refresh Token: ' + result.refreshToken);
     * }
     */
    public static AuthResult authenticate(String email, String password) {
        AuthResult result = new AuthResult();
        
        try {
            // Validate input parameters
            if (String.isBlank(email) || String.isBlank(password)) {
                result.isSuccess = false;
                result.errorMessage = 'Email and password are required.';
                return result;
            }
            
            // Prepare HTTP request for token endpoint
            HttpRequest req = new HttpRequest();
            req.setEndpoint(TOKEN_ENDPOINT);
            req.setMethod('POST');
            req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
            
            // Build request body
            String requestBody = 
                'client_id=' + EncodingUtil.urlEncode(CLIENT_ID, 'UTF-8') +
                '&client_secret=' + EncodingUtil.urlEncode(CLIENT_SECRET, 'UTF-8') +
                '&scope=' + EncodingUtil.urlEncode(SCOPE, 'UTF-8') +
                '&username=' + EncodingUtil.urlEncode(email, 'UTF-8') +
                '&password=' + EncodingUtil.urlEncode(password, 'UTF-8') +
                '&grant_type=' + GRANT_TYPE_PASSWORD;
            
            req.setBody(requestBody);
            req.setTimeout(120000); // 120 seconds
            
            // Make callout
            Http http = new Http();
            HttpResponse res = http.send(req);
            
            // Parse response
            if (res.getStatusCode() == 200) {
                Map<String, Object> responseMap = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
                
                result.isSuccess = true;
                result.accessToken = (String) responseMap.get('access_token');
                result.refreshToken = (String) responseMap.get('refresh_token');
                result.expiresIn = (Integer) responseMap.get('expires_in');
                result.tokenType = (String) responseMap.get('token_type');
                result.errorMessage = null;
                
                if (String.isBlank(result.refreshToken)) {
                    result.errorMessage = 'Warning: No refresh token received. Ensure offline_access scope is granted.';
                }
            } else {
                // Handle error response
                result.isSuccess = false;
                result.errorMessage = parseErrorResponse(res);
            }
            
        } catch (CalloutException e) {
            result.isSuccess = false;
            result.errorMessage = 'Network error during authentication: ' + e.getMessage();
            System.debug(LoggingLevel.ERROR, 'Callout exception: ' + e.getMessage());
        } catch (Exception e) {
            result.isSuccess = false;
            result.errorMessage = 'Unexpected error: ' + e.getMessage();
            System.debug(LoggingLevel.ERROR, 'Exception: ' + e.getMessage() + '\n' + e.getStackTraceString());
        }
        
        return result;
    }
    
    /**
     * @description Generates new access token using refresh token
     * 
     * @param refreshToken The refresh token obtained from initial authentication
     * @return AuthResult containing new access token
     * 
     * @example
     * String storedRefreshToken = 'previous_refresh_token';
     * AIOutlookAuthResearchService.AuthResult result = 
     *     AIOutlookAuthResearchService.refreshAccessToken(storedRefreshToken);
     * if (result.isSuccess) {
     *     System.debug('New Access Token: ' + result.accessToken);
     * }
     */
    public static AuthResult refreshAccessToken(String refreshToken) {
        AuthResult result = new AuthResult();
        
        try {
            // Validate input
            if (String.isBlank(refreshToken)) {
                result.isSuccess = false;
                result.errorMessage = 'Refresh token is required.';
                return result;
            }
            
            // Prepare HTTP request for token refresh
            HttpRequest req = new HttpRequest();
            req.setEndpoint(TOKEN_ENDPOINT);
            req.setMethod('POST');
            req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
            
            // Build request body
            String requestBody = 
                'client_id=' + EncodingUtil.urlEncode(CLIENT_ID, 'UTF-8') +
                '&client_secret=' + EncodingUtil.urlEncode(CLIENT_SECRET, 'UTF-8') +
                '&refresh_token=' + EncodingUtil.urlEncode(refreshToken, 'UTF-8') +
                '&grant_type=' + GRANT_TYPE_REFRESH;
            
            req.setBody(requestBody);
            req.setTimeout(120000); // 120 seconds
            
            // Make callout
            Http http = new Http();
            HttpResponse res = http.send(req);
            
            // Parse response
            if (res.getStatusCode() == 200) {
                Map<String, Object> responseMap = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
                
                result.isSuccess = true;
                result.accessToken = (String) responseMap.get('access_token');
                result.refreshToken = (String) responseMap.get('refresh_token'); // May receive new refresh token
                result.expiresIn = (Integer) responseMap.get('expires_in');
                result.tokenType = (String) responseMap.get('token_type');
                result.errorMessage = null;
            } else {
                // Handle error response
                result.isSuccess = false;
                result.errorMessage = parseErrorResponse(res);
            }
            
        } catch (CalloutException e) {
            result.isSuccess = false;
            result.errorMessage = 'Network error during token refresh: ' + e.getMessage();
            System.debug(LoggingLevel.ERROR, 'Callout exception: ' + e.getMessage());
        } catch (Exception e) {
            result.isSuccess = false;
            result.errorMessage = 'Unexpected error: ' + e.getMessage();
            System.debug(LoggingLevel.ERROR, 'Exception: ' + e.getMessage() + '\n' + e.getStackTraceString());
        }
        
        return result;
    }
    
    /**
     * @description Makes a sample Microsoft Graph API call to get user profile
     * Demonstrates how to use the access token
     * 
     * @param accessToken Valid access token
     * @return GraphResult containing API response
     * 
     * @example
     * String accessToken = 'your_access_token';
     * AIOutlookAuthResearchService.GraphResult result = 
     *     AIOutlookAuthResearchService.getUserProfile(accessToken);
     * if (result.isSuccess) {
     *     System.debug('User Data: ' + result.responseBody);
     * }
     */
    public static GraphResult getUserProfile(String accessToken) {
        GraphResult result = new GraphResult();
        
        try {
            if (String.isBlank(accessToken)) {
                result.isSuccess = false;
                result.errorMessage = 'Access token is required.';
                return result;
            }
            
            HttpRequest req = new HttpRequest();
            req.setEndpoint(GRAPH_API_BASE + '/v1.0/me');
            req.setMethod('GET');
            req.setHeader('Authorization', 'Bearer ' + accessToken);
            req.setHeader('Content-Type', 'application/json');
            req.setTimeout(60000);
            
            Http http = new Http();
            HttpResponse res = http.send(req);
            
            result.statusCode = res.getStatusCode();
            result.responseBody = res.getBody();
            result.isSuccess = (res.getStatusCode() == 200);
            
            if (!result.isSuccess) {
                result.errorMessage = 'API call failed with status: ' + res.getStatusCode();
            }
            
        } catch (Exception e) {
            result.isSuccess = false;
            result.errorMessage = 'Error calling Graph API: ' + e.getMessage();
            System.debug(LoggingLevel.ERROR, 'Exception: ' + e.getMessage());
        }
        
        return result;
    }
    
    /**
     * @description Makes a sample call to get user's emails
     * 
     * @param accessToken Valid access token
     * @param maxResults Maximum number of emails to retrieve (default: 10)
     * @return GraphResult containing emails
     */
    public static GraphResult getUserEmails(String accessToken, Integer maxResults) {
        GraphResult result = new GraphResult();
        
        try {
            if (String.isBlank(accessToken)) {
                result.isSuccess = false;
                result.errorMessage = 'Access token is required.';
                return result;
            }
            
            Integer top = maxResults != null ? maxResults : 10;
            String endpoint = GRAPH_API_BASE + '/v1.0/me/messages?$top=' + top + '&$orderby=receivedDateTime desc';
            
            HttpRequest req = new HttpRequest();
            req.setEndpoint(endpoint);
            req.setMethod('GET');
            req.setHeader('Authorization', 'Bearer ' + accessToken);
            req.setHeader('Content-Type', 'application/json');
            req.setTimeout(60000);
            
            Http http = new Http();
            HttpResponse res = http.send(req);
            
            result.statusCode = res.getStatusCode();
            result.responseBody = res.getBody();
            result.isSuccess = (res.getStatusCode() == 200);
            
            if (!result.isSuccess) {
                result.errorMessage = 'API call failed with status: ' + res.getStatusCode();
            }
            
        } catch (Exception e) {
            result.isSuccess = false;
            result.errorMessage = 'Error calling Graph API: ' + e.getMessage();
            System.debug(LoggingLevel.ERROR, 'Exception: ' + e.getMessage());
        }
        
        return result;
    }
    
    /**
     * @description Parses error response from Microsoft OAuth endpoint
     * 
     * @param res HTTP response
     * @return User-friendly error message
     */
    private static String parseErrorResponse(HttpResponse res) {
        String errorMessage = 'Authentication failed. Status: ' + res.getStatusCode();
        
        try {
            Map<String, Object> errorMap = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
            String error = (String) errorMap.get('error');
            String errorDescription = (String) errorMap.get('error_description');
            
            if (String.isNotBlank(errorDescription)) {
                errorMessage = errorDescription;
            } else if (String.isNotBlank(error)) {
                errorMessage = error;
            }
            
            // Provide user-friendly messages for common errors
            if (error == 'invalid_grant') {
                errorMessage = 'Invalid credentials. Please check your email and password. Note: MFA-enabled accounts cannot use this authentication method.';
            } else if (error == 'invalid_client') {
                errorMessage = 'Invalid OAuth client configuration.';
            } else if (error == 'unauthorized_client') {
                errorMessage = 'This authentication method (ROPC) is not enabled for this Azure application. Enable it in Azure AD or use browser-based authentication.';
            } else if (error == 'invalid_request') {
                errorMessage = 'Invalid request. ' + (String.isNotBlank(errorDescription) ? errorDescription : '');
            }
            
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Could not parse error response: ' + e.getMessage());
            System.debug(LoggingLevel.WARN, 'Raw response: ' + res.getBody());
        }
        
        return errorMessage;
    }
    
    /**
     * @description Wrapper class for authentication result
     */
    public class AuthResult {
        @AuraEnabled public Boolean isSuccess { get; set; }
        @AuraEnabled public String accessToken { get; set; }
        @AuraEnabled public String refreshToken { get; set; }
        @AuraEnabled public Integer expiresIn { get; set; }
        @AuraEnabled public String tokenType { get; set; }
        @AuraEnabled public String errorMessage { get; set; }
        
        public AuthResult() {
            this.isSuccess = false;
            this.accessToken = null;
            this.refreshToken = null;
            this.expiresIn = null;
            this.tokenType = null;
            this.errorMessage = null;
        }
    }
    
    /**
     * @description Wrapper class for Graph API result
     */
    public class GraphResult {
        @AuraEnabled public Boolean isSuccess { get; set; }
        @AuraEnabled public Integer statusCode { get; set; }
        @AuraEnabled public String responseBody { get; set; }
        @AuraEnabled public String errorMessage { get; set; }
        
        public GraphResult() {
            this.isSuccess = false;
            this.statusCode = null;
            this.responseBody = null;
            this.errorMessage = null;
        }
    }
}