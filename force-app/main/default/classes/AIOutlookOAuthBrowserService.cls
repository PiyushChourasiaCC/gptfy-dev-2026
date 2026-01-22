/**
 * @description Service class for Microsoft Outlook OAuth using Authorization Code Flow
 * This flow works with MFA-enabled accounts and uses browser-based authentication
 * 
 * SECURITY: Uses Custom Setting (AI_Workspace_OAuth__c) for credential storage.
 * Custom Settings provide:
 * - Hierarchy-based access (org, profile, user level)
 * - Protected visibility (only accessible via Apex)
 * - No SOQL needed for access
 * - Cacheable for performance
 * 
 * Flow:
 * 1. User clicks "Connect Outlook" button in LWC/VF
 * 2. Browser redirects to Microsoft login page
 * 3. User authenticates (with MFA if enabled)
 * 4. Microsoft redirects back to Salesforce callback
 * 5. Apex exchanges authorization code for tokens
 * 6. Refresh token stored for future use
 * 
 * SETUP REQUIRED:
 * 1. Go to Setup > Custom Settings > AI Workspace OAuth > Manage
 * 2. Click "New" to create org-level defaults
 * 3. Fill in ALL fields:
 *    - Microsoft Client Id: Your Azure App Client ID
 *    - Microsoft Client Secret: Your Azure App Client Secret
 *    - Microsoft Auth Endpoint: Authorization URL
 *    - Microsoft Token Endpoint: Token URL
 *    - Microsoft Scope: OAuth scopes (e.g., Mail.Read, User.Read, offline_access)
 * 
 * @author GPTfy
 * @date 2026-01-15
 */
public with sharing class AIOutlookOAuthBrowserService {
    
    // Microsoft Graph API base URL (fixed, well-known endpoint)
    private static final String GRAPH_API_ENDPOINT = 'https://graph.microsoft.com';
    
    // Cache for settings (to avoid repeated getInstance calls)
    private static AI_Workspace_OAuth__c cachedSettings;
    
    // Callback URL - This needs to be registered in Azure AD
    // Format: https://YOUR_DOMAIN.my.salesforce.com/apex/OutlookOAuth
    private static String REDIRECT_URI {
        get {
            String baseUrl = URL.getOrgDomainUrl().toExternalForm();
            return baseUrl + '/apex/OutlookOAuth';
        }
    }
    
    /**
     * @description Gets the OAuth settings from Custom Setting
     * Uses hierarchy to allow org, profile, or user-level overrides
     * 
     * @return AI_Workspace_OAuth__c The settings instance
     */
    @TestVisible
    private static AI_Workspace_OAuth__c getSettings() {
        if (cachedSettings == null) {
            cachedSettings = AI_Workspace_OAuth__c.getInstance();
        }
        return cachedSettings;
    }
    
    /**
     * @description Clears the settings cache (useful for testing)
     */
    @TestVisible
    private static void clearSettingsCache() {
        cachedSettings = null;
    }
    
    /**
     * @description Gets the Client ID from Custom Setting
     * @return String The Microsoft Client ID
     */
    private static String getClientId() {
        AI_Workspace_OAuth__c settings = getSettings();
        if (settings == null || String.isBlank(settings.Microsoft_Client_Id__c)) {
            return null;
        }
        return settings.Microsoft_Client_Id__c;
    }
    
    /**
     * @description Gets the Client Secret from Custom Setting
     * @return String The Microsoft Client Secret
     */
    private static String getClientSecret() {
        AI_Workspace_OAuth__c settings = getSettings();
        if (settings == null || String.isBlank(settings.Microsoft_Client_Secret__c)) {
            return null;
        }
        return settings.Microsoft_Client_Secret__c;
    }
    
    /**
     * @description Gets the OAuth scope from Custom Setting
     * @return String The OAuth scope, or null if not configured
     */
    private static String getScope() {
        AI_Workspace_OAuth__c settings = getSettings();
        if (settings == null || String.isBlank(settings.Microsoft_Scope__c)) {
            return null;
        }
        return settings.Microsoft_Scope__c;
    }
    
    /**
     * @description Gets the Auth Endpoint from Custom Setting
     * @return String The authorization endpoint URL, or null if not configured
     */
    private static String getAuthEndpoint() {
        AI_Workspace_OAuth__c settings = getSettings();
        if (settings == null || String.isBlank(settings.Microsoft_Auth_Endpoint__c)) {
            return null;
        }
        return settings.Microsoft_Auth_Endpoint__c;
    }
    
    /**
     * @description Gets the Token Endpoint from Custom Setting
     * @return String The token endpoint URL, or null if not configured
     */
    private static String getTokenEndpoint() {
        AI_Workspace_OAuth__c settings = getSettings();
        if (settings == null || String.isBlank(settings.Microsoft_Token_Endpoint__c)) {
            return null;
        }
        return settings.Microsoft_Token_Endpoint__c;
    }
    
    /**
     * @description Gets the Graph API Endpoint (hardcoded as it's a fixed Microsoft URL)
     * @return String The Graph API base URL
     */
    private static String getGraphEndpoint() {
        return GRAPH_API_ENDPOINT;
    }
    
    /**
     * @description Validates that all required OAuth settings are configured
     * @throws AuraHandledException if any required setting is missing
     */
    private static void validateSettings() {
        List<String> missingFields = new List<String>();
        
        if (String.isBlank(getClientId())) {
            missingFields.add('Microsoft Client Id');
        }
        if (String.isBlank(getClientSecret())) {
            missingFields.add('Microsoft Client Secret');
        }
        if (String.isBlank(getAuthEndpoint())) {
            missingFields.add('Microsoft Auth Endpoint');
        }
        if (String.isBlank(getTokenEndpoint())) {
            missingFields.add('Microsoft Token Endpoint');
        }
        if (String.isBlank(getScope())) {
            missingFields.add('Microsoft Scope');
        }
        
        if (!missingFields.isEmpty()) {
            throw new AuraHandledException(
                'Missing OAuth configuration: ' + String.join(missingFields, ', ') + 
                '. Please go to Setup > Custom Settings > AI Workspace OAuth > Manage and configure all fields.'
            );
        }
    }
    
    /**
     * @description Generates the OAuth authorization URL for browser redirect
     * This URL should be used to redirect the user's browser to Microsoft login
     * 
     * All configuration values are retrieved from Custom Setting AI_Workspace_OAuth__c.
     * 
     * @param state Optional state parameter for CSRF protection (use user ID or random string)
     * @return String The complete authorization URL
     * 
     * @example
     * String authUrl = AIOutlookOAuthBrowserService.getAuthorizationUrl(UserInfo.getUserId());
     * // Redirect browser to authUrl
     */
    @AuraEnabled
    public static String getAuthorizationUrl(String state) {
        // Validate all settings are configured
        validateSettings();
        
        if (String.isBlank(state)) {
            state = String.valueOf(Crypto.getRandomLong());
        }
        
        // Get credential values from Custom Setting
        String clientId = getClientId();
        String scope = getScope();
        String authEndpoint = getAuthEndpoint();
        
        String authUrl = authEndpoint +
            '?client_id=' + EncodingUtil.urlEncode(clientId, 'UTF-8') +
            '&response_type=code' +
            '&redirect_uri=' + EncodingUtil.urlEncode(REDIRECT_URI, 'UTF-8') +
            '&response_mode=query' +
            '&scope=' + EncodingUtil.urlEncode(scope, 'UTF-8') +
            '&state=' + EncodingUtil.urlEncode(state, 'UTF-8') +
            '&prompt=select_account';
        
        return authUrl;
    }
    
    /**
     * @description Exchanges authorization code for access and refresh tokens
     * This is called from the VF callback page after Microsoft redirects back
     * 
     * @param authorizationCode The code received from Microsoft OAuth callback
     * @return TokenResult containing tokens and status
     */
    @AuraEnabled
    public static TokenResult exchangeCodeForTokens(String authorizationCode) {
        TokenResult result = new TokenResult();
        
        try {
            if (String.isBlank(authorizationCode)) {
                result.isSuccess = false;
                result.errorMessage = 'Authorization code is required.';
                return result;
            }
            
            // Validate all settings are configured
            validateSettings();
            
            String clientId = getClientId();
            String clientSecret = getClientSecret();
            String tokenEndpoint = getTokenEndpoint();
            
            // Prepare HTTP request
            HttpRequest req = new HttpRequest();
            req.setEndpoint(tokenEndpoint);
            req.setMethod('POST');
            req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
            
            // Build request body
            String requestBody = 
                'client_id=' + EncodingUtil.urlEncode(clientId, 'UTF-8') +
                '&client_secret=' + EncodingUtil.urlEncode(clientSecret, 'UTF-8') +
                '&code=' + EncodingUtil.urlEncode(authorizationCode, 'UTF-8') +
                '&redirect_uri=' + EncodingUtil.urlEncode(REDIRECT_URI, 'UTF-8') +
                '&grant_type=authorization_code';
            
            req.setBody(requestBody);
            req.setTimeout(120000);
            
            // Make callout
            Http http = new Http();
            HttpResponse res = http.send(req);
            
            if (res.getStatusCode() == 200) {
                Map<String, Object> responseMap = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
                
                result.isSuccess = true;
                result.accessToken = (String) responseMap.get('access_token');
                result.refreshToken = (String) responseMap.get('refresh_token');
                result.expiresIn = (Integer) responseMap.get('expires_in');
                result.tokenType = (String) responseMap.get('token_type');
                result.scope = (String) responseMap.get('scope');
                
                System.debug('Access Token received successfully');
                
            } else {
                result.isSuccess = false;
                result.errorMessage = parseErrorResponse(res);
                System.debug('Token exchange failed: ' + res.getBody());
            }
            
        } catch (Exception e) {
            result.isSuccess = false;
            result.errorMessage = 'Error exchanging code for tokens: ' + e.getMessage();
            System.debug(LoggingLevel.ERROR, 'Exception: ' + e.getMessage() + '\n' + e.getStackTraceString());
        }
        
        return result;
    }
    
    /**
     * @description Refreshes access token using refresh token
     * 
     * @param refreshToken The refresh token obtained from initial authentication
     * @return TokenResult containing new access token
     */
    @AuraEnabled
    public static TokenResult refreshAccessToken(String refreshToken) {
        TokenResult result = new TokenResult();
        
        try {
            if (String.isBlank(refreshToken)) {
                result.isSuccess = false;
                result.errorMessage = 'Refresh token is required.';
                return result;
            }
            
            // Validate all settings are configured
            validateSettings();
            
            String clientId = getClientId();
            String clientSecret = getClientSecret();
            String tokenEndpoint = getTokenEndpoint();
            
            // Prepare HTTP request
            HttpRequest req = new HttpRequest();
            req.setEndpoint(tokenEndpoint);
            req.setMethod('POST');
            req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
            
            // Build request body
            String requestBody = 
                'client_id=' + EncodingUtil.urlEncode(clientId, 'UTF-8') +
                '&client_secret=' + EncodingUtil.urlEncode(clientSecret, 'UTF-8') +
                '&refresh_token=' + EncodingUtil.urlEncode(refreshToken, 'UTF-8') +
                '&grant_type=refresh_token';
            
            req.setBody(requestBody);
            req.setTimeout(120000);
            
            Http http = new Http();
            HttpResponse res = http.send(req);
            
            if (res.getStatusCode() == 200) {
                Map<String, Object> responseMap = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
                
                result.isSuccess = true;
                result.accessToken = (String) responseMap.get('access_token');
                result.refreshToken = (String) responseMap.get('refresh_token');
                result.expiresIn = (Integer) responseMap.get('expires_in');
                result.tokenType = (String) responseMap.get('token_type');
                
            } else {
                result.isSuccess = false;
                result.errorMessage = parseErrorResponse(res);
            }
            
        } catch (Exception e) {
            result.isSuccess = false;
            result.errorMessage = 'Error refreshing token: ' + e.getMessage();
            System.debug(LoggingLevel.ERROR, 'Exception: ' + e.getMessage());
        }
        
        return result;
    }
    
    /**
     * @description Gets user profile from Microsoft Graph using access token
     * 
     * @param accessToken Valid access token
     * @return GraphResult containing user profile data
     */
    @AuraEnabled
    public static GraphResult getUserProfile(String accessToken) {
        GraphResult result = new GraphResult();
        
        try {
            if (String.isBlank(accessToken)) {
                result.isSuccess = false;
                result.errorMessage = 'Access token is required.';
                return result;
            }
            
            HttpRequest req = new HttpRequest();
            req.setEndpoint(getGraphEndpoint() + '/v1.0/me');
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
        }
        
        return result;
    }
    
    /**
     * @description Gets user's emails from Microsoft Graph
     * 
     * @param accessToken Valid access token
     * @param maxResults Maximum number of emails to retrieve
     * @return GraphResult containing emails
     */
    @AuraEnabled
    public static GraphResult getUserEmails(String accessToken, Integer maxResults) {
        GraphResult result = new GraphResult();
        
        try {
            if (String.isBlank(accessToken)) {
                result.isSuccess = false;
                result.errorMessage = 'Access token is required.';
                return result;
            }
            
            Integer top = maxResults != null ? maxResults : 10;
            String endpoint = getGraphEndpoint() + '/v1.0/me/messages?$top=' + top + '&$orderby=receivedDateTime desc';
            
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
        }
        
        return result;
    }
    
    /**
     * @description Parses error response from Microsoft OAuth
     */
    private static String parseErrorResponse(HttpResponse res) {
        String errorMessage = 'Request failed with status: ' + res.getStatusCode();
        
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
                errorMessage = 'The authorization code has expired or is invalid. Please try connecting again.';
            } else if (error == 'invalid_client') {
                errorMessage = 'Invalid OAuth client configuration. Please verify the AI Workspace OAuth settings.';
            }
            
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Could not parse error: ' + e.getMessage());
        }
        
        return errorMessage;
    }
    
    /**
     * @description Wrapper class for token result
     */
    public class TokenResult {
        @AuraEnabled public Boolean isSuccess { get; set; }
        @AuraEnabled public String accessToken { get; set; }
        @AuraEnabled public String refreshToken { get; set; }
        @AuraEnabled public Integer expiresIn { get; set; }
        @AuraEnabled public String tokenType { get; set; }
        @AuraEnabled public String scope { get; set; }
        @AuraEnabled public String errorMessage { get; set; }
        
        public TokenResult() {
            this.isSuccess = false;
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
        }
    }
}
