/**
 * Factory for instantiating email provider implementations
 * Uses Custom Metadata to determine which provider to use
 */
public with sharing class AIEmailProviderFactory {

    private static Map<String, AI_Email_Provider__mdt> providerCache;

    /**
     * Gets the appropriate email provider based on provider type
     * NO REGEX - uses simple string replace
     */
    public static AIEmailProviderService getProvider(String providerType) {
        // Normalize provider type (handle "Microsoft Graph" -> "MICROSOFT_GRAPH")
        // NO REGEX - simple replace for spaces
        String normalizedType = providerType.replace(' ', '_').toUpperCase();
        AI_Email_Provider__mdt config = getProviderConfig(normalizedType);

        if (config == null) {
            throw new AIEmailProviderService.EmailProviderException(
                'No configuration found for provider: ' + providerType
            );
        }

        if (!config.Active__c) {
            throw new AIEmailProviderService.EmailProviderException(
                'Provider is inactive: ' + providerType
            );
        }

        // Instantiate provider based on Apex class name
        Type providerClass = Type.forName(config.Apex_Class_Name__c);
        if (providerClass == null) {
            throw new AIEmailProviderService.EmailProviderException(
                'Provider class not found: ' + config.Apex_Class_Name__c
            );
        }

        return (AIEmailProviderService) providerClass.newInstance();
    }

    /**
     * Gets the default provider (Microsoft Graph for now, can be made configurable)
     */
    public static AIEmailProviderService getDefaultProvider() {
        return getProvider('MICROSOFT_GRAPH');
    }

    /**
     * Gets provider configuration from Custom Metadata
     */
    private static AI_Email_Provider__mdt getProviderConfig(String providerType) {
        if (providerCache == null) {
            loadProviderCache();
        }

        return providerCache.get(providerType);
    }

    /**
     * Loads all provider configs into cache
     */
    private static void loadProviderCache() {
        providerCache = new Map<String, AI_Email_Provider__mdt>();

        for (AI_Email_Provider__mdt config : [
            SELECT Provider_Type__c, Named_Credential__c, API_Endpoint__c,
                   Active__c, Apex_Class_Name__c, MasterLabel
            FROM AI_Email_Provider__mdt
        ]) {
            providerCache.put(config.Provider_Type__c, config);
        }
    }

    /**
     * Gets all active providers
     */
    public static List<AI_Email_Provider__mdt> getActiveProviders() {
        return [
            SELECT Provider_Type__c, MasterLabel, Active__c
            FROM AI_Email_Provider__mdt
            WHERE Active__c = true
        ];
    }
}