@IsTest
private class OptimaApplicationRecordControllerTest {

    @TestSetup
    static void setup() {
        System.runAs(new User(Id = UserInfo.getUserId())) {
            User officer = newUser('recofficer');
            User manager = newUser('recmanager');
            User viewer = newUser('recviewer');
            insert new List<User>{ officer, manager, viewer };
            Map<String, Id> ps = new Map<String, Id>();
            for (PermissionSet p : [SELECT Id, Name FROM PermissionSet
                                    WHERE Name IN ('Optima_Loan_Agent_Access', 'Optima_Loan_Officer', 'Optima_Loan_Manager')]) {
                ps.put(p.Name, p.Id);
            }
            insert new List<PermissionSetAssignment>{
                new PermissionSetAssignment(AssigneeId = officer.Id, PermissionSetId = ps.get('Optima_Loan_Agent_Access')),
                new PermissionSetAssignment(AssigneeId = officer.Id, PermissionSetId = ps.get('Optima_Loan_Officer')),
                new PermissionSetAssignment(AssigneeId = manager.Id, PermissionSetId = ps.get('Optima_Loan_Agent_Access')),
                new PermissionSetAssignment(AssigneeId = manager.Id, PermissionSetId = ps.get('Optima_Loan_Manager')),
                new PermissionSetAssignment(AssigneeId = viewer.Id, PermissionSetId = ps.get('Optima_Loan_Agent_Access'))
            };
        }
        Applicant__c applicant = new Applicant__c(Name = 'Jane Doe', First_Name__c = 'Jane', Last_Name__c = 'Doe');
        Database.insert(applicant, AccessLevel.SYSTEM_MODE);
        Application_Form__c app = new Application_Form__c(Status__c = 'In Progress', Product_Name__c = 'Personal Loan',
            Requested_Amount__c = 25000, Term_Months__c = 36, Primary_Applicant__c = applicant.Id, Channel__c = 'Digital Portal',
            Preferred_Language__c = 'en');
        Database.insert(app, AccessLevel.SYSTEM_MODE);
        Database.insert(new DocumentChecklistItem(Name = 'Pay stubs', ParentRecordId = app.Id,
            IsRequired = true, Status = 'New'), AccessLevel.SYSTEM_MODE);
    }

    private static User newUser(String alias) {
        return new User(Alias = alias.left(8), Email = alias + '@example.com', EmailEncodingKey = 'UTF-8', LastName = alias,
            LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/El_Salvador',
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1].Id,
            UserName = 'optima.' + alias + '.' + Datetime.now().getTime() + '@example.com');
    }

    private static User userFor(String alias) {
        return [SELECT Id FROM User WHERE UserName LIKE :('optima.' + alias + '.%') LIMIT 1];
    }

    private static Application_Form__c app() {
        return [SELECT Id, Name, Status__c, Submitted_Date__c, Rejection_Reason__c FROM Application_Form__c WITH SYSTEM_MODE LIMIT 1];
    }

    @IsTest
    static void loadsTheView() {
        OptimaApplicationRecordController.ApplicationView v;
        System.runAs(userFor('recofficer')) {
            v = OptimaApplicationRecordController.getApplication(app().Id);
        }
        Assert.areEqual('In Progress', v.status);
        Assert.areEqual('Jane Doe', v.applicantName);
        Assert.areEqual('English', v.language);
        Assert.areEqual(1, v.missingDocuments.size());
        Assert.areEqual(1, v.documents.size());
        Assert.areEqual('Pay stubs', v.documents[0].name);
        Assert.areEqual(1, v.applicants.size());
        Assert.areEqual('Jane Doe', v.applicants[0].name);
        Assert.areEqual(0, v.verifications.size());
        Assert.isTrue(v.canOfficer);
        Assert.isFalse(v.canManager);
        Assert.isNull(v.officer);
    }

    @IsTest
    static void fullPathOfficerThenManager() {
        Id appId = app().Id;
        System.runAs(userFor('recofficer')) {
            OptimaApplicationRecordController.Result submitted = OptimaApplicationRecordController.changeStatus(appId, 'Submitted', null, null);
            Assert.isTrue(submitted.success, submitted.message);
            Assert.isNotNull(app().Submitted_Date__c, 'Submitted date set');

            OptimaApplicationRecordController.Result blocked = OptimaApplicationRecordController.changeStatus(
                appId, 'Pending Manager Approval', 'Looks good', null);
            Assert.isFalse(blocked.success, 'Required documents must be verified first');
            Assert.isTrue(blocked.message.contains('Pay stubs (Pending)'), blocked.message);
        }
        DocumentChecklistItem payStubs = [SELECT Id FROM DocumentChecklistItem WHERE Name = 'Pay stubs' WITH SYSTEM_MODE];
        payStubs.Status = 'Accepted';
        Database.update(payStubs, AccessLevel.SYSTEM_MODE);
        System.runAs(userFor('recofficer')) {
            OptimaApplicationRecordController.Result approved = OptimaApplicationRecordController.changeStatus(
                appId, 'Pending Manager Approval', 'Looks good', null);
            Assert.isTrue(approved.success, approved.message);
        }
        System.runAs(userFor('recmanager')) {
            OptimaApplicationRecordController.Result fin = OptimaApplicationRecordController.changeStatus(appId, 'Approved', 'OK', 20000);
            Assert.isTrue(fin.success, fin.message);
            OptimaApplicationRecordController.ApplicationView v = OptimaApplicationRecordController.getApplication(appId);
            Assert.areEqual('Approved', v.status);
            Assert.areEqual(20000, v.approvedAmount);
            Assert.areEqual(2, v.history.size());
            Assert.isNotNull(v.officer);
            Assert.isNotNull(v.manager);

            OptimaApplicationRecordController.Result reopen = OptimaApplicationRecordController.changeStatus(appId, 'Under Review', null, null);
            Assert.isFalse(reopen.success, 'Closed applications cannot move');
        }
    }

    @IsTest
    static void rejectNeedsReasonAndRole() {
        Id appId = app().Id;
        System.runAs(userFor('recofficer')) {
            OptimaApplicationRecordController.changeStatus(appId, 'Under Review', null, null);
            Assert.isFalse(OptimaApplicationRecordController.changeStatus(appId, 'Rejected', '', null).success);
            OptimaApplicationRecordController.Result rejected = OptimaApplicationRecordController.changeStatus(appId, 'Rejected', 'Income not verified', null);
            Assert.isTrue(rejected.success, rejected.message);
        }
        Assert.areEqual('Income not verified', app().Rejection_Reason__c);
    }

    @IsTest
    static void nonReviewersCannotChangeStatus() {
        System.runAs(userFor('recviewer')) {
            OptimaApplicationRecordController.Result r = OptimaApplicationRecordController.changeStatus(app().Id, 'Submitted', null, null);
            Assert.isFalse(r.success);
            Assert.isTrue(r.message.contains('Only Loan Officers and Loan Managers'), r.message);
            Assert.isFalse(OptimaApplicationRecordController.changeStatus(app().Id, 'Bogus', null, null).success);
        }
        Assert.areEqual('In Progress', app().Status__c);
    }

    @IsTest
    static void moreInformationViaPath() {
        Id appId = app().Id;
        System.runAs(userFor('recofficer')) {
            OptimaApplicationRecordController.changeStatus(appId, 'Submitted', null, null);
            OptimaApplicationRecordController.Result r = OptimaApplicationRecordController.changeStatus(
                appId, 'More Information Required', 'Bank statement', null);
            Assert.isTrue(r.success, r.message);
        }
        Assert.areEqual('More Information Required', app().Status__c);
    }

    @IsTest
    static void unknownRecordThrows() {
        Application_Form__c a = app();
        Database.delete(a, AccessLevel.SYSTEM_MODE);
        try {
            OptimaApplicationRecordController.getApplication(a.Id);
            Assert.fail('Expected an error');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e.getMessage());
        }
    }

    @IsTest
    static void historyAndLabels() {
        Assert.areEqual(0, OptimaApplicationRecordController.getHistory(app().Id).size(), 'Field history is not written in tests');
        OptimaApplicationRecordController.FieldChange c = OptimaApplicationRecordController.toChange(
            'x', 'Status__c', 'In Progress', 'Submitted', 'Guest', Datetime.now());
        Assert.areEqual('Status', c.fieldLabel);
        Assert.areEqual('Submitted', c.newValue);
        Assert.areEqual('Record created', OptimaApplicationRecordController.labelFor('created'));
        Assert.areEqual('Unknown__c', OptimaApplicationRecordController.labelFor('Unknown__c'));
        OptimaApplicationRecordController.ApplicationView v = OptimaApplicationRecordController.getApplication(app().Id);
        Assert.isNotNull(v.createdDate);
        Assert.isNotNull(v.createdByName);
    }

    @IsTest
    static void documentReviewByRole() {
        Id appId = app().Id;
        DocumentChecklistItem withFile = new DocumentChecklistItem(Name = 'Bank statement', ParentRecordId = appId,
            IsRequired = true, Status = 'Pending', Content_Document_Id__c = '069000000000001AAA');
        Database.insert(withFile, AccessLevel.SYSTEM_MODE);
        Id noFileId = [SELECT Id FROM DocumentChecklistItem WHERE Name = 'Pay stubs' WITH SYSTEM_MODE].Id;

        System.runAs(userFor('recviewer')) {
            Assert.isFalse(OptimaApplicationRecordController.reviewDocument(withFile.Id, 'Verified', null).success, 'Viewers cannot review');
        }
        System.runAs(userFor('recofficer')) {
            Assert.isFalse(OptimaApplicationRecordController.reviewDocument(noFileId, 'Verified', null).success, 'No file to verify');
            Assert.isFalse(OptimaApplicationRecordController.reviewDocument(withFile.Id, 'Rejected', ' ').success, 'Reason required');
            Assert.isFalse(OptimaApplicationRecordController.reviewDocument(withFile.Id, 'Maybe', null).success);
            Assert.isTrue(OptimaApplicationRecordController.reviewDocument(withFile.Id, 'Rejected', 'Blurry').success);
            Assert.isTrue(OptimaApplicationRecordController.reviewDocument(withFile.Id, 'Verified', null).success);
            OptimaApplicationRecordController.ApplicationView v = OptimaApplicationRecordController.getApplication(appId);
            Assert.isFalse(v.emailVerified);
            Assert.isFalse(v.borrowerProfileComplete);
        }
        DocumentChecklistItem saved = [
            SELECT Status, ValidatedById, ValidationDateTime FROM DocumentChecklistItem WHERE Id = :withFile.Id WITH SYSTEM_MODE
        ];
        Assert.areEqual('Accepted', saved.Status);
        Assert.isNotNull(saved.ValidatedById);
        Assert.isNotNull(saved.ValidationDateTime);
    }

    @IsTest
    static void documentChecksComeFromProductRules() {
        Application_Form__c form = app();
        Product_Document__c productDoc = new Product_Document__c(Name = 'DUI (front)', Document_Code__c = 'DUI_Front');
        Database.insert(productDoc, AccessLevel.SYSTEM_MODE);
        Database.insert(new List<Document_Verification_Rule__c>{
            new Document_Verification_Rule__c(Name = 'Name Matches', Product_Document__c = productDoc.Id,
                Compare_With__c = 'First_Name__c;Last_Name__c', Mismatch_Reason__c = 'Name does not match', Sort_Order__c = 1),
            new Document_Verification_Rule__c(Name = 'Clear and Not Expired', Product_Document__c = productDoc.Id,
                Required_to_Verify__c = false, Sort_Order__c = 2),
            new Document_Verification_Rule__c(Name = 'Retired', Product_Document__c = productDoc.Id, Active__c = false)
        }, AccessLevel.SYSTEM_MODE);
        DocumentChecklistItem item = new DocumentChecklistItem(Name = 'DUI (front)', ParentRecordId = form.Id,
            Product_Document__c = productDoc.Id, IsRequired = true, Status = 'Pending', Sort_Order__c = 0);
        Database.insert(item, AccessLevel.SYSTEM_MODE);

        OptimaApplicationRecordController.ApplicationView v = OptimaApplicationRecordController.getApplication(form.Id);
        OptimaApplicationRecordController.DocumentItem doc = v.documents[0];
        Assert.areEqual(item.Id, doc.id);
        Assert.areEqual('Uploaded', doc.status);
        Assert.areEqual(2, doc.checks.size(), 'Inactive rules are skipped');
        Assert.areEqual('Name Matches', doc.checks[0].label);
        Assert.isTrue(String.isNotBlank(doc.checks[0].expected), 'Expected value comes from the applicant');
        Assert.areEqual('Name does not match', doc.checks[0].mismatchReason);
        Assert.isFalse(doc.checks[1].required);
        Assert.areEqual('Clear and Not Expired failed', doc.checks[1].mismatchReason);
        Assert.areEqual(2, v.documentsRequired);
        Assert.areEqual(1, v.documentsUploaded);
    }

    @IsTest
    static void checklistHelpers() {
        Assert.areEqual('••••678', OptimaDocumentChecklistService.mask('012345678'));
        Assert.areEqual('•••', OptimaDocumentChecklistService.mask('12'));
        Assert.areEqual(new List<String>{ 'a__c', 'b__c' }, OptimaDocumentChecklistService.splitFields(' A__c; ,B__c'));
        Assert.areEqual('Verified', OptimaDocumentChecklistService.uiStatus('Accepted'));
        Assert.areEqual('Odd', OptimaDocumentChecklistService.uiStatus('Odd'));
        Applicant__c a = new Applicant__c(First_Name__c = 'Ana', Date_of_Birth__c = Date.newInstance(1990, 1, 2), Monthly_Income__c = 1500);
        String expected = OptimaDocumentChecklistService.expectedValue(a, 'First_Name__c, Date_of_Birth__c, Monthly_Income__c, Nope__c',
            Schema.SObjectType.Applicant__c.fields.getMap());
        Assert.isTrue(expected.startsWith('Ana '), expected);
    }
}