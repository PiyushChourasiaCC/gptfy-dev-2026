/**
 * NamedCredentialService - Centralized access to Named Credential configurations
 *
 * This service retrieves Named Credential names from AI_Email_Provider__mdt Custom Metadata,
 * making the code package-namespace-safe. When the package is installed with a namespace,
 * administrators can update the Custom Metadata records with the correct namespaced
 * Named Credential names without code changes.
 *
 * Usage:
 *   String endpoint = AINamedCredentialService.getMicrosoftGraphEndpoint();
 *   // Returns: 'callout:Microsoft_Graph' (or 'callout:namespace__Microsoft_Graph' if configured)
 */
public with sharing class AINamedCredentialService {

    // Provider type constants matching AI_Email_Provider__mdt.Provider_Type__c values
    public static final String PROVIDER_MICROSOFT_GRAPH = 'MICROSOFT_GRAPH';
    public static final String PROVIDER_GMAIL = 'GMAIL';
    public static final String PROVIDER_GOOGLE_CALENDAR = 'GOOGLE_CALENDAR';

    // Cached provider configurations
    private static Map<String, AI_Email_Provider__mdt> providerCache;

    // Default Named Credential names (fallback if Custom Metadata not configured)
    private static final String DEFAULT_MICROSOFT_GRAPH = 'Microsoft_Graph';
    private static final String DEFAULT_GMAIL = 'Google_Gmail';
    private static final String DEFAULT_GOOGLE_CALENDAR = 'Google_Calendar';

    /**
     * Get all active provider configurations, cached for performance
     */
    private static Map<String, AI_Email_Provider__mdt> getProviderMap() {
        if (providerCache == null) {
            providerCache = new Map<String, AI_Email_Provider__mdt>();
            for (AI_Email_Provider__mdt provider : AI_Email_Provider__mdt.getAll().values()) {
                if (provider.Active__c == true && String.isNotBlank(provider.Provider_Type__c)) {
                    providerCache.put(provider.Provider_Type__c.toUpperCase(), provider);
                }
            }
        }
        return providerCache;
    }

    /**
     * Get the Named Credential name for a specific provider type
     * @param providerType The provider type (use constants like PROVIDER_MICROSOFT_GRAPH)
     * @param defaultValue Default value if not configured
     * @return Named Credential name
     */
    public static String getNamedCredential(String providerType, String defaultValue) {
        Map<String, AI_Email_Provider__mdt> providers = getProviderMap();
        AI_Email_Provider__mdt provider = providers.get(providerType.toUpperCase());

        if (provider != null && String.isNotBlank(provider.Named_Credential__c)) {
            return provider.Named_Credential__c;
        }
        return defaultValue;
    }

    /**
     * Get the full callout endpoint for a provider (callout:NamedCredential)
     * @param providerType The provider type
     * @param defaultNamedCredential Default Named Credential name
     * @return Full callout endpoint string
     */
    public static String getCalloutEndpoint(String providerType, String defaultNamedCredential) {
        return 'callout:' + getNamedCredential(providerType, defaultNamedCredential);
    }

    // =========================================================================
    // Microsoft Graph API
    // =========================================================================

    /**
     * Get Microsoft Graph Named Credential name
     */
    public static String getMicrosoftGraphNamedCredential() {
        return getNamedCredential(PROVIDER_MICROSOFT_GRAPH, DEFAULT_MICROSOFT_GRAPH);
    }

    /**
     * Get Microsoft Graph callout endpoint (callout:Microsoft_Graph)
     */
    public static String getMicrosoftGraphEndpoint() {
        return 'callout:' + getMicrosoftGraphNamedCredential();
    }

    // =========================================================================
    // Gmail API
    // =========================================================================

    /**
     * Get Gmail Named Credential name
     */
    public static String getGmailNamedCredential() {
        return getNamedCredential(PROVIDER_GMAIL, DEFAULT_GMAIL);
    }

    /**
     * Get Gmail callout endpoint (callout:Google_Gmail)
     */
    public static String getGmailEndpoint() {
        return 'callout:' + getGmailNamedCredential();
    }

    // =========================================================================
    // Google Calendar API
    // =========================================================================

    /**
     * Get Google Calendar Named Credential name
     */
    public static String getGoogleCalendarNamedCredential() {
        return getNamedCredential(PROVIDER_GOOGLE_CALENDAR, DEFAULT_GOOGLE_CALENDAR);
    }

    /**
     * Get Google Calendar callout endpoint (callout:Google_Calendar)
     */
    public static String getGoogleCalendarEndpoint() {
        return 'callout:' + getGoogleCalendarNamedCredential();
    }

    // =========================================================================
    // Test Support
    // =========================================================================

    /**
     * Clear the provider cache (useful for tests)
     */
    @TestVisible
    private static void clearCache() {
        providerCache = null;
    }

    /**
     * Set a mock provider for testing
     */
    @TestVisible
    private static void setMockProvider(String providerType, AI_Email_Provider__mdt mockProvider) {
        if (providerCache == null) {
            providerCache = new Map<String, AI_Email_Provider__mdt>();
        }
        providerCache.put(providerType.toUpperCase(), mockProvider);
    }
}