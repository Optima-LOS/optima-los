@IsTest
private class OptimaDocumentRequirementServiceTest {

    @TestSetup
    static void setup() {
        List<ApplicationForm> forms = new List<ApplicationForm>{
            new ApplicationForm(Status__c = 'Under Review', Product_Name__c = 'Home Improvement Loan'),
            new ApplicationForm(Status__c = 'Approved', Product_Name__c = 'Closed Loan')
        };
        Database.insert(forms, AccessLevel.SYSTEM_MODE);
        Database.insert(new List<DocumentChecklistItem>{
            new DocumentChecklistItem(Name = 'Proof of address', ParentRecordId = forms[0].Id, IsRequired = false, Status = 'New'),
            new DocumentChecklistItem(Name = 'Proof of address', ParentRecordId = forms[1].Id, IsRequired = false, Status = 'New')
        }, AccessLevel.SYSTEM_MODE);
    }

    private static DocumentChecklistItem doc(String status) {
        Id appId = [SELECT Id FROM ApplicationForm WHERE Status__c = :status LIMIT 1].Id;
        return [SELECT Id, IsRequired FROM DocumentChecklistItem WHERE ParentRecordId = :appId LIMIT 1];
    }

    private static void grantOfficer() {
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Id ps = [SELECT Id FROM PermissionSet WHERE Name = 'Optima_Loan_Officer'].Id;
            if ([SELECT COUNT() FROM PermissionSetAssignment WHERE AssigneeId = :UserInfo.getUserId() AND PermissionSetId = :ps] == 0) {
                insert new PermissionSetAssignment(AssigneeId = UserInfo.getUserId(), PermissionSetId = ps);
            }
        }
    }

    @IsTest
    static void reviewerMakesAnOptionalDocumentRequiredAndBack() {
        grantOfficer();
        Id docId = doc('Under Review').Id;

        OptimaDocumentRequirementService.Result made = OptimaDocumentRequirementService.setRequired(docId, true);
        Assert.isTrue(made.success, made.message);
        DocumentChecklistItem required = [SELECT Id, Name, IsRequired, ParentRecordId FROM DocumentChecklistItem WHERE Id = :made.documentId];
        Assert.isTrue(required.IsRequired);
        Assert.areEqual('Proof of address', required.Name, 'Copied as is');
        Assert.areEqual(0, [SELECT COUNT() FROM DocumentChecklistItem WHERE Id = :docId], 'Old item replaced');

        OptimaDocumentRequirementService.Result undone = OptimaDocumentRequirementService.setRequired(made.documentId, false);
        Assert.isTrue(undone.success, undone.message);
        Assert.isFalse([SELECT IsRequired FROM DocumentChecklistItem WHERE Id = :undone.documentId].IsRequired);
    }

    @IsTest
    static void uploadedDocumentsAreNotReplaced() {
        grantOfficer();
        Id docId = doc('Under Review').Id;
        Database.update(new DocumentChecklistItem(Id = docId, Content_Document_Id__c = '069000000000001AAA'), AccessLevel.SYSTEM_MODE);
        OptimaDocumentRequirementService.Result r = OptimaDocumentRequirementService.setRequired(docId, true);
        Assert.isFalse(r.success);
        Assert.isTrue(r.message.contains('already uploaded'), r.message);
    }

    @IsTest
    static void closedApplicationsCannotChange() {
        grantOfficer();
        OptimaDocumentRequirementService.Result r = OptimaDocumentRequirementService.setRequired(doc('Approved').Id, true);
        Assert.isFalse(r.success);
        Assert.isTrue(r.message.contains('Approved'), r.message);
    }

    @IsTest
    static void onlyReviewersCanChange() {
        // A user without the Loan Officer or Loan Manager permission.
        User viewer = new User(Alias = 'viewer', Email = 'viewer@example.com', EmailEncodingKey = 'UTF-8', LastName = 'Viewer',
            LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/El_Salvador',
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'System Administrator' LIMIT 1].Id,
            UserName = 'optima.viewer.' + Datetime.now().getTime() + '@example.com');
        insert viewer;
        Id docId = doc('Under Review').Id;
        System.runAs(viewer) {
            OptimaDocumentRequirementService.Result r = OptimaDocumentRequirementService.setRequired(docId, true);
            Assert.isFalse(r.success);
            Assert.isTrue(r.message.contains('Only loan reviewers'), r.message);
        }
        Assert.isFalse([SELECT IsRequired FROM DocumentChecklistItem WHERE Id = :docId].IsRequired, 'Unchanged');
    }

    @IsTest
    static void spanishReviewerGetsSpanishMessages() {
        OptimaLosI18n.languageOverride = 'es';
        grantOfficer();
        OptimaDocumentRequirementService.Result closed = OptimaDocumentRequirementService.setRequired(doc('Approved').Id, true);
        Assert.isFalse(closed.success);
        Assert.isTrue(closed.message.contains('Aprobada'), closed.message);
        OptimaDocumentRequirementService.Result made = OptimaDocumentRequirementService.setRequired(doc('Under Review').Id, true);
        Assert.isTrue(made.success, made.message);
        Assert.isTrue(made.message.contains('ahora es obligatorio para'), made.message);
    }
}
