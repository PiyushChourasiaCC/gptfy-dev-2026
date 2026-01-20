/**
 * @description Controller for GmailOAuth Visualforce page
 * Handles OAuth flow, token exchange, and API testing for Gmail
 * 
 * @author GPTfy
 * @date 2026-01-16
 */
public with sharing class AIGmailOAuthController {
    
    // Encryption key for refresh token - Using SHA256 hash to ensure exactly 32 bytes
    private static final String ENCRYPTION_KEY_STRING = 'GPTfySecureKey2026WorkspaceSync';
    private static final Blob ENCRYPTION_KEY = Crypto.generateDigest('SHA-256', Blob.valueOf(ENCRYPTION_KEY_STRING));
    private static final String ALGORITHM = 'AES256';
    
    // Public properties for VF page binding
    public Boolean showConnectButton { get; set; }
    public Boolean isSuccess { get; set; }
    public Boolean hasError { get; set; }
    public Boolean showInfo { get; set; }
    public String errorMessage { get; set; }
    public String accessToken { get; set; }
    public String refreshToken { get; set; }
    public Integer expiresIn { get; set; }
    public String userEmail { get; set; }
    public String apiResponse { get; set; }
    public String authUrl { get; set; }
    
    /**
     * @description Constructor - checks if OAuth callback occurred
     */
    public AIGmailOAuthController() {
        // Check if this is a callback from Google (has 'code' parameter)
        String authCode = ApexPages.currentPage().getParameters().get('code');
        String error = ApexPages.currentPage().getParameters().get('error');
        String errorDescription = ApexPages.currentPage().getParameters().get('error_description');
        
        if (String.isNotBlank(error)) {
            // OAuth error occurred
            handleOAuthError(error, errorDescription);
        } else if (String.isNotBlank(authCode)) {
            // Success - exchange code for tokens
            exchangeCodeForTokens(authCode);
        } else {
            // Initial page load - show connect button and prepare auth URL
            showConnectButton = true;
            showInfo = true;
            isSuccess = false;
            hasError = false;
            authUrl = AIGmailOAuthBrowserService.getAuthorizationUrl(UserInfo.getUserId());
        }
    }
    
    /**
     * @description Initiates OAuth flow by redirecting to Google
     */
    public PageReference initiateOAuth() {
        String authUrl = AIGmailOAuthBrowserService.getAuthorizationUrl(UserInfo.getUserId());
        PageReference pageRef = new PageReference(authUrl);
        pageRef.setRedirect(true);
        return pageRef;
    }
    
    /**
     * @description Exchanges authorization code for tokens
     */
    private void exchangeCodeForTokens(String authCode) {
        try {
            AIGmailOAuthBrowserService.TokenResult result = 
                AIGmailOAuthBrowserService.exchangeCodeForTokens(authCode);
            
            if (result.isSuccess) {
                // Store tokens in controller properties
                accessToken = result.accessToken;
                refreshToken = result.refreshToken;
                expiresIn = result.expiresIn;
                
                // Get user profile
                getUserProfile();
                
                // Note: Refresh token will be saved via VF page action to avoid DML-in-constructor error
                
                // Set display flags
                isSuccess = true;
                hasError = false;
                showConnectButton = false;
                showInfo = false;
                
            } else {
                // Token exchange failed
                hasError = true;
                isSuccess = false;
                showConnectButton = false;
                showInfo = false;
                errorMessage = result.errorMessage;
            }
            
        } catch (Exception e) {
            hasError = true;
            isSuccess = false;
            showConnectButton = false;
            showInfo = false;
            errorMessage = 'Unexpected error: ' + e.getMessage();
            System.debug(LoggingLevel.ERROR, 'Exception in exchangeCodeForTokens: ' + e.getMessage());
        }
    }
    
    /**
     * @description Handles OAuth errors from Google callback
     */
    private void handleOAuthError(String error, String errorDescription) {
        hasError = true;
        isSuccess = false;
        showConnectButton = true;
        showInfo = false;
        
        if (String.isNotBlank(errorDescription)) {
            errorMessage = errorDescription;
        } else {
            errorMessage = 'OAuth error: ' + error;
        }
        
        // Common error translations
        if (error == 'access_denied') {
            errorMessage = 'Access denied. You must grant permission to connect your Gmail account.';
        } else if (error == 'invalid_request') {
            errorMessage = 'Invalid request. Please try again.';
        } else if (error == 'unauthorized_client') {
            errorMessage = 'Application not authorized. Please contact your administrator.';
        }
    }
    
    /**
     * @description Public action method to save refresh token
     * Called from VF page after successful authentication
     * This avoids "DML currently not allowed" error in constructor
     * Throws exceptions to surface any errors to the user
     */
    public void saveRefreshTokenToWorkspaceUser() {
        if (String.isBlank(refreshToken)) {
            System.debug(LoggingLevel.WARN, 'Refresh token is blank, cannot save');
            throw new AuraHandledException('Refresh token is blank, cannot save workspace user.');
        }
        
        Id currentUserId = UserInfo.getUserId();
        System.debug('Attempting to save Gmail refresh token for user: ' + currentUserId);
        
        // Check CRUD permissions
        if (!Schema.sObjectType.AI_Workspace_User__c.isAccessible() ||
            !Schema.sObjectType.AI_Workspace_User__c.isCreateable() ||
            !Schema.sObjectType.AI_Workspace_User__c.isUpdateable()) {
            String errorMsg = 'User does not have access to AI_Workspace_User__c object';
            System.debug(LoggingLevel.ERROR, errorMsg);
            throw new AuraHandledException(errorMsg);
        }
        
        // Check if record already exists for Gmail provider
        List<AI_Workspace_User__c> existingUsers = [
            SELECT Id, User__c, Refresh_Token__c, Provider__c
            FROM AI_Workspace_User__c
            WHERE User__c = :currentUserId
            AND Provider__c = 'Gmail'
            LIMIT 1
        ];
        
        System.debug('Found ' + existingUsers.size() + ' existing Gmail workspace user records');
        
        AI_Workspace_User__c workspaceUser;
        
        // Encrypt the refresh token before storing (mandatory)
        System.debug('Starting encryption of refresh token...');
        System.debug('Refresh token starts with: ' + refreshToken.substring(0, Math.min(20, refreshToken.length())) + '...');
        String encryptedRefreshToken = encryptRefreshToken(refreshToken);
        System.debug('Encryption successful. Encrypted length: ' + encryptedRefreshToken.length());
        System.debug('Encrypted token starts with: ' + encryptedRefreshToken.substring(0, Math.min(20, encryptedRefreshToken.length())) + '...');
        
        if (!existingUsers.isEmpty()) {
            // Update existing record
            workspaceUser = existingUsers[0];
            workspaceUser.Refresh_Token__c = encryptedRefreshToken;
            workspaceUser.Provider__c = 'Gmail';
            System.debug('About to update Gmail workspace user record: ' + workspaceUser.Id);
            update workspaceUser;
            System.debug('Successfully updated AI_Workspace_User__c record: ' + workspaceUser.Id);
        } else {
            // Create new record
            workspaceUser = new AI_Workspace_User__c(
                Name = UserInfo.getName() + ' - Gmail',
                User__c = currentUserId,
                Provider__c = 'Gmail',
                Refresh_Token__c = encryptedRefreshToken
            );
            System.debug('About to insert new Gmail workspace user record');
            insert workspaceUser;
            System.debug('Successfully created new AI_Workspace_User__c record: ' + workspaceUser.Id);
        }
    }
    
    /**
     * @description Gets user profile from Google
     */
    private void getUserProfile() {
        if (String.isNotBlank(accessToken)) {
            AIGmailOAuthBrowserService.ApiResult result = 
                AIGmailOAuthBrowserService.getUserProfile(accessToken);
            
            if (result.isSuccess) {
                // Parse email from response
                Map<String, Object> profileData = 
                    (Map<String, Object>) JSON.deserializeUntyped(result.responseBody);
                userEmail = (String) profileData.get('email');
            }
        }
    }
    
    /**
     * @description Test method - Gets user profile
     */
    public void testGetProfile() {
        if (String.isNotBlank(accessToken)) {
            AIGmailOAuthBrowserService.ApiResult result = 
                AIGmailOAuthBrowserService.getUserProfile(accessToken);
            
            if (result.isSuccess) {
                // Pretty print JSON
                apiResponse = prettyPrintJson(result.responseBody);
            } else {
                apiResponse = 'Error: ' + result.errorMessage + '\nStatus: ' + result.statusCode;
            }
        }
    }
    
    /**
     * @description Test method - Gets user emails
     */
    public void testGetEmails() {
        if (String.isNotBlank(accessToken)) {
            AIGmailOAuthBrowserService.ApiResult result = 
                AIGmailOAuthBrowserService.getUserEmails(accessToken, 5);
            
            if (result.isSuccess) {
                // Pretty print JSON
                apiResponse = prettyPrintJson(result.responseBody);
            } else {
                apiResponse = 'Error: ' + result.errorMessage + '\nStatus: ' + result.statusCode;
            }
        }
    }
    
    /**
     * @description Test method - Refreshes access token
     */
    public void testRefreshToken() {
        if (String.isNotBlank(refreshToken)) {
            AIGmailOAuthBrowserService.TokenResult result = 
                AIGmailOAuthBrowserService.refreshAccessToken(refreshToken);
            
            if (result.isSuccess) {
                // Update tokens
                accessToken = result.accessToken;
                Boolean hasNewRefreshToken = false;
                if (String.isNotBlank(result.refreshToken)) {
                    refreshToken = result.refreshToken;
                    // Save updated refresh token
                    saveRefreshTokenToWorkspaceUser();
                    hasNewRefreshToken = true;
                }
                expiresIn = result.expiresIn;
                
                apiResponse = '✓ Token refreshed successfully!\n\n' +
                             'New Access Token: ' + accessToken.substring(0, 50) + '...\n' +
                             'Expires In: ' + expiresIn + ' seconds' +
                             (hasNewRefreshToken ? '\n\n✓ Updated refresh token stored in AI_Workspace_User__c' : '');
            } else {
                apiResponse = 'Error refreshing token: ' + result.errorMessage;
            }
        }
    }
    
    /**
     * @description Resets the page to initial state
     */
    public PageReference reset() {
        // Clear all properties
        showConnectButton = true;
        showInfo = true;
        isSuccess = false;
        hasError = false;
        errorMessage = null;
        accessToken = null;
        refreshToken = null;
        expiresIn = null;
        userEmail = null;
        apiResponse = null;
        
        // Redirect to clean URL
        PageReference pageRef = new PageReference('/apex/GmailOAuth');
        pageRef.setRedirect(true);
        return pageRef;
    }
    
    /**
     * @description Pretty prints JSON for display
     */
    private String prettyPrintJson(String jsonString) {
        try {
            Object parsed = JSON.deserializeUntyped(jsonString);
            return JSON.serializePretty(parsed);
        } catch (Exception e) {
            return jsonString;
        }
    }
    
    /**
     * @description Encrypts a refresh token using AES256 encryption
     * @param refreshToken The plain text refresh token to encrypt
     * @return String The encrypted and Base64-encoded refresh token
     */
    public static String encryptRefreshToken(String refreshToken) {
        if (String.isBlank(refreshToken)) {
            throw new AuraHandledException('Cannot encrypt blank refresh token');
        }
        
        System.debug('Encrypting refresh token. Token length: ' + refreshToken.length());
        System.debug('Using encryption algorithm: ' + ALGORITHM);
        System.debug('Encryption key length: ' + ENCRYPTION_KEY.size());
        
        // Convert the refresh token to a Blob
        Blob dataToEncrypt = Blob.valueOf(refreshToken);
        System.debug('Data to encrypt blob size: ' + dataToEncrypt.size());
        
        // Encrypt the data using AES256 with managed IV
        Blob encryptedData = Crypto.encryptWithManagedIV(ALGORITHM, ENCRYPTION_KEY, dataToEncrypt);
        System.debug('Encrypted data blob size: ' + encryptedData.size());
        
        // Convert to Base64 for storage
        String encryptedString = EncodingUtil.base64Encode(encryptedData);
        System.debug('Base64 encoded string length: ' + encryptedString.length());
        
        System.debug('Refresh token encrypted successfully');
        return encryptedString;
    }
    
    /**
     * @description Decrypts an encrypted refresh token
     * Handles backward compatibility for unencrypted tokens
     * @param encryptedToken The encrypted and Base64-encoded refresh token (or unencrypted legacy token)
     * @return String The decrypted plain text refresh token
     */
    public static String decryptRefreshToken(String encryptedToken) {
        if (String.isBlank(encryptedToken)) {
            return null;
        }
        
        // Always try to decrypt first (since all new tokens are encrypted)
        try {
            Blob encryptedData = EncodingUtil.base64Decode(encryptedToken);
            Blob decryptedData = Crypto.decryptWithManagedIV(ALGORITHM, ENCRYPTION_KEY, encryptedData);
            String decryptedToken = decryptedData.toString();
            System.debug('Refresh token decrypted successfully');
            return decryptedToken;
        } catch (Exception e) {
            // Decryption failed - might be an unencrypted legacy token
            System.debug(LoggingLevel.WARN, 'Decryption failed: ' + e.getMessage() + '. Treating as unencrypted token.');
            
            // If it looks like a Gmail refresh token (starts with "1/"), return as-is
            if (encryptedToken.startsWith('1/')) {
                System.debug('Token appears to be unencrypted Gmail token. Returning as-is.');
                return encryptedToken;
            }
            
            // Otherwise, log error and return the token (might work, might not)
            System.debug(LoggingLevel.ERROR, 'Token format unknown. Returning as-is.');
            return encryptedToken;
        }
    }
    
    /**
     * @description Checks if a string appears to be Base64 encoded
     * @param value The string to check
     * @return Boolean True if the string appears to be Base64 encoded
     */
    private static Boolean isBase64Encoded(String value) {
        if (String.isBlank(value)) {
            return false;
        }
        
        // Gmail refresh tokens typically start with "1/" followed by more characters
        // Check for this specific pattern first
        if (value.startsWith('1/') && value.length() > 20) {
            return false;
        }
        
        // Check if it matches Base64 character set (A-Z, a-z, 0-9, +, /, =)
        // Valid Base64 must match this pattern and have proper length
        String base64Pattern = '^[A-Za-z0-9+/]*={0,2}$';
        if (!Pattern.matches(base64Pattern, value)) {
            return false;
        }
        
        // Additional check: encrypted tokens should be significantly long (our AES256 encryption produces at least 44 chars)
        // Gmail refresh tokens are usually much longer (>100 chars) but don't look like pure Base64
        return value.length() >= 40;
    }
}