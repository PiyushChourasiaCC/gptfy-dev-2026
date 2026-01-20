/**
 * Test class for NamedCredentialService
 */
@isTest
private class AINamedCredentialServiceTest {

    @isTest
    static void testGetMicrosoftGraphEndpoint() {
        // Clear cache to ensure fresh state
        AINamedCredentialService.clearCache();

        // Test without mock - should return default
        String endpoint = AINamedCredentialService.getMicrosoftGraphEndpoint();
        Assert.isTrue(endpoint.startsWith('callout:'), 'Endpoint should start with callout:');
    }

    @isTest
    static void testGetGmailEndpoint() {
        AINamedCredentialService.clearCache();

        String endpoint = AINamedCredentialService.getGmailEndpoint();
        Assert.isTrue(endpoint.startsWith('callout:'), 'Endpoint should start with callout:');
    }

    @isTest
    static void testGetGoogleCalendarEndpoint() {
        AINamedCredentialService.clearCache();

        String endpoint = AINamedCredentialService.getGoogleCalendarEndpoint();
        Assert.isTrue(endpoint.startsWith('callout:'), 'Endpoint should start with callout:');
    }

    @isTest
    static void testGetNamedCredentialWithDefault() {
        AINamedCredentialService.clearCache();

        // Test with unknown provider type - should return default
        String credential = AINamedCredentialService.getNamedCredential('UNKNOWN_PROVIDER', 'Default_Credential');
        Assert.areEqual('Default_Credential', credential, 'Should return default for unknown provider');
    }

    @isTest
    static void testGetCalloutEndpoint() {
        AINamedCredentialService.clearCache();

        String endpoint = AINamedCredentialService.getCalloutEndpoint('UNKNOWN', 'Test_Credential');
        Assert.areEqual('callout:Test_Credential', endpoint, 'Should return callout: prefix with credential name');
    }

    @isTest
    static void testMockProvider() {
        AINamedCredentialService.clearCache();

        // Create a mock provider
        AI_Email_Provider__mdt mockProvider = new AI_Email_Provider__mdt(
            DeveloperName = 'Test_Provider',
            Provider_Type__c = 'TEST_PROVIDER',
            Named_Credential__c = 'Custom_Named_Credential',
            Active__c = true
        );

        // Set mock provider
        AINamedCredentialService.setMockProvider('TEST_PROVIDER', mockProvider);

        // Test that mock is used
        String credential = AINamedCredentialService.getNamedCredential('TEST_PROVIDER', 'Default');
        Assert.areEqual('Custom_Named_Credential', credential, 'Should return mock credential');

        // Clear and verify default is used again
        AINamedCredentialService.clearCache();
        credential = AINamedCredentialService.getNamedCredential('TEST_PROVIDER', 'Default');
        Assert.areEqual('Default', credential, 'Should return default after cache clear');
    }

    @isTest
    static void testProviderConstants() {
        // Verify provider type constants are defined
        Assert.areEqual('MICROSOFT_GRAPH', AINamedCredentialService.PROVIDER_MICROSOFT_GRAPH);
        Assert.areEqual('GMAIL', AINamedCredentialService.PROVIDER_GMAIL);
        Assert.areEqual('GOOGLE_CALENDAR', AINamedCredentialService.PROVIDER_GOOGLE_CALENDAR);
    }
}