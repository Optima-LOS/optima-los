@IsTest
private class OptimaApplicantRecordControllerTest {

    @TestSetup
    static void setup() {
        Application_Form__c app = new Application_Form__c(Status__c = 'Submitted', Product_Name__c = 'Seasonal Loan');
        Database.insert(app, AccessLevel.SYSTEM_MODE);
        Applicant__c a = new Applicant__c(Name = 'Suraj L', First_Name__c = 'Suraj', Last_Name__c = 'L',
            Applicant_Type__c = 'Primary', Email__c = 'suraj@example.com', Mobile_Phone__c = '7410865209',
            Date_of_Birth__c = Date.today().addYears(-30), DUI_Number__c = '01234567-8', NIT_Number__c = '0614-123456-101-2',
            Department__c = 'San_Salvador', Preferred_Language__c = 'es', Monthly_Income__c = 1500,
            Application_Form__c = app.Id);
        Database.insert(a, AccessLevel.SYSTEM_MODE);
        Database.insert(new DocumentChecklistItem(Name = 'ID document (front)', ParentRecordId = app.Id,
            Applicant__c = a.Id, IsRequired = true, Status = 'Pending', File_Name__c = 'id.jpg'), AccessLevel.SYSTEM_MODE);
    }

    private static Applicant__c applicant() {
        return [SELECT Id FROM Applicant__c WITH SYSTEM_MODE LIMIT 1];
    }

    @IsTest
    static void loadsMaskedProfile() {
        OptimaApplicantRecordController.ApplicantView v = OptimaApplicantRecordController.getApplicant(applicant().Id);
        Assert.areEqual('Suraj L', v.name);
        Assert.areEqual(30, v.age);
        Assert.areEqual('Spanish', v.language);
        Assert.areEqual('San Salvador', v.department);
        Assert.areEqual('••••7-8', v.duiMasked);
        Assert.isFalse(v.duiMasked.contains('01234567'), 'DUI is masked');
        Assert.areEqual('Submitted', v.applicationStatus);
        Assert.areEqual(1, v.documents.size());
    }

    @IsTest
    static void revealNeedsFieldAccess() {
        Id applicantId = applicant().Id;
        User noAccess;
        System.runAs(new User(Id = UserInfo.getUserId())) {
            noAccess = new User(Alias = 'noid', Email = 'noid@example.com', EmailEncodingKey = 'UTF-8', LastName = 'NoId',
                LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/El_Salvador',
                ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1].Id,
                UserName = 'optima.noid.' + Datetime.now().getTime() + '@example.com');
            insert noAccess;
        }
        System.runAs(noAccess) {
            try {
                OptimaApplicantRecordController.revealIdentity(applicantId);
                Assert.fail('Users without field access must not see identity numbers');
            } catch (AuraHandledException e) {
                Assert.isNotNull(e.getMessage());
            }
        }
    }

    @IsTest
    static void maskHandlesShortAndBlank() {
        Assert.isNull(OptimaApplicantRecordController.mask(' '));
        Assert.areEqual('•••', OptimaApplicantRecordController.mask('12'));
    }

    @IsTest
    static void missingApplicantThrows() {
        Applicant__c a = applicant();
        Database.delete(a, AccessLevel.SYSTEM_MODE);
        try {
            OptimaApplicantRecordController.getApplicant(a.Id);
            Assert.fail('Expected an error');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e.getMessage());
        }
    }
}
