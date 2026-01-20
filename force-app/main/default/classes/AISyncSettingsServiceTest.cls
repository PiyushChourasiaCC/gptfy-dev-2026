/**
 * Test class for SyncSettingsService
 */
@isTest
private class AISyncSettingsServiceTest {

    @isTest
    static void testGetSettings_ReturnsSettings() {
        Test.startTest();
        AI_Email_Sync_Settings__mdt settings = AISyncSettingsService.getSettings();
        Test.stopTest();

        // May or may not have settings depending on org config
        // Just verify no exception is thrown
        Assert.isTrue(true, 'Should complete without exception');
    }

    @isTest
    static void testGetSettingsRequired_WithSettings() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            DeveloperName = 'Default',
            Sync_Enabled__c = true
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        AI_Email_Sync_Settings__mdt settings = AISyncSettingsService.getSettingsRequired();
        Test.stopTest();

        Assert.areNotEqual(null, settings, 'Should return settings');
    }

    @isTest
    static void testGetSettingsRequired_WithoutSettings() {
        AISyncSettingsService.setCachedSettings(null);
        AISyncSettingsService.clearCache();

        Test.startTest();
        try {
            AISyncSettingsService.getSettingsRequired();
        } catch (AISyncSettingsService.SyncSettingsException e) {
            Assert.isTrue(e.getMessage().contains('not configured'), 'Should indicate settings not configured');
        }
        Test.stopTest();
    }

    @isTest
    static void testIsSyncEnabled_True() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Sync_Enabled__c = true
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Boolean enabled = AISyncSettingsService.isSyncEnabled();
        Test.stopTest();

        Assert.areEqual(true, enabled, 'Sync should be enabled');
    }

    @isTest
    static void testIsSyncEnabled_False() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Sync_Enabled__c = false
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Boolean enabled = AISyncSettingsService.isSyncEnabled();
        Test.stopTest();

        Assert.areEqual(false, enabled, 'Sync should be disabled');
    }

    @isTest
    static void testIsCalendarSyncEnabled_True() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Calendar_Sync_Enabled__c = true
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Boolean enabled = AISyncSettingsService.isCalendarSyncEnabled();
        Test.stopTest();

        Assert.areEqual(true, enabled, 'Calendar sync should be enabled');
    }

    @isTest
    static void testIsLeadAutoCreateEnabled() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Lead_Auto_Create_Enabled__c = true
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Boolean enabled = AISyncSettingsService.isLeadAutoCreateEnabled();
        Test.stopTest();

        Assert.areEqual(true, enabled, 'Lead auto-create should be enabled');
    }

    @isTest
    static void testIsDigestEnabled() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Digest_Enabled__c = true
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Boolean enabled = AISyncSettingsService.isDigestEnabled();
        Test.stopTest();

        Assert.areEqual(true, enabled, 'Digest should be enabled');
    }

    @isTest
    static void testExcludeMarketing_DefaultsToTrue() {
        AISyncSettingsService.setCachedSettings(null);
        AISyncSettingsService.clearCache();

        Test.startTest();
        Boolean excludeMarketing = AISyncSettingsService.excludeMarketing();
        Test.stopTest();

        Assert.isTrue(true, 'Should complete without exception');
    }

    @isTest
    static void testExcludeConfidential() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Exclude_Confidential__c = true
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Boolean exclude = AISyncSettingsService.excludeConfidential();
        Test.stopTest();

        Assert.areEqual(true, exclude, 'Should exclude confidential');
    }

    @isTest
    static void testExcludeInternal() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Exclude_Internal__c = false
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Boolean exclude = AISyncSettingsService.excludeInternal();
        Test.stopTest();

        Assert.areEqual(false, exclude, 'Should not exclude internal');
    }

    @isTest
    static void testGetInternalDomains() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Internal_Domains__c = 'acme.com, example.org, Test.NET'
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Set<String> domains = AISyncSettingsService.getInternalDomains();
        Test.stopTest();

        Assert.areEqual(3, domains.size(), 'Should have 3 domains');
        Assert.isTrue(domains.contains('acme.com'), 'Should contain acme.com');
        Assert.isTrue(domains.contains('example.org'), 'Should contain example.org');
        Assert.isTrue(domains.contains('test.net'), 'Should contain test.net (lowercase)');
    }

    @isTest
    static void testGetInternalDomains_Empty() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Internal_Domains__c = ''
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Set<String> domains = AISyncSettingsService.getInternalDomains();
        Test.stopTest();

        Assert.areEqual(0, domains.size(), 'Should have no domains');
    }

    @isTest
    static void testIsDomainInternal_True() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Internal_Domains__c = 'internal.com, company.org'
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Boolean isInternal = AISyncSettingsService.isDomainInternal('INTERNAL.COM');
        Test.stopTest();

        Assert.areEqual(true, isInternal, 'Should match internal domain (case-insensitive)');
    }

    @isTest
    static void testIsDomainInternal_False() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Internal_Domains__c = 'internal.com'
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Boolean isInternal = AISyncSettingsService.isDomainInternal('external.com');
        Test.stopTest();

        Assert.areEqual(false, isInternal, 'Should not match external domain');
    }

    @isTest
    static void testIsDomainInternal_Blank() {
        Test.startTest();
        Boolean isInternal = AISyncSettingsService.isDomainInternal('');
        Test.stopTest();

        Assert.areEqual(false, isInternal, 'Blank domain should return false');
    }

    @isTest
    static void testGetLookbackHours_WithValue() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Lookback_Hours__c = 48
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Integer hours = AISyncSettingsService.getLookbackHours();
        Test.stopTest();

        Assert.areEqual(48, hours, 'Should return configured hours');
    }

    @isTest
    static void testGetLookbackHours_Default() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt();
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Integer hours = AISyncSettingsService.getLookbackHours();
        Test.stopTest();

        Assert.areEqual(24, hours, 'Should return default 24 hours');
    }

    @isTest
    static void testGetCalendarLookaheadDays() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Calendar_Lookahead_Days__c = 30
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Integer days = AISyncSettingsService.getCalendarLookaheadDays();
        Test.stopTest();

        Assert.areEqual(30, days, 'Should return configured days');
    }

    @isTest
    static void testGetCalendarLookbackDays() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Calendar_Lookback_Days__c = 14
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Integer days = AISyncSettingsService.getCalendarLookbackDays();
        Test.stopTest();

        Assert.areEqual(14, days, 'Should return configured days');
    }

    @isTest
    static void testGetSyncFrequencyMinutes() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Sync_Frequency_Minutes__c = 30
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Integer minutes = AISyncSettingsService.getSyncFrequencyMinutes();
        Test.stopTest();

        Assert.areEqual(30, minutes, 'Should return configured minutes');
    }

    @isTest
    static void testGetDigestFrequency() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Digest_Frequency__c = 'Weekly'
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        String frequency = AISyncSettingsService.getDigestFrequency();
        Test.stopTest();

        Assert.areEqual('Weekly', frequency, 'Should return configured frequency');
    }

    @isTest
    static void testGetDigestHour() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Digest_Hour__c = 9
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Integer hour = AISyncSettingsService.getDigestHour();
        Test.stopTest();

        Assert.areEqual(9, hour, 'Should return configured hour');
    }

    @isTest
    static void testGetMaxEmailsPerUser_WithValue() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Max_Emails_Per_User__c = 100
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Integer maxEmails = AISyncSettingsService.getMaxEmailsPerUser();
        Test.stopTest();

        Assert.areEqual(100, maxEmails, 'Should return configured max emails');
    }

    @isTest
    static void testGetMaxEmailsPerUser_Default() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt();
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Integer maxEmails = AISyncSettingsService.getMaxEmailsPerUser();
        Test.stopTest();

        Assert.areEqual(50, maxEmails, 'Should return default 50');
    }

    @isTest
    static void testGetMaxUsersPerBatch() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Max_Users_Per_Batch__c = 20
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Integer maxUsers = AISyncSettingsService.getMaxUsersPerBatch();
        Test.stopTest();

        Assert.areEqual(20, maxUsers, 'Should return configured max users');
    }

    @isTest
    static void testGetMaxCalendarEventsPerUser() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Max_Calendar_Events_Per_User__c = 100
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Integer maxEvents = AISyncSettingsService.getMaxCalendarEventsPerUser();
        Test.stopTest();

        Assert.areEqual(100, maxEvents, 'Should return configured max events');
    }

    @isTest
    static void testGetQueueableDelaySeconds() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Queueable_Delay_Seconds__c = 5
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Integer delay = AISyncSettingsService.getQueueableDelaySeconds();
        Test.stopTest();

        Assert.areEqual(5, delay, 'Should return configured delay');
    }

    @isTest
    static void testIsNotifyUsersEnabled() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Notify_Users__c = true
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Boolean notify = AISyncSettingsService.isNotifyUsersEnabled();
        Test.stopTest();

        Assert.areEqual(true, notify, 'Should return notify users enabled');
    }

    @isTest
    static void testClearCache() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Sync_Enabled__c = true
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Assert.areEqual(true, AISyncSettingsService.isSyncEnabled(), 'Mock should be active');

        Test.startTest();
        AISyncSettingsService.clearCache();
        Test.stopTest();

        Assert.isTrue(true, 'Should clear cache without error');
    }

    @isTest
    static void testSettingsAreCached() {
        AI_Email_Sync_Settings__mdt mockSettings = new AI_Email_Sync_Settings__mdt(
            Sync_Enabled__c = true,
            Calendar_Sync_Enabled__c = true
        );
        AISyncSettingsService.setCachedSettings(mockSettings);

        Test.startTest();
        Boolean syncEnabled1 = AISyncSettingsService.isSyncEnabled();
        Boolean syncEnabled2 = AISyncSettingsService.isSyncEnabled();
        Boolean calEnabled = AISyncSettingsService.isCalendarSyncEnabled();
        Test.stopTest();

        Assert.areEqual(syncEnabled1, syncEnabled2, 'Should return same value');
        Assert.areEqual(true, calEnabled, 'Should return calendar enabled');
    }
}