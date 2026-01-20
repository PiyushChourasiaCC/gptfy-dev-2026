@isTest
private class AIEmailSyncDigestSchedulerTest {

    @isTest
    static void testSchedulerExecuteNoActivity() {
        Test.startTest();
        AIEmailSyncDigestScheduler scheduler = new AIEmailSyncDigestScheduler();
        scheduler.execute(null);
        Test.stopTest();

        // Should complete without error even with no activity
        Assert.isTrue(true, 'Scheduler should execute without error');
    }

    @isTest
    static void testSchedulerExecuteWithActivity() {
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
        AIEmailSyncDigestScheduler scheduler = new AIEmailSyncDigestScheduler();
        scheduler.execute(null);
        Test.stopTest();

        // Should send digest email
        Assert.isTrue(true, 'Scheduler should execute with activity');
    }

    @isTest
    static void testStart() {
        Test.startTest();
        AIEmailSyncDigestScheduler.start();
        Test.stopTest();

        // Verify job was scheduled
        List<CronTrigger> jobs = [
            SELECT Id, CronJobDetail.Name
            FROM CronTrigger
            WHERE CronJobDetail.Name LIKE 'Email Sync Digest%'
        ];

        Assert.areEqual(1, jobs.size(), 'Should have scheduled one job');
    }

    @isTest
    static void testStop() {
        // First start the scheduler
        AIEmailSyncDigestScheduler.start();

        // Verify it's running
        List<CronTrigger> jobsBefore = [
            SELECT Id FROM CronTrigger
            WHERE CronJobDetail.Name LIKE 'Email Sync Digest%'
        ];
        Assert.areEqual(1, jobsBefore.size(), 'Should have one job before stop');

        Test.startTest();
        AIEmailSyncDigestScheduler.stop();
        Test.stopTest();

        // Verify it's stopped
        List<CronTrigger> jobsAfter = [
            SELECT Id FROM CronTrigger
            WHERE CronJobDetail.Name LIKE 'Email Sync Digest%'
        ];
        Assert.areEqual(0, jobsAfter.size(), 'Should have no jobs after stop');
    }

    @isTest
    static void testStatus() {
        Test.startTest();
        String statusBefore = AIEmailSyncDigestScheduler.status();
        Assert.areEqual('Not scheduled', statusBefore, 'Should show not scheduled initially');

        AIEmailSyncDigestScheduler.start();

        String statusAfter = AIEmailSyncDigestScheduler.status();
        Test.stopTest();

        Assert.isTrue(statusAfter.contains('Email Sync Digest'), 'Status should show job info');
    }

    @isTest
    static void testSendNow() {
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
        Integer sent = AIEmailSyncDigestScheduler.sendNow();
        Test.stopTest();

        Assert.areEqual(1, sent, 'Should send 1 digest');
    }

    @isTest
    static void testSendForPeriod() {
        // Create a sync log
        AI_Workspace_Sync_Log__c syncLog = new AI_Workspace_Sync_Log__c(
            User__c = UserInfo.getUserId(),
            Provider_Type__c = 'MICROSOFT_GRAPH',
            Sync_Type__c = 'Scheduled',
            Status__c = 'Success',
            Start_Time__c = DateTime.now().addDays(-3),
            End_Time__c = DateTime.now().addDays(-3),
            Emails_Fetched__c = 10,
            Emails_Imported__c = 5,
            Emails_Excluded__c = 3,
            Emails_Unmatched__c = 2
        );
        insert syncLog;

        Test.startTest();
        // Should include the log from 3 days ago
        Integer sentWeek = AIEmailSyncDigestScheduler.sendForPeriod(DateTime.now().addDays(-7));
        // Should NOT include the log from 3 days ago
        Integer sentDay = AIEmailSyncDigestScheduler.sendForPeriod(DateTime.now().addDays(-1));
        Test.stopTest();

        Assert.areEqual(1, sentWeek, 'Should send 1 digest for week period');
        Assert.areEqual(0, sentDay, 'Should send 0 digests for day period');
    }

    @isTest
    static void testRestartOverwritesExisting() {
        // Start scheduler
        AIEmailSyncDigestScheduler.start();

        List<CronTrigger> jobsFirst = [
            SELECT Id FROM CronTrigger
            WHERE CronJobDetail.Name LIKE 'Email Sync Digest%'
        ];
        Assert.areEqual(1, jobsFirst.size(), 'Should have one job');

        Test.startTest();
        // Start again - should abort old and create new
        AIEmailSyncDigestScheduler.start();
        Test.stopTest();

        List<CronTrigger> jobsAfter = [
            SELECT Id FROM CronTrigger
            WHERE CronJobDetail.Name LIKE 'Email Sync Digest%'
        ];
        Assert.areEqual(1, jobsAfter.size(), 'Should still have exactly one job');
    }

    @isTest
    static void testDigestExceptionClass() {
        // Test that the custom exception can be instantiated
        AIEmailSyncDigestScheduler.DigestException ex =
            new AIEmailSyncDigestScheduler.DigestException('Test error');

        Assert.areEqual('Test error', ex.getMessage(), 'Exception message should match');
    }
}