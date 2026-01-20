/**
 * @description Service class for Gmail OAuth using Authorization Code Flow
 * This flow works with MFA-enabled accounts and uses browser-based authentication
 * 
 * Flow:
 * 1. User clicks "Connect Gmail" button in LWC/VF
 * 2. Browser redirects to Google login page
 * 3. User authenticates (with MFA if enabled)
 * 4. Google redirects back to Salesforce callback
 * 5. Apex exchanges authorization code for tokens
 * 6. Refresh token stored for future use
 * 
 * @author GPTfy
 * @date 2026-01-16
 */
public with sharing class AIGmailOAuthBrowserService {
    
    // Google API Configuration
    private static final String GMAIL_API_BASE = 'https://gmail.googleapis.com';
    private static final String AUTH_ENDPOINT = 'https://accounts.google.com/o/oauth2/v2/auth';
    private static final String TOKEN_ENDPOINT = 'https://accounts.google.com/o/oauth2/token';
    private static final String SCOPE = 'openid email profile https://www.googleapis.com/auth/gmail.readonly https://www.googleapis.com/auth/calendar.readonly https://www.googleapis.com/auth/tasks.readonly';
    
    // OAuth Credentials - These should be configured in Google Cloud Console
    // TODO: Update these with your actual Google OAuth credentials
    private static final String CLIENT_ID = '370879883518-bs7cubqftja8pt0ujt6p81b0ojgb45o8.apps.googleusercontent.com';
    private static final String CLIENT_SECRET = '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';
    
    // Callback URL - This needs to be registered in Google Cloud Console
    // Format: https://YOUR_DOMAIN.my.salesforce.com/apex/GmailOAuth
    private static String REDIRECT_URI {
        get {
            String baseUrl = URL.getOrgDomainUrl().toExternalForm();
            return baseUrl + '/apex/GmailOAuth';
        }
    }
    
    /**
     * @description Generates the OAuth authorization URL for browser redirect
     * This URL should be used to redirect the user's browser to Google login
     * 
     * @param state Optional state parameter for CSRF protection (use user ID or random string)
     * @return String The complete authorization URL
     * 
     * @example
     * String authUrl = AIGmailOAuthBrowserService.getAuthorizationUrl(UserInfo.getUserId());
     * // Redirect browser to authUrl
     */
    @AuraEnabled
    public static String getAuthorizationUrl(String state) {
        if (String.isBlank(state)) {
            state = String.valueOf(Crypto.getRandomLong());
        }
        
        String authUrl = AUTH_ENDPOINT +
            '?client_id=' + EncodingUtil.urlEncode(CLIENT_ID, 'UTF-8') +
            '&response_type=code' +
            '&redirect_uri=' + EncodingUtil.urlEncode(REDIRECT_URI, 'UTF-8') +
            '&scope=' + EncodingUtil.urlEncode(SCOPE, 'UTF-8') +
            '&state=' + EncodingUtil.urlEncode(state, 'UTF-8') +
            '&access_type=offline' +
            '&prompt=consent';
        
        return authUrl;
    }
    
    /**
     * @description Exchanges authorization code for access and refresh tokens
     * This is called from the VF callback page after Google redirects back
     * 
     * @param authorizationCode The code received from Google OAuth callback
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
            
            // Prepare HTTP request
            HttpRequest req = new HttpRequest();
            req.setEndpoint(TOKEN_ENDPOINT);
            req.setMethod('POST');
            req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
            
            // Build request body
            String requestBody = 
                'client_id=' + EncodingUtil.urlEncode(CLIENT_ID, 'UTF-8') +
                '&client_secret=' + EncodingUtil.urlEncode(CLIENT_SECRET, 'UTF-8') +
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
                
                System.debug('Access Token received: ' + result.accessToken.substring(0, Math.min(50, result.accessToken.length())) + '...');
                if (String.isNotBlank(result.refreshToken)) {
                    System.debug('Refresh Token received: ' + result.refreshToken.substring(0, Math.min(50, result.refreshToken.length())) + '...');
                }
                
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
            
            HttpRequest req = new HttpRequest();
            req.setEndpoint(TOKEN_ENDPOINT);
            req.setMethod('POST');
            req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
            
            String requestBody = 
                'client_id=' + EncodingUtil.urlEncode(CLIENT_ID, 'UTF-8') +
                '&client_secret=' + EncodingUtil.urlEncode(CLIENT_SECRET, 'UTF-8') +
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
     * @description Gets user profile from Google using access token
     * 
     * @param accessToken Valid access token
     * @return ApiResult containing user profile data
     */
    @AuraEnabled
    public static ApiResult getUserProfile(String accessToken) {
        ApiResult result = new ApiResult();
        
        try {
            if (String.isBlank(accessToken)) {
                result.isSuccess = false;
                result.errorMessage = 'Access token is required.';
                return result;
            }
            
            HttpRequest req = new HttpRequest();
            req.setEndpoint('https://www.googleapis.com/oauth2/v2/userinfo');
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
            result.errorMessage = 'Error calling Google API: ' + e.getMessage();
        }
        
        return result;
    }
    
    /**
     * @description Gets user's Gmail messages
     * 
     * @param accessToken Valid access token
     * @param maxResults Maximum number of messages to retrieve
     * @return ApiResult containing messages
     */
    @AuraEnabled
    public static ApiResult getUserEmails(String accessToken, Integer maxResults) {
        ApiResult result = new ApiResult();
        
        try {
            if (String.isBlank(accessToken)) {
                result.isSuccess = false;
                result.errorMessage = 'Access token is required.';
                return result;
            }
            
            Integer top = maxResults != null ? maxResults : 10;
            String endpoint = GMAIL_API_BASE + '/gmail/v1/users/me/messages?maxResults=' + top;
            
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
            result.errorMessage = 'Error calling Gmail API: ' + e.getMessage();
        }
        
        return result;
    }
    
    /**
     * @description Parses error response from Google OAuth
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
     * @description Wrapper class for API result
     */
    public class ApiResult {
        @AuraEnabled public Boolean isSuccess { get; set; }
        @AuraEnabled public Integer statusCode { get; set; }
        @AuraEnabled public String responseBody { get; set; }
        @AuraEnabled public String errorMessage { get; set; }
        
        public ApiResult() {
            this.isSuccess = false;
        }
    }
}