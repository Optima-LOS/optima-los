@IsTest
private class OptimaApplicantRecordControllerTest {

    @TestSetup
    static void setup() {
        ApplicationForm app = new ApplicationForm(Status__c = 'Submitted', Product_Name__c = 'Seasonal Loan');
        Database.insert(app, AccessLevel.SYSTEM_MODE);
        Applicant a = new Applicant(FirstName = 'Suraj', LastName = 'L',
            Role = 'Primary Applicant', Email = 'suraj@example.com', Phone = '7410865209',
            BirthDate = Date.today().addYears(-30), DUI_Number__c = '01234567-8', NIT_Number__c = '0614-123456-101-2',
            Department__c = 'San_Salvador', Preferred_Language__c = 'es', Monthly_Income__c = 1500,
            ApplicationFormId = app.Id);
        Database.insert(a, AccessLevel.SYSTEM_MODE);
        Database.insert(new DocumentChecklistItem(Name = 'ID document (front)', ParentRecordId = app.Id,
            Application_Applicant__c = a.Id, IsRequired = true, Status = 'Pending', File_Name__c = 'id.jpg'), AccessLevel.SYSTEM_MODE);
    }

    private static Applicant applicant() {
        return [SELECT Id FROM Applicant WITH SYSTEM_MODE LIMIT 1];
    }

    @IsTest
    static void loadsMaskedProfile() {
        OptimaLosI18n.languageOverride = 'en'; // the assertions check the English labels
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
    static void spanishUserSeesSpanishLanguageName() {
        OptimaLosI18n.languageOverride = 'es';
        OptimaApplicantRecordController.ApplicantView v = OptimaApplicantRecordController.getApplicant(applicant().Id);
        Assert.areEqual('Español', v.language);
        Applicant a = applicant();
        Database.delete(a, AccessLevel.SYSTEM_MODE);
        try {
            OptimaApplicantRecordController.getApplicant(a.Id);
            Assert.fail('Expected an error');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e);
        }
    }

    @IsTest
    static void revealNeedsFieldAccess() {
        Id applicantId = applicant().Id;
        User noAccess;
        System.runAs(new User(Id = UserInfo.getUserId())) {
            noAccess = new User(Alias = 'noid', Email = 'noid@example.com', EmailEncodingKey = 'UTF-8', LastName = 'NoId',
                LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/El_Salvador',
                ProfileId = [SELECT Id FROM Profile WHERE Name IN ('Standard User', 'Usuario estándar') LIMIT 1].Id,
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
        Applicant a = applicant();
        Database.delete(a, AccessLevel.SYSTEM_MODE);
        try {
            OptimaApplicantRecordController.getApplicant(a.Id);
            Assert.fail('Expected an error');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e.getMessage());
        }
    }
}