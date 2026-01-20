/**
 * Service to auto-create Leads from unmatched email addresses.
 * Creates a Lead when an email is processed but no matching Contact or Lead exists.
 */
public with sharing class AILeadAutoCreateService {

    // Cached settings
    private static AI_Email_Sync_Settings__mdt cachedSettings;
    private static Set<String> cachedExcludedDomains;

    /**
     * Get settings from custom metadata
     */
    private static AI_Email_Sync_Settings__mdt getSettings() {
        if (cachedSettings == null) {
            try {
                cachedSettings = [
                    SELECT Lead_Auto_Create_Enabled__c, Internal_Domains__c
                    FROM AI_Email_Sync_Settings__mdt
                    WHERE DeveloperName = 'Default'
                    LIMIT 1
                ];
            } catch (Exception e) {
                cachedSettings = null;
            }
        }
        return cachedSettings;
    }
    
    @TestVisible
    private static void setCachedSettings(AI_Email_Sync_Settings__mdt settings) {
        cachedSettings = settings;
        // Clear excluded domains cache so it rebuilds from the new settings
        cachedExcludedDomains = null;
    }

    /**
     * Clear all caches - for testing purposes
     */
    @TestVisible
    private static void clearCache() {
        cachedSettings = null;
        cachedExcludedDomains = null;
    }


    /**
     * Public accessor for excluded domains (used by QuickMatchService)
     */
    public static Set<String> getExcludedDomainsPublic() {
        return getExcludedDomains();
    }

    /**
     * Get excluded domains from Internal_Domains__c metadata field
     */
    private static Set<String> getExcludedDomains() {
        if (cachedExcludedDomains == null) {
            cachedExcludedDomains = new Set<String>();
            AI_Email_Sync_Settings__mdt settings = getSettings();
            if (settings != null && String.isNotBlank(settings.Internal_Domains__c)) {
                // Parse comma-separated domain list
                for (String domain : settings.Internal_Domains__c.split(',')) {
                    String trimmed = domain.trim().toLowerCase();
                    if (String.isNotBlank(trimmed)) {
                        cachedExcludedDomains.add(trimmed);
                    }
                }
            }
        }
        return cachedExcludedDomains;
    }

    /**
     * Check if a domain should be excluded from lead auto-creation.
     * Checks Internal_Domains__c (if Exclude_Internal__c is enabled) and
     * public domains (if Exclude_Public_Domains__c is enabled).
     */
    public static Boolean isDomainExcluded(String domain) {
        if (String.isBlank(domain)) return true;

        // Check internal domains if exclusion is enabled
        if (AISyncSettingsService.excludeInternal() && getExcludedDomains().contains(domain.toLowerCase())) {
            return true;
        }

        // Check public domains if exclusion is enabled
        if (AISyncSettingsService.excludePublicDomains() && AISyncSettingsService.isPublicDomain(domain)) {
            return true;
        }

        return false;
    }

    /**
     * Check if lead auto-create is enabled in settings
     */
    public static Boolean isEnabled() {
        AI_Email_Sync_Settings__mdt settings = getSettings();
        Boolean enabled = settings != null && settings.Lead_Auto_Create_Enabled__c == true;
        return enabled;
    }

    /**
     * Create a Lead from an email address if none exists.
     * Returns the new Lead ID or null if not created.
     *
     * @param emailAddress The email address from the email
     * @param fromName Optional display name from the email
     * @return The created Lead ID, or null if not created
     */
    public static Id createLeadFromEmail(String emailAddress, String fromName) {
        if (String.isBlank(emailAddress)) {
            return null;
        }

        // Check if feature is enabled
        if (!isEnabled()) {
            return null;
        }

        // Normalize email
        emailAddress = emailAddress.toLowerCase().trim();

        // Check for excluded domain (from Internal_Domains__c metadata)
        String domain = extractDomain(emailAddress);
        if (String.isBlank(domain) || isDomainExcluded(domain)) {
            return null;
        }

        // Check for duplicate Lead or Contact
        if (existingRecordFound(emailAddress)) {
            return null;
        }

        // Parse name from email or fromName
        NameParts parsedName = parseName(emailAddress, fromName);

        // Create the Lead
        Lead newLead = new Lead(
            Email = emailAddress,
            FirstName = parsedName.firstName,
            LastName = parsedName.lastName,
            Company = formatCompanyFromDomain(domain),
            LeadSource = 'Email Import',
            Description = 'Auto-created from email sync on ' + DateTime.now().format('yyyy-MM-dd HH:mm')
        );

        try {
            List<SObject> insertedRecords = FLSCheck.getInstance().insertDML(new List<Lead>{ newLead });
            if (insertedRecords != null && !insertedRecords.isEmpty() && insertedRecords[0].Id != null) {
                return insertedRecords[0].Id;
            }
            return null;
        } catch (Exception e) {
            return null;
        }
    }

    /**
     * Bulk create Leads from multiple email addresses.
     * Returns a map of email addresses to created Lead IDs.
     */
    public static Map<String, Id> createLeadsFromEmails(List<EmailInfo> emailInfos) {
        Map<String, Id> results = new Map<String, Id>();

        if (emailInfos == null || emailInfos.isEmpty()) {
            System.debug('AILeadAutoCreateService: No email infos provided');
            return results;
        }

        // Check if feature is enabled
        if (!isEnabled()) {
            System.debug('AILeadAutoCreateService: Lead auto-create is DISABLED in settings');
            return results;
        }

        System.debug('AILeadAutoCreateService: Processing ' + emailInfos.size() + ' email candidates');

        // Filter and prepare leads
        List<Lead> leadsToCreate = new List<Lead>();
        Map<String, Lead> emailToLead = new Map<String, Lead>();

        // Collect all emails to check for duplicates
        Set<String> emailsToCheck = new Set<String>();
        for (EmailInfo info : emailInfos) {
            if (String.isNotBlank(info.emailAddress)) {
                emailsToCheck.add(info.emailAddress.toLowerCase().trim());
            }
        }

        // Get existing records
        Set<String> existingEmails = getExistingEmails(emailsToCheck);
        System.debug('AILeadAutoCreateService: Found ' + existingEmails.size() + ' existing contacts/leads');

        for (EmailInfo info : emailInfos) {
            if (String.isBlank(info.emailAddress)) continue;

            String email = info.emailAddress.toLowerCase().trim();
            String domain = extractDomain(email);

            // Skip excluded domains
            if (String.isBlank(domain) || isDomainExcluded(domain)) {
                System.debug('AILeadAutoCreateService: Skipping excluded domain: ' + domain);
                continue;
            }

            // Skip if already exists
            if (existingEmails.contains(email)) {
                System.debug('AILeadAutoCreateService: Skipping existing record: ' + email);
                continue;
            }

            // Skip if already processing this email
            if (emailToLead.containsKey(email)) {
                continue;
            }

            // Parse name
            NameParts parsedName = parseName(email, info.fromName);

            Lead newLead = new Lead(
                Email = email,
                FirstName = parsedName.firstName,
                LastName = parsedName.lastName,
                Company = formatCompanyFromDomain(domain),
                LeadSource = 'Email Import',
                Description = 'Auto-created from email sync on ' + DateTime.now().format('yyyy-MM-dd HH:mm')
            );

            leadsToCreate.add(newLead);
            emailToLead.put(email, newLead);
            System.debug('AILeadAutoCreateService: Preparing lead for ' + email + ' (' + parsedName.firstName + ' ' + parsedName.lastName + ' at ' + newLead.Company + ')');
        }

        // Bulk insert - use Database.insert to capture errors
        System.debug('AILeadAutoCreateService: Inserting ' + leadsToCreate.size() + ' leads');
        if (!leadsToCreate.isEmpty()) {
            try {
                // Use Database.insert to get SaveResult and capture any errors
                Database.SaveResult[] saveResults = Database.insert(leadsToCreate, false);

                for (Integer i = 0; i < saveResults.size(); i++) {
                    Database.SaveResult sr = saveResults[i];
                    Lead lead = leadsToCreate[i];
                    String email = lead.Email.toLowerCase();

                    if (sr.isSuccess()) {
                        results.put(email, sr.getId());
                        System.debug('AILeadAutoCreateService: Successfully created lead ' + sr.getId() + ' for ' + email);
                    } else {
                        // Log all errors for this record
                        String errorMessages = '';
                        for (Database.Error err : sr.getErrors()) {
                            errorMessages += err.getStatusCode() + ': ' + err.getMessage() + ' (Fields: ' + err.getFields() + '); ';
                        }
                        System.debug('AILeadAutoCreateService: Failed to create lead for ' + email + ' - Errors: ' + errorMessages);
                    }
                }
            } catch (Exception e) {
                System.debug('AILeadAutoCreateService: Exception inserting leads: ' + e.getMessage() + ' - Stack: ' + e.getStackTraceString());
            }
        }

        System.debug('AILeadAutoCreateService: Returning ' + results.size() + ' created lead IDs');
        return results;
    }

    /**
     * Check if a Contact or Lead with this email already exists
     */
    private static Boolean existingRecordFound(String emailAddress) {
        // Check Contacts
        Integer contactCount = [
            SELECT COUNT()
            FROM Contact
            WHERE Email = :emailAddress
            WITH USER_MODE
            LIMIT 1
        ];
        if (contactCount > 0) return true;

        // Check Leads (non-converted)
        Integer leadCount = [
            SELECT COUNT()
            FROM Lead
            WHERE Email = :emailAddress
            AND IsConverted = false
            WITH USER_MODE
            LIMIT 1
        ];
        return leadCount > 0;
    }

    /**
     * Bulk check for existing emails
     */
    private static Set<String> getExistingEmails(Set<String> emails) {
        Set<String> existing = new Set<String>();

        // Check Contacts
        for (Contact c : [SELECT Email FROM Contact WHERE Email IN :emails WITH USER_MODE]) {
            if (c.Email != null) {
                existing.add(c.Email.toLowerCase());
            }
        }

        // Check Leads
        for (Lead l : [SELECT Email FROM Lead WHERE Email IN :emails AND IsConverted = false WITH USER_MODE]) {
            if (l.Email != null) {
                existing.add(l.Email.toLowerCase());
            }
        }

        return existing;
    }

    /**
     * Extract domain from email address
     */
    private static String extractDomain(String email) {
        if (String.isBlank(email)) return null;
        Integer atIndex = email.indexOf('@');
        if (atIndex == -1) return null;
        return email.substring(atIndex + 1).toLowerCase();
    }

    /**
     * Parse first and last name from email address or display name
     */
    private static NameParts parseName(String emailAddress, String fromName) {
        NameParts result = new NameParts();

        // Try to use fromName first if available
        if (String.isNotBlank(fromName)) {
            fromName = fromName.trim();

            // Protect against extremely long names that could cause issues
            if (fromName.length() > 500) {
                result.lastName = fromName.substring(0, 255);
                return result;
            }

            // Handle common patterns: "Last, First" or "First Last"
            if (fromName.contains(',')) {
                // NO REGEX - use simple split by comma
                Integer commaPos = fromName.indexOf(',');
                if (commaPos > 0) {
                    result.lastName = fromName.substring(0, commaPos).trim();
                    if (commaPos < fromName.length() - 1) {
                        result.firstName = fromName.substring(commaPos + 1).trim();
                    }
                    return result;
                }
            }

            // NO REGEX - split by space using simple method
            List<String> nameParts = splitBySpace(fromName);
            if (nameParts.size() >= 2) {
                result.firstName = nameParts[0];
                // Join remaining parts as last name
                List<String> lastNameParts = new List<String>();
                for (Integer i = 1; i < nameParts.size(); i++) {
                    lastNameParts.add(nameParts[i]);
                }
                result.lastName = String.join(lastNameParts, ' ');
                return result;
            } else if (nameParts.size() == 1) {
                result.lastName = nameParts[0];
                return result;
            }
        }

        // Fall back to parsing from email
        String localPart = emailAddress.substringBefore('@');
        if (String.isBlank(localPart)) {
            result.lastName = 'Unknown';
            return result;
        }

        // Common patterns: john.doe, john_doe, johndoe
        // NO REGEX - remove numbers manually
        localPart = removeDigits(localPart);

        if (localPart.contains('.')) {
            // NO REGEX - split by dot
            Integer dotPos = localPart.indexOf('.');
            if (dotPos > 0 && dotPos < localPart.length() - 1) {
                result.firstName = capitalizeFirst(localPart.substring(0, dotPos));
                result.lastName = capitalizeFirst(localPart.substring(dotPos + 1));
                return result;
            }
        }

        if (localPart.contains('_')) {
            // NO REGEX - split by underscore
            Integer underscorePos = localPart.indexOf('_');
            if (underscorePos > 0 && underscorePos < localPart.length() - 1) {
                result.firstName = capitalizeFirst(localPart.substring(0, underscorePos));
                result.lastName = capitalizeFirst(localPart.substring(underscorePos + 1));
                return result;
            }
        }

        // If no separator, use the whole thing as last name
        result.lastName = capitalizeFirst(localPart);
        return result;
    }

    /**
     * Format company name from domain
     */
    private static String formatCompanyFromDomain(String domain) {
        if (String.isBlank(domain)) return 'Unknown';

        // Remove common TLDs
        String company = domain;
        List<String> tlds = new List<String>{
            '.com', '.org', '.net', '.io', '.co', '.ai', '.app',
            '.co.uk', '.co.in', '.com.au', '.de', '.fr', '.jp'
        };

        for (String tld : tlds) {
            if (company.endsWith(tld)) {
                company = company.removeEnd(tld);
                break;
            }
        }

        // Remove remaining dot if any (e.g., from multi-level domain)
        if (company.contains('.')) {
            company = company.substringAfterLast('.');
        }

        return capitalizeFirst(company);
    }

    /**
     * Capitalize first letter of a string
     */
    private static String capitalizeFirst(String input) {
        if (String.isBlank(input)) return input;
        return input.substring(0, 1).toUpperCase() + input.substring(1).toLowerCase();
    }

    /**
     * Remove digits from a string
     * NO REGEX - avoids "regex too complicated" errors
     */
    private static String removeDigits(String input) {
        if (String.isBlank(input)) return input;

        String result = '';
        for (Integer i = 0; i < input.length(); i++) {
            String ch = input.substring(i, i + 1);
            if (!ch.isNumeric()) {
                result += ch;
            }
        }
        return result;
    }

    /**
     * Split string by whitespace without regex
     * NO REGEX - avoids "regex too complicated" errors
     */
    private static List<String> splitBySpace(String input) {
        List<String> parts = new List<String>();
        if (String.isBlank(input)) return parts;

        String currentWord = '';
        for (Integer i = 0; i < input.length(); i++) {
            String ch = input.substring(i, i + 1);
            if (ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r') {
                if (String.isNotBlank(currentWord)) {
                    parts.add(currentWord);
                    currentWord = '';
                }
            } else {
                currentWord += ch;
            }
        }

        if (String.isNotBlank(currentWord)) {
            parts.add(currentWord);
        }

        return parts;
    }

    /**
     * Helper class for parsed name parts
     */
    private class NameParts {
        public String firstName = '';
        public String lastName = 'Unknown';
    }

    /**
     * Input wrapper for bulk operations
     */
    public class EmailInfo {
        public String emailAddress;
        public String fromName;

        public EmailInfo(String emailAddress, String fromName) {
            this.emailAddress = emailAddress;
            this.fromName = fromName;
        }
    }
}