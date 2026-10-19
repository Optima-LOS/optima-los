/**
 * One-time move of Application_Document__c rows onto standard Document Checklist Items.
 * Run from anonymous Apex: OptimaChecklistMigration.run(); Applications that already have
 * checklist items are skipped, so it is safe to re-run.
 */
public without sharing class OptimaChecklistMigration {

    private static final Map<String, String> STATUS = new Map<String, String>{
        'Pending' => 'New',
        'Uploaded' => 'Pending',
        'Verified' => 'Accepted',
        'Rejected' => 'Rejected'
    };

    public static Integer run() {
        Map<String, Id> productDocByKey = new Map<String, Id>();
        Map<String, String> helpByKey = new Map<String, String>();
        for (Product_Document__c pd : [
            SELECT Id, Document_Code__c, Help_EN__c, Product__r.ProductCode FROM Product_Document__c WHERE Product__c != NULL
        ]) {
            String key = pd.Product__r.ProductCode + '|' + pd.Document_Code__c;
            productDocByKey.put(key, pd.Id);
            helpByKey.put(key, pd.Help_EN__c);
        }
        Map<String, Id> categoryByCode = new Map<String, Id>();
        for (DocumentCategory c : [SELECT Id, DeveloperName FROM DocumentCategory]) {
            categoryByCode.put(c.DeveloperName, c.Id);
        }
        Set<Id> migrated = new Set<Id>();
        for (DocumentChecklistItem i : [
            SELECT ParentRecordId FROM DocumentChecklistItem WHERE ParentRecordId IN (SELECT Id FROM Application_Form__c)
        ]) {
            migrated.add(i.ParentRecordId);
        }

        List<DocumentChecklistItem> items = new List<DocumentChecklistItem>();
        for (Application_Document__c d : [
            SELECT Name, Application_Form__c, Application_Form__r.Product_Code__c, Applicant__c, Document_Code__c, Status__c,
                Required__c, Sort_Order__c, File_Name__c, Content_Document_Id__c, Uploaded_Date__c, Reviewer_Comments__c
            FROM Application_Document__c
        ]) {
            if (migrated.contains(d.Application_Form__c)) {
                continue;
            }
            String key = d.Application_Form__r.Product_Code__c + '|' + d.Document_Code__c;
            items.add(new DocumentChecklistItem(
                Name = d.Name,
                ParentRecordId = d.Application_Form__c,
                Applicant__c = d.Applicant__c,
                Product_Document__c = productDocByKey.get(key),
                DocumentCategoryId = categoryByCode.get(d.Document_Code__c),
                Document_Code__c = d.Document_Code__c,
                IsRequired = d.Required__c,
                Sort_Order__c = d.Sort_Order__c,
                Instruction = helpByKey.get(key),
                Status = STATUS.containsKey(d.Status__c) ? STATUS.get(d.Status__c) : 'New',
                File_Name__c = d.File_Name__c,
                Content_Document_Id__c = d.Content_Document_Id__c,
                Uploaded_Date__c = d.Uploaded_Date__c,
                Comments = d.Reviewer_Comments__c
            ));
        }
        Database.insert(items, AccessLevel.SYSTEM_MODE);
        return items.size();
    }
}
