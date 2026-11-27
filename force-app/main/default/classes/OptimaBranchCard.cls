/**
 * One branch as a card for Olivia's chat (adaptive response "rich choice" carousel): name, short description,
 * photo and Google Maps link. Returned in the branches output of Find Nearest Optima Branch.
 */
public class OptimaBranchCard {
    @AuraEnabled
    public String title;
    @AuraEnabled
    public String description;
    @AuraEnabled
    public String imageUrl;
    @AuraEnabled
    public String linkUrl;
    @AuraEnabled
    public String linkTitle;
}