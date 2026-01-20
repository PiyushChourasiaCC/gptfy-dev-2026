/**
 * SyncSettingsService - Centralized access to AI_Email_Sync_Settings__mdt
 * Provides a single source of truth for all sync settings across the application.
 *
 * Benefits:
 * - Single cache instance across all services
 * - Consistent access patterns
 * - Easier to mock in tests via setCachedSettings()
 * - Clear separation of concerns
 */
public with sharing class AISyncSettingsService {

    // Cached settings - shared across all callers
    private static AI_Email_Sync_Settings__mdt cachedSettings;

    /**
     * Get the default sync settings.
     * Uses cached instance if available.
     * @return AI_Email_Sync_Settings__mdt or null if not configured
     */
    public static AI_Email_Sync_Settings__mdt getSettings() {
        if (cachedSettings == null) {
            cachedSettings = AI_Email_Sync_Settings__mdt.getInstance('Default');
        }
        return cachedSettings;
    }

    /**
     * Get settings with validation - throws if not configured
     * @return AI_Email_Sync_Settings__mdt
     * @throws SyncSettingsException if settings are not configured
     */
    public static AI_Email_Sync_Settings__mdt getSettingsRequired() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        if (settings == null) {
            throw new SyncSettingsException('AI_Email_Sync_Settings__mdt.Default is not configured');
        }
        return settings;
    }

    // =========================================================================
    // Sync Enabled Settings
    // =========================================================================

    /**
     * Check if email sync is enabled
     */
    public static Boolean isSyncEnabled() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        return settings != null && settings.Sync_Enabled__c == true;
    }

    /**
     * Check if calendar sync is enabled
     */
    public static Boolean isCalendarSyncEnabled() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        return settings != null && settings.Calendar_Sync_Enabled__c == true;
    }

    /**
     * Check if Lead auto-create is enabled
     */
    public static Boolean isLeadAutoCreateEnabled() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        return settings != null && settings.Lead_Auto_Create_Enabled__c == true;
    }

    /**
     * Check if Shared Activities (Tasks) should be used instead of EmailMessage.
     * When enabled, synced emails create Tasks with TaskRelation records
     * for better multi-user visibility when emails are CC'd.
     */
    public static Boolean isUseSharedActivities() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        return settings != null && settings.Use_Shared_Activities__c == true;
    }

    /**
     * Check if Task (To-Do) sync is enabled
     */
    public static Boolean isTaskSyncEnabled() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        return settings != null && settings.Task_Sync_Enabled__c == true;
    }

    /**
     * Get max tasks per user for sync
     */
    public static Integer getMaxTasksPerUser() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        if (settings != null && settings.Max_Tasks_Per_User__c != null) {
            return Integer.valueOf(settings.Max_Tasks_Per_User__c);
        }
        return 50; // Default
    }

    /**
     * Check if completed tasks should be included in sync
     */
    public static Boolean includeCompletedTasks() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        return settings != null && settings.Include_Completed_Tasks__c == true;
    }

    /**
     * Check if digest notifications are enabled
     */
    public static Boolean isDigestEnabled() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        return settings != null && settings.Digest_Enabled__c == true;
    }

    // =========================================================================
    // Exclusion Settings
    // =========================================================================

    /**
     * Check if marketing emails should be excluded
     */
    public static Boolean excludeMarketing() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        return settings == null || settings.Exclude_Marketing__c == true; // Default to true
    }

    /**
     * Check if confidential emails should be excluded
     */
    public static Boolean excludeConfidential() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        return settings == null || settings.Exclude_Confidential__c == true; // Default to true
    }

    /**
     * Check if internal emails should be excluded
     */
    public static Boolean excludeInternal() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        return settings == null || settings.Exclude_Internal__c == true; // Default to true
    }

    /**
     * Check if public domain emails should be excluded from lead auto-creation.
     * When enabled, emails from public domains (gmail.com, yahoo.com, etc.)
     * will not generate leads automatically.
     */
    public static Boolean excludePublicDomains() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        return settings == null || settings.Exclude_Public_Domains__c == true; // Default to true
    }

    /**
     * Get the set of public email domains to exclude from lead creation.
     * Returns a hardcoded list of common public email providers.
     */
    public static Set<String> getPublicDomains() {
        return new Set<String>{
            // Google
            'gmail.com', 'googlemail.com',
            // Microsoft
            'outlook.com', 'hotmail.com', 'live.com', 'msn.com',
            // Yahoo
            'yahoo.com', 'yahoo.co.uk', 'yahoo.co.in', 'ymail.com',
            // Apple
            'icloud.com', 'me.com', 'mac.com',
            // Other popular providers
            'aol.com', 'protonmail.com', 'proton.me',
            'zoho.com', 'mail.com', 'gmx.com', 'gmx.net',
            'yandex.com', 'yandex.ru', 'qq.com', '163.com', '126.com',
            'rediffmail.com', 'tutanota.com', 'fastmail.com'
        };
    }

    /**
     * Check if a domain is a public email domain
     */
    public static Boolean isPublicDomain(String domain) {
        if (String.isBlank(domain)) return false;
        return getPublicDomains().contains(domain.toLowerCase());
    }

    /**
     * Get the set of internal/excluded domains
     */
    public static Set<String> getInternalDomains() {
        Set<String> domains = new Set<String>();
        AI_Email_Sync_Settings__mdt settings = getSettings();

        if (settings != null && String.isNotBlank(settings.Internal_Domains__c)) {
            for (String domain : settings.Internal_Domains__c.split(',')) {
                String trimmed = domain.trim().toLowerCase();
                if (String.isNotBlank(trimmed)) {
                    domains.add(trimmed);
                }
            }
        }
        return domains;
    }

    /**
     * Check if a domain is in the internal/excluded list
     */
    public static Boolean isDomainInternal(String domain) {
        if (String.isBlank(domain)) return false;
        return getInternalDomains().contains(domain.toLowerCase());
    }

    // =========================================================================
    // Time Window Settings
    // =========================================================================

    /**
     * Get sync lookback hours (how far back to sync)
     */
    public static Integer getLookbackHours() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        if (settings != null && settings.Lookback_Hours__c != null) {
            return Integer.valueOf(settings.Lookback_Hours__c);
        }
        return 24; // Default to 24 hours
    }

    /**
     * Get calendar lookahead days
     */
    public static Integer getCalendarLookaheadDays() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        if (settings != null && settings.Calendar_Lookahead_Days__c != null) {
            return Integer.valueOf(settings.Calendar_Lookahead_Days__c);
        }
        return 14; // Default to 14 days
    }

    /**
     * Get calendar lookback days
     */
    public static Integer getCalendarLookbackDays() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        if (settings != null && settings.Calendar_Lookback_Days__c != null) {
            return Integer.valueOf(settings.Calendar_Lookback_Days__c);
        }
        return 7; // Default to 7 days
    }

    /**
     * Get sync frequency minutes
     */
    public static Integer getSyncFrequencyMinutes() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        if (settings != null && settings.Sync_Frequency_Minutes__c != null) {
            return Integer.valueOf(settings.Sync_Frequency_Minutes__c);
        }
        return 60; // Default to 60 minutes
    }

    /**
     * Get digest frequency (e.g., 'Daily', 'Weekly')
     */
    public static String getDigestFrequency() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        if (settings != null && String.isNotBlank(settings.Digest_Frequency__c)) {
            return settings.Digest_Frequency__c;
        }
        return 'Daily'; // Default to daily
    }

    /**
     * Get digest hour (0-23)
     */
    public static Integer getDigestHour() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        if (settings != null && settings.Digest_Hour__c != null) {
            return Integer.valueOf(settings.Digest_Hour__c);
        }
        return 8; // Default to 8 AM
    }

    // =========================================================================
    // Batch Settings
    // =========================================================================

    /**
     * Get max emails per user for processing
     */
    public static Integer getMaxEmailsPerUser() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        if (settings != null && settings.Max_Emails_Per_User__c != null) {
            return Integer.valueOf(settings.Max_Emails_Per_User__c);
        }
        return 50; // Default emails per user
    }

    /**
     * Get max users per batch
     */
    public static Integer getMaxUsersPerBatch() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        if (settings != null && settings.Max_Users_Per_Batch__c != null) {
            return Integer.valueOf(settings.Max_Users_Per_Batch__c);
        }
        return 10; // Default users per batch
    }

    /**
     * Get max calendar events per user
     */
    public static Integer getMaxCalendarEventsPerUser() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        if (settings != null && settings.Max_Calendar_Events_Per_User__c != null) {
            return Integer.valueOf(settings.Max_Calendar_Events_Per_User__c);
        }
        return 50; // Default events per user
    }

    /**
     * Get emails per batch - number of emails to fetch per API call (with body).
     * Lower values are safer for heap size, higher values use fewer callouts.
     */
    public static Integer getEmailsPerBatch() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        if (settings != null && settings.Emails_Per_Batch__c != null) {
            return Integer.valueOf(settings.Emails_Per_Batch__c);
        }
        return 20; // Default 20 emails per batch
    }

    /**
     * Get queueable delay seconds (deprecated - use getQueueableDelayMinutes)
     */
    public static Integer getQueueableDelaySeconds() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        if (settings != null && settings.Queueable_Delay_Seconds__c != null) {
            return Integer.valueOf(settings.Queueable_Delay_Seconds__c);
        }
        return 0; // Default no delay
    }

    /**
     * Get queueable delay in minutes
     */
    public static Integer getQueueableDelayMinutes() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        if (settings != null && settings.Queueable_Delay_Minutes__c != null) {
            return Integer.valueOf(settings.Queueable_Delay_Minutes__c);
        }
        return 1; // Default 1 minute
    }

    /**
     * Check if user notifications are enabled
     */
    public static Boolean isNotifyUsersEnabled() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        return settings != null && settings.Notify_Users__c == true;
    }

    // =========================================================================
    // Test Support
    // =========================================================================

    /**
     * Set cached settings for testing purposes.
     * This allows tests to mock settings without database access.
     */
    @TestVisible
    private static void setCachedSettings(AI_Email_Sync_Settings__mdt settings) {
        cachedSettings = settings;
    }

    /**
     * Clear the settings cache.
     * Useful for tests that need to reset state.
     */
    @TestVisible
    private static void clearCache() {
        cachedSettings = null;
    }

    // =========================================================================
    // Exception
    // =========================================================================

    /**
     * Exception thrown when settings are not configured
     */
    public class SyncSettingsException extends Exception {}
}