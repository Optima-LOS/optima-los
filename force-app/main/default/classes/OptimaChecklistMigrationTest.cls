@IsTest
private class OptimaChecklistMigrationTest {

    @IsTest
    static void movesDocumentsOnce() {
        Application_Form__c app = new Application_Form__c(Status__c = 'In Progress', Product_Name__c = 'Seasonal Loan');
        Database.insert(app, AccessLevel.SYSTEM_MODE);
        Database.insert(new List<Application_Document__c>{
            new Application_Document__c(Name = 'ID document (front)', Application_Form__c = app.Id, Document_Code__c = 'DUI_Front',
                Required__c = true, Status__c = 'Uploaded', Content_Document_Id__c = '069000000000001AAA'),
            new Application_Document__c(Name = 'Proof of address', Application_Form__c = app.Id, Document_Code__c = 'Proof_of_Address',
                Required__c = false, Status__c = 'Rejected', Reviewer_Comments__c = 'Blurry')
        }, AccessLevel.SYSTEM_MODE);

        Assert.areEqual(2, OptimaChecklistMigration.run());
        Assert.areEqual(0, OptimaChecklistMigration.run(), 'Already migrated applications are skipped');

        Map<String, DocumentChecklistItem> byCode = new Map<String, DocumentChecklistItem>();
        for (DocumentChecklistItem i : [SELECT Document_Code__c, Status, IsRequired, Comments FROM DocumentChecklistItem WHERE ParentRecordId = :app.Id]) {
            byCode.put(i.Document_Code__c, i);
        }
        Assert.areEqual('Pending', byCode.get('DUI_Front').Status);
        Assert.areEqual('Rejected', byCode.get('Proof_of_Address').Status);
        Assert.areEqual('Blurry', byCode.get('Proof_of_Address').Comments);
        Assert.isFalse(byCode.get('Proof_of_Address').IsRequired);
    }
}
