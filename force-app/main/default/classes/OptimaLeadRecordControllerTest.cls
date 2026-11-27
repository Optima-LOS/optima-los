@IsTest
private class OptimaLeadRecordControllerTest {

    @TestSetup
    static void setup() {
        Lead l = new Lead(FirstName = 'Ana', LastName = 'Lopez', Company = 'Ana Lopez', Email = 'ana@example.com',
            MobilePhone = '+50370001111', LeadSource = 'Web', DUI_Number__c = '01234567-8',
            Preferred_Language__c = 'es', Product_Interest__c = 'Working Capital Loan');
        Database.insert(l, AccessLevel.SYSTEM_MODE);
        ApplicationForm app = new ApplicationForm(Lead__c = l.Id, Status__c = 'Submitted', Product_Name__c = 'Working Capital Loan',
            Requested_Amount__c = 8000, Term_Months__c = 36, Submitted_Date__c = Datetime.now());
        Database.insert(app, AccessLevel.SYSTEM_MODE);
        l.Latest_Application__c = app.Id;
        Database.update(l, AccessLevel.SYSTEM_MODE);
        Database.insert(new Optima_Email_Verification__c(Email__c = 'ana@example.com', Context__c = 'Registration',
            Language__c = 'es', Status__c = 'Verified', Verified_At__c = Datetime.now().addMinutes(-5),
            Verification_Key_Hash__c = 'a'.repeat(64), Resend_Count__c = 0), AccessLevel.SYSTEM_MODE);
    }

    @IsTest
    static void loadsProfileApplicationsAndJourney() {
        OptimaLosI18n.languageOverride = 'en'; // the assertions check the English text
        Lead l = [SELECT Id FROM Lead LIMIT 1];
        OptimaLeadRecordController.LeadView v = OptimaLeadRecordController.getLead(l.Id);
        Assert.areEqual('Ana Lopez', v.name);
        Assert.areEqual('Spanish', v.language);
        Assert.areEqual('••••7-8', v.duiMasked);
        Assert.isFalse(v.isConverted);
        Assert.isFalse(v.statuses.isEmpty(), 'Lead statuses for the path');
        Assert.areEqual(1, v.applications.size());
        Assert.isTrue(v.applications[0].latest);

        Map<String, OptimaLeadRecordController.JourneyStep> steps = new Map<String, OptimaLeadRecordController.JourneyStep>();
        for (OptimaLeadRecordController.JourneyStep s : v.journey) {
            steps.put(s.key, s);
        }
        Assert.isTrue(steps.get('registered').done);
        Assert.isTrue(steps.get('verified').done, 'Verified email found');
        Assert.isTrue(steps.get('started').done);
        Assert.isTrue(steps.get('submitted').done);
        Assert.isFalse(steps.get('decision').done);
        Assert.isFalse(steps.get('customer').done);
    }

    @IsTest
    static void spanishUserSeesSpanishJourney() {
        OptimaLosI18n.languageOverride = 'es';
        Lead l = [SELECT Id FROM Lead LIMIT 1];
        OptimaLeadRecordController.LeadView v = OptimaLeadRecordController.getLead(l.Id);
        Assert.areEqual('Español', v.language);
        Map<String, OptimaLeadRecordController.JourneyStep> steps = new Map<String, OptimaLeadRecordController.JourneyStep>();
        for (OptimaLeadRecordController.JourneyStep s : v.journey) {
            steps.put(s.key, s);
        }
        Assert.areEqual('Registrado', steps.get('registered').title);
        Assert.areEqual('Desde Web', steps.get('registered').detail);
        Assert.areEqual('Enviada a revisión', steps.get('submitted').title);
        Assert.areEqual('Ahora: Enviada', steps.get('decision').detail);
        Assert.areEqual('Se crea cuando se envía la solicitud', steps.get('customer').detail);

        Database.delete([SELECT Id FROM ApplicationForm], AccessLevel.SYSTEM_MODE);
        Database.delete(l, AccessLevel.SYSTEM_MODE);
        try {
            OptimaLeadRecordController.getLead(l.Id);
            Assert.fail('Expected an error');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e);
        }
    }

    @IsTest
    static void missingLeadIsReported() {
        Lead l = [SELECT Id FROM Lead LIMIT 1];
        Id leadId = l.Id;
        Database.delete([SELECT Id FROM ApplicationForm], AccessLevel.SYSTEM_MODE);
        Database.delete(l, AccessLevel.SYSTEM_MODE);
        try {
            OptimaLeadRecordController.getLead(leadId);
            Assert.fail('Expected an error');
        } catch (AuraHandledException e) {
            Assert.isTrue(true);
        }
        Assert.isNull(OptimaLeadRecordController.mask(' '));
        Assert.areEqual('•••', OptimaLeadRecordController.mask('12'));
    }
}