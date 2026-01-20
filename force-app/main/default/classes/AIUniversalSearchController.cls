public with sharing class AIUniversalSearchController {
    
    public class SearchResult {
        @AuraEnabled public Id recordId;
        @AuraEnabled public String name;
        @AuraEnabled public String objectType;
        @AuraEnabled public String details;
        @AuraEnabled public String iconName;
        
        public SearchResult(Id id, String name, String type, String details, String icon) {
            this.recordId = id;
            this.name = name;
            this.objectType = type;
            this.details = details;
            this.iconName = icon;
        }
    }
    
    /**
     * Search for records across multiple objects using SOSL
     * @param searchTerm - The search query
     * @return List of SearchResult objects
     */
    @AuraEnabled(cacheable=true)
    public static List<SearchResult> searchRecords(String searchTerm) {
        List<SearchResult> results = new List<SearchResult>();
        
        if (String.isBlank(searchTerm) || searchTerm.length() < 2) {
            return results;
        }
        
        String searchQuery = 'FIND \'' + String.escapeSingleQuotes(searchTerm) + '*\' IN ALL FIELDS ' + 
            'RETURNING ' + 
            'Account(Id, Name, Industry, Type LIMIT 5), ' + 
            'Contact(Id, Name, Email, Account.Name LIMIT 5), ' + 
            'Opportunity(Id, Name, StageName, CloseDate LIMIT 5), ' + 
            'Case(Id, CaseNumber, Subject, Status LIMIT 5)';
            
        try {
            List<List<SObject>> searchResults = Search.query(searchQuery);
            
            // Process Accounts
            if (!searchResults[0].isEmpty()) {
                for (Account a : (List<Account>)searchResults[0]) {
                    results.add(new SearchResult(
                        a.Id, 
                        a.Name, 
                        'Account', 
                        (a.Industry != null ? a.Industry : '') + (a.Type != null ? ' • ' + a.Type : ''), 
                        'standard:account'
                    ));
                }
            }
            
            // Process Contacts
            if (!searchResults[1].isEmpty()) {
                for (Contact c : (List<Contact>)searchResults[1]) {
                    results.add(new SearchResult(
                        c.Id, 
                        c.Name, 
                        'Contact', 
                        (c.Email != null ? c.Email : '') + (c.Account.Name != null ? ' • ' + c.Account.Name : ''), 
                        'standard:contact'
                    ));
                }
            }
            
            // Process Opportunities
            if (!searchResults[2].isEmpty()) {
                for (Opportunity o : (List<Opportunity>)searchResults[2]) {
                    results.add(new SearchResult(
                        o.Id, 
                        o.Name, 
                        'Opportunity', 
                        o.StageName + (o.CloseDate != null ? ' • ' + o.CloseDate.format() : ''), 
                        'standard:opportunity'
                    ));
                }
            }
            
            // Process Cases
            if (!searchResults[3].isEmpty()) {
                for (Case c : (List<Case>)searchResults[3]) {
                    results.add(new SearchResult(
                        c.Id, 
                        c.CaseNumber, 
                        'Case', 
                        c.Subject + ' • ' + c.Status, 
                        'standard:case'
                    ));
                }
            }
            
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'SOSL Search Error: ' + e.getMessage());
            throw new AuraHandledException('Search failed: ' + e.getMessage());
        }
        
        return results;
    }
}