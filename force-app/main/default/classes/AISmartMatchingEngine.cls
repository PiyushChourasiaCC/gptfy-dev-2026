public with sharing class AISmartMatchingEngine {
    
    // Confidence thresholds
    private static final Integer CONFIDENCE_EXACT_EMAIL = 95;
    private static final Integer CONFIDENCE_DOMAIN = 80;
    private static final Integer CONFIDENCE_NAME_MATCH = 70;
    
    public class MatchResult implements Comparable {
        @AuraEnabled public Id recordId;
        @AuraEnabled public String recordName;
        @AuraEnabled public String objectType;
        @AuraEnabled public String details;
        @AuraEnabled public String iconName;
        @AuraEnabled public Integer confidence;
        
        public MatchResult(Id id, String name, String type, String details, String icon, Integer conf) {
            this.recordId = id;
            this.recordName = name;
            this.objectType = type;
            this.details = details;
            this.iconName = icon;
            this.confidence = conf;
        }

        public Integer compareTo(Object compareTo) {
            MatchResult other = (MatchResult) compareTo;
            // Sort descending by confidence
            if (this.confidence > other.confidence) return -1;
            if (this.confidence < other.confidence) return 1;
            return 0;
        }
    }
    
    /**
     * Find smart matches for a given email
     */
    public static List<MatchResult> findMatches(String senderEmail, String senderName, String subject) {
        List<MatchResult> matches = new List<MatchResult>();
        Set<Id> matchedIds = new Set<Id>();
        
        if (String.isBlank(senderEmail)) return matches;
        
        // 1. Exact Email Match (Contact/Lead)
        findEmailMatches(senderEmail, matches, matchedIds);
        
        // 2. Domain Match (Account)
        String domain = extractDomain(senderEmail);
        if (String.isNotBlank(domain)) {
            findDomainMatches(domain, matches, matchedIds);
        }
        
        // 3. Name Match (Contact/Lead) - if no exact email match
        if (String.isNotBlank(senderName) && matches.isEmpty()) {
            findNameMatches(senderName, matches, matchedIds);
        }
        
        // Sort by confidence desc
        matches.sort();
        
        return matches;
    }
    
    private static void findEmailMatches(String email, List<MatchResult> matches, Set<Id> matchedIds) {
        // Search Contacts
        for (Contact c : [SELECT Id, Name, Account.Name, Email FROM Contact WHERE Email = :email WITH USER_MODE LIMIT 5]) {
            if (!matchedIds.contains(c.Id)) {
                matches.add(new MatchResult(
                    c.Id, 
                    c.Name, 
                    'Contact', 
                    'Exact email match • ' + (c.Account.Name != null ? c.Account.Name : ''), 
                    'standard:contact', 
                    CONFIDENCE_EXACT_EMAIL
                ));
                matchedIds.add(c.Id);
            }
        }
        
        // Search Leads
        for (Lead l : [SELECT Id, Name, Company, Email FROM Lead WHERE Email = :email AND IsConverted = false WITH USER_MODE LIMIT 5]) {
            if (!matchedIds.contains(l.Id)) {
                matches.add(new MatchResult(
                    l.Id, 
                    l.Name, 
                    'Lead', 
                    'Exact email match • ' + (l.Company != null ? l.Company : ''), 
                    'standard:lead', 
                    CONFIDENCE_EXACT_EMAIL
                ));
                matchedIds.add(l.Id);
            }
        }
    }
    
    private static void findDomainMatches(String domain, List<MatchResult> matches, Set<Id> matchedIds) {
        // Exclude public domains if setting is enabled (uses centralized settings)
        if (AISyncSettingsService.excludePublicDomains() && AISyncSettingsService.isPublicDomain(domain)) {
            return;
        }
        
        String domainSearch = '%' + domain + '%';
        
        // Search Accounts by Website or Email domain
        // Note: This is a simple implementation. In a real scenario, we might use SOSL or more complex logic
        for (Account a : [SELECT Id, Name, Website FROM Account WHERE Website LIKE :domainSearch WITH USER_MODE LIMIT 5]) {
            if (!matchedIds.contains(a.Id)) {
                matches.add(new MatchResult(
                    a.Id, 
                    a.Name, 
                    'Account', 
                    'Domain match (' + domain + ')', 
                    'standard:account', 
                    CONFIDENCE_DOMAIN
                ));
                matchedIds.add(a.Id);
            }
        }
    }
    
    private static void findNameMatches(String name, List<MatchResult> matches, Set<Id> matchedIds) {
        String nameSearch = '%' + name + '%';
        
        for (Contact c : [SELECT Id, Name, Account.Name FROM Contact WHERE Name LIKE :nameSearch WITH USER_MODE LIMIT 3]) {
            if (!matchedIds.contains(c.Id)) {
                matches.add(new MatchResult(
                    c.Id, 
                    c.Name, 
                    'Contact', 
                    'Name similarity match', 
                    'standard:contact', 
                    CONFIDENCE_NAME_MATCH
                ));
                matchedIds.add(c.Id);
            }
        }
    }
    
    private static String extractDomain(String email) {
        if (String.isBlank(email) || !email.contains('@')) return null;
        return email.substringAfter('@');
    }
}