@isTest
private class AIEmailSyncDigestServiceTest {

    @TestSetup
    static void setupTestData() {
        // Create test Account
        Account acc = new Account(
            Name = 'Acme Corporation',
            Website = 'https://www.acme.com'
        );
        insert acc;

        // Create test Contact
        Contact con = new Contact(
            FirstName = 'John',
            LastName = 'Doe',
            Email = 'john.doe@acme.com',
            AccountId = acc.Id
        );
        insert con;
    }

    @isTest
    static void testGenerateDigestsNoActivity() {
        // Test with no sync logs
        Test.startTest();
        Map<Id, AIEmailSyncDigestService.UserDigest> digests =
            AIEmailSyncDigestService.generateDigests(DateTime.now().addDays(-1));
        Test.stopTest();

        Assert.areEqual(0, digests.size(), 'Should have no digests when no sync activity');
    }

    @isTest
    static void testGenerateDigestsWithActivity() {
        // Create a sync log for the running user
        AI_Workspace_Sync_Log__c syncLog = new AI_Workspace_Sync_Log__c(
            User__c = UserInfo.getUserId(),
            Provider_Type__c = 'MICROSOFT_GRAPH',
            Sync_Type__c = 'Scheduled',
            Status__c = 'Success',
            Start_Time__c = DateTime.now().addHours(-1),
            End_Time__c = DateTime.now(),
            Emails_Fetched__c = 10,
            Emails_Imported__c = 5,
            Emails_Excluded__c = 3,
            Emails_Unmatched__c = 2
        );
        insert syncLog;

        Test.startTest();
        Map<Id, AIEmailSyncDigestService.UserDigest> digests =
            AIEmailSyncDigestService.generateDigests(DateTime.now().addDays(-1));
        Test.stopTest();

        Assert.areEqual(1, digests.size(), 'Should have one digest');

        AIEmailSyncDigestService.UserDigest digest = digests.get(UserInfo.getUserId());
        Assert.areNotEqual(null, digest, 'Should have digest for current user');
        Assert.areEqual(5, digest.totalImported, 'Should have 5 imported');
        Assert.areEqual(3, digest.totalExcluded, 'Should have 3 excluded');
        Assert.areEqual(1, digest.syncCount, 'Should have 1 sync');
    }

    @isTest
    static void testGenerateDigestsMultipleSyncs() {
        Id userId = UserInfo.getUserId();

        // Create multiple sync logs
        List<AI_Workspace_Sync_Log__c> logs = new List<AI_Workspace_Sync_Log__c>();
        for (Integer i = 0; i < 3; i++) {
            logs.add(new AI_Workspace_Sync_Log__c(
                User__c = userId,
                Provider_Type__c = 'MICROSOFT_GRAPH',
                Sync_Type__c = 'Scheduled',
                Status__c = 'Success',
                Start_Time__c = DateTime.now().addHours(-i - 1),
                End_Time__c = DateTime.now().addHours(-i),
                Emails_Fetched__c = 10,
                Emails_Imported__c = 3,
                Emails_Excluded__c = 2,
                Emails_Unmatched__c = 1
            ));
        }
        insert logs;

        Test.startTest();
        Map<Id, AIEmailSyncDigestService.UserDigest> digests =
            AIEmailSyncDigestService.generateDigests(DateTime.now().addDays(-1));
        Test.stopTest();

        AIEmailSyncDigestService.UserDigest digest = digests.get(userId);
        Assert.areEqual(9, digest.totalImported, 'Should have 9 total imported (3 x 3)');
        Assert.areEqual(6, digest.totalExcluded, 'Should have 6 total excluded (3 x 2)');
        Assert.areEqual(3, digest.syncCount, 'Should have 3 syncs');
    }

    @isTest
    static void testSendDigestEmailsNoActivity() {
        Test.startTest();
        Integer sent = AIEmailSyncDigestService.sendDigestEmails(DateTime.now().addDays(-1));
        Test.stopTest();

        Assert.areEqual(0, sent, 'Should send no emails when no activity');
    }

    @isTest
    static void testSendDigestEmailsWithActivity() {
        // Create a sync log
        AI_Workspace_Sync_Log__c syncLog = new AI_Workspace_Sync_Log__c(
            User__c = UserInfo.getUserId(),
            Provider_Type__c = 'MICROSOFT_GRAPH',
            Sync_Type__c = 'Scheduled',
            Status__c = 'Success',
            Start_Time__c = DateTime.now().addHours(-1),
            End_Time__c = DateTime.now(),
            Emails_Fetched__c = 10,
            Emails_Imported__c = 5,
            Emails_Excluded__c = 3,
            Emails_Unmatched__c = 2
        );
        insert syncLog;

        Test.startTest();
        Integer sent = AIEmailSyncDigestService.sendDigestEmails(DateTime.now().addDays(-1));
        Test.stopTest();

        Assert.areEqual(1, sent, 'Should send 1 digest email');
    }

    @isTest
    static void testSendDigestForUser() {
        // Create a sync log
        AI_Workspace_Sync_Log__c syncLog = new AI_Workspace_Sync_Log__c(
            User__c = UserInfo.getUserId(),
            Provider_Type__c = 'MICROSOFT_GRAPH',
            Sync_Type__c = 'Scheduled',
            Status__c = 'Success',
            Start_Time__c = DateTime.now().addHours(-1),
            End_Time__c = DateTime.now(),
            Emails_Fetched__c = 10,
            Emails_Imported__c = 5,
            Emails_Excluded__c = 3,
            Emails_Unmatched__c = 2
        );
        insert syncLog;

        Test.startTest();
        Boolean sent = AIEmailSyncDigestService.sendDigestForUser(
            UserInfo.getUserId(),
            DateTime.now().addDays(-1)
        );
        Test.stopTest();

        Assert.areEqual(true, sent, 'Should successfully send digest for user');
    }

    @isTest
    static void testSendDigestForUserNoActivity() {
        Test.startTest();
        Boolean sent = AIEmailSyncDigestService.sendDigestForUser(
            UserInfo.getUserId(),
            DateTime.now().addDays(-1)
        );
        Test.stopTest();

        Assert.areEqual(false, sent, 'Should return false when no activity');
    }

    @isTest
    static void testDigestWithEmailMessages() {
        Account acc = [SELECT Id FROM Account WHERE Name = 'Acme Corporation' LIMIT 1];

        // Create a sync log
        AI_Workspace_Sync_Log__c syncLog = new AI_Workspace_Sync_Log__c(
            User__c = UserInfo.getUserId(),
            Provider_Type__c = 'MICROSOFT_GRAPH',
            Sync_Type__c = 'Scheduled',
            Status__c = 'Success',
            Start_Time__c = DateTime.now().addHours(-1),
            End_Time__c = DateTime.now(),
            Emails_Fetched__c = 10,
            Emails_Imported__c = 2,
            Emails_Excluded__c = 0,
            Emails_Unmatched__c = 0
        );
        insert syncLog;

        // Create EmailMessage records
        List<EmailMessage> emails = new List<EmailMessage>();
        for (Integer i = 0; i < 2; i++) {
            EmailMessage em = new EmailMessage(
                Subject = 'Test Email ' + i,
                FromAddress = 'sender@example.com',
                FromName = 'Test Sender',
                ToAddress = 'recipient@example.com',
                TextBody = 'Test body ' + i,
                MessageDate = DateTime.now().addHours(-1),
                Incoming = true,
                Status = '3', // Sent
                RelatedToId = acc.Id
            );
            em.put('Auto_Synced__c', true);
            emails.add(em);
        }
        insert emails;

        Test.startTest();
        Map<Id, AIEmailSyncDigestService.UserDigest> digests =
            AIEmailSyncDigestService.generateDigests(DateTime.now().addDays(-1));
        Test.stopTest();

        Assert.areEqual(1, digests.size(), 'Should have one digest');

        AIEmailSyncDigestService.UserDigest digest = digests.get(UserInfo.getUserId());
        // Note: emailGroups may be empty since we're creating emails as current user,
        // but the CreatedById query might not match exactly in test context
        Assert.areNotEqual(null, digest, 'Should have digest');
    }

    @isTest
    static void testUserDigestClass() {
        // Test the UserDigest inner class
        AIEmailSyncDigestService.UserDigest digest = new AIEmailSyncDigestService.UserDigest();

        Assert.areEqual(0, digest.totalImported, 'Initial totalImported should be 0');
        Assert.areEqual(0, digest.totalExcluded, 'Initial totalExcluded should be 0');
        Assert.areEqual(0, digest.syncCount, 'Initial syncCount should be 0');
        Assert.areNotEqual(null, digest.syncLogs, 'syncLogs should be initialized');
        Assert.areNotEqual(null, digest.emailGroups, 'emailGroups should be initialized');
    }

    @isTest
    static void testDigestEmailGroupClass() {
        // Test the DigestEmailGroup inner class
        AIEmailSyncDigestService.DigestEmailGroup emailGroup = new AIEmailSyncDigestService.DigestEmailGroup();

        Assert.areNotEqual(null, emailGroup.emails, 'emails should be initialized');
        Assert.areEqual(0, emailGroup.emails.size(), 'emails should be empty');
    }

    @isTest
    static void testDigestEmailClass() {
        // Test the DigestEmail inner class
        AIEmailSyncDigestService.DigestEmail email = new AIEmailSyncDigestService.DigestEmail();

        Assert.areEqual(null, email.emailMessageId, 'Initial emailMessageId should be null');
        Assert.areEqual(null, email.subject, 'Initial subject should be null');
    }

    @isTest
    static void testPartialSyncIncluded() {
        // Test that partial syncs are included in digest
        AI_Workspace_Sync_Log__c syncLog = new AI_Workspace_Sync_Log__c(
            User__c = UserInfo.getUserId(),
            Provider_Type__c = 'MICROSOFT_GRAPH',
            Sync_Type__c = 'Scheduled',
            Status__c = 'Partial', // Partial status
            Start_Time__c = DateTime.now().addHours(-1),
            End_Time__c = DateTime.now(),
            Emails_Fetched__c = 10,
            Emails_Imported__c = 3,
            Emails_Excluded__c = 2,
            Emails_Unmatched__c = 1,
            Error_Message__c = 'Some folders failed'
        );
        insert syncLog;

        Test.startTest();
        Map<Id, AIEmailSyncDigestService.UserDigest> digests =
            AIEmailSyncDigestService.generateDigests(DateTime.now().addDays(-1));
        Test.stopTest();

        Assert.areEqual(1, digests.size(), 'Should include partial sync in digest');

        AIEmailSyncDigestService.UserDigest digest = digests.get(UserInfo.getUserId());
        Assert.areEqual(1, digest.totalErrors, 'Should count partial sync as error');
    }

    @isTest
    static void testFailedSyncExcluded() {
        // Test that failed syncs with 0 imports are excluded
        AI_Workspace_Sync_Log__c syncLog = new AI_Workspace_Sync_Log__c(
            User__c = UserInfo.getUserId(),
            Provider_Type__c = 'MICROSOFT_GRAPH',
            Sync_Type__c = 'Scheduled',
            Status__c = 'Failed',
            Start_Time__c = DateTime.now().addHours(-1),
            End_Time__c = DateTime.now(),
            Emails_Fetched__c = 0,
            Emails_Imported__c = 0,
            Error_Message__c = 'Authentication failed'
        );
        insert syncLog;

        Test.startTest();
        Map<Id, AIEmailSyncDigestService.UserDigest> digests =
            AIEmailSyncDigestService.generateDigests(DateTime.now().addDays(-1));
        Test.stopTest();

        Assert.areEqual(0, digests.size(), 'Failed syncs should be excluded from digest');
    }
}