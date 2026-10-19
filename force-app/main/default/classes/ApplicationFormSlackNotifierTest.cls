@IsTest
private class ApplicationFormSlackNotifierTest {

    // Captures every Slack request body sent by the background job.
    private class SlackMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            BODIES.add(req.getBody());
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"ok":true,"ts":"1"}');
            return res;
        }
    }
    private static final List<String> BODIES = new List<String>();

    @TestSetup
    static void setup() {
        Applicant__c applicant = new Applicant__c(Name = 'Jane Doe', First_Name__c = 'Jane', Last_Name__c = 'Doe',
            DUI_Number__c = '01234567-8', Email__c = 'jane@example.com');
        Database.insert(applicant, AccessLevel.SYSTEM_MODE);

        List<Application_Form__c> apps = new List<Application_Form__c>();
        for (String product : new List<String>{ 'Officer', 'Final', 'Reject', 'Info', 'Quiet' }) {
            apps.add(new Application_Form__c(Status__c = 'Under Review', Product_Name__c = product,
                Requested_Amount__c = 25000, Primary_Applicant__c = applicant.Id));
        }
        Database.insert(apps, AccessLevel.SYSTEM_MODE);
    }

    private static Application_Form__c app(String product) {
        return [SELECT Id, Name FROM Application_Form__c WHERE Product_Name__c = :product WITH SYSTEM_MODE];
    }

    private static String bodyFor(String appNumber) {
        return bodyFor(appNumber, '');
    }

    private static String bodyFor(String appNumber, String title) {
        for (String body : BODIES) {
            if (body.contains(appNumber) && body.contains(title)) {
                return body;
            }
        }
        return 'no message for ' + appNumber + ' ' + title + ' in ' + BODIES;
    }

    @IsTest
    static void eachDecisionPostsOneStyledMessage() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        SlackNotificationService.sendInTests = true;
        Application_Form__c officer = app('Officer'), fin = app('Final'), rej = app('Reject'), info = app('Info');

        Test.startTest();
        Database.update(new List<Application_Form__c>{
            new Application_Form__c(Id = officer.Id, Status__c = 'Pending Manager Approval', Officer_Comments__c = 'Income verified'),
            new Application_Form__c(Id = fin.Id, Status__c = 'Approved', Approved_Amount__c = 20000),
            new Application_Form__c(Id = rej.Id, Status__c = 'Rejected', Rejection_Reason__c = 'Income not verified'),
            new Application_Form__c(Id = info.Id, Status__c = 'More Information Required', Information_Requested__c = 'Pay stubs')
        }, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Assert.areEqual(4, BODIES.size(), 'One message per decision');

        String o = bodyFor(officer.Name);
        Assert.isTrue(o.contains(':information_source: Loan Application Ready for Manager Approval'), o);
        Assert.isTrue(o.contains('Income verified'), o);
        Assert.isTrue(o.contains('*Applicant*\\nJane Doe'), o);
        Assert.isTrue(o.contains('*Status*\\nPending Manager Approval'), o);
        Assert.isTrue(o.contains('*Reviewed by*'), o);
        Assert.isTrue(o.contains('*Record*\\n' + URL.getOrgDomainUrl().toExternalForm() + '/' + officer.Id), o);

        String f = bodyFor(fin.Name);
        Assert.isTrue(f.contains(':white_check_mark: Loan Application Approved'), f);
        Assert.isTrue(f.contains('*Approved amount*\\n20,000'), f);

        String r = bodyFor(rej.Name);
        Assert.isTrue(r.contains(':rotating_light: Loan Application Rejected'), r);
        Assert.isTrue(r.contains('Income not verified'), r);

        String i = bodyFor(info.Name);
        Assert.isTrue(i.contains(':warning: Additional Information Required'), i);
        Assert.isTrue(i.contains('Pay stubs'), i);

        for (String body : BODIES) {
            Assert.isFalse(body.contains('01234567-8'), 'No identity number in Slack');
            Assert.isFalse(body.contains('jane@example.com'), 'No contact data in Slack');
        }
    }

    @IsTest
    static void submissionAndResubmissionPost() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        SlackNotificationService.sendInTests = true;
        Application_Form__c a = app('Officer'), b = app('Info');
        Database.update(new List<Application_Form__c>{
            new Application_Form__c(Id = a.Id, Status__c = 'In Progress'),
            new Application_Form__c(Id = b.Id, Status__c = 'More Information Required', Information_Requested__c = 'Bank statement')
        }, AccessLevel.SYSTEM_MODE);

        Test.startTest();
        Database.update(new List<Application_Form__c>{
            new Application_Form__c(Id = a.Id, Status__c = 'Submitted'),
            new Application_Form__c(Id = b.Id, Status__c = 'Submitted')
        }, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        String submitted = bodyFor(a.Name, 'New Loan Application Submitted');
        Assert.isTrue(submitted.contains('*Requested amount*\\n25,000'), submitted);
        Assert.isTrue(submitted.contains('*Product*\\n'), 'Product is shown: ' + submitted);
        Assert.isFalse(submitted.contains('*Reviewed by*'), 'No reviewer on a submission: ' + submitted);
        Assert.isTrue(bodyFor(b.Name, 'Loan Application Resubmitted').contains('Bank statement'), bodyFor(b.Name, 'Loan Application Resubmitted'));
    }

    @IsTest
    static void noMessageWithoutARelevantStatusChange() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        SlackNotificationService.sendInTests = true;
        Application_Form__c quiet = app('Quiet');

        Test.startTest();
        Database.update(new Application_Form__c(Id = quiet.Id, Requested_Amount__c = 30000), AccessLevel.SYSTEM_MODE);
        Database.update(new Application_Form__c(Id = quiet.Id, Status__c = 'In Progress'), AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Assert.areEqual(0, BODIES.size(), 'Field edits and non-decision statuses send nothing');
    }

    @IsTest
    static void slackProblemNeverBlocksTheSave() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        SlackNotificationService.sendInTests = true;
        Application_Form__c rej = app('Reject');
        ApplicationFormSlackNotifier.forceFailure = true;

        Test.startTest();
        Database.SaveResult result = Database.update(
            new Application_Form__c(Id = rej.Id, Status__c = 'Rejected', Rejection_Reason__c = 'Test'), AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Assert.isTrue(result.isSuccess(), 'Save succeeds even when notifying fails');
        Assert.areEqual('Rejected', [SELECT Status__c FROM Application_Form__c WHERE Id = :rej.Id WITH SYSTEM_MODE].Status__c);
        Assert.areEqual(0, BODIES.size());
    }

    @IsTest
    static void failedSaveSendsNothing() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        SlackNotificationService.sendInTests = true;
        Application_Form__c rej = app('Reject');

        Test.startTest();
        // Invalid restricted picklist value: the save fails, so nothing may be posted.
        Database.SaveResult result = Database.update(
            new Application_Form__c(Id = rej.Id, Status__c = 'Not A Status'), false, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Assert.isFalse(result.isSuccess());
        Assert.areEqual(0, BODIES.size());
    }

    @IsTest
    static void reviewServiceDecisionPostsExactlyOnce() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        SlackNotificationService.sendInTests = true;
        Application_Form__c officerApp = app('Officer');

        User officer;
        System.runAs(new User(Id = UserInfo.getUserId())) {
            officer = new User(
                Alias = 'offcr', Email = 'officer@example.com', EmailEncodingKey = 'UTF-8', LastName = 'Officer',
                LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/El_Salvador',
                ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1].Id,
                UserName = 'slack.officer.' + Datetime.now().getTime() + '@example.com');
            insert officer;
            List<PermissionSetAssignment> psa = new List<PermissionSetAssignment>();
            for (PermissionSet ps : [SELECT Id FROM PermissionSet WHERE Name IN ('Optima_Loan_Agent_Access', 'Optima_Loan_Officer')]) {
                psa.add(new PermissionSetAssignment(AssigneeId = officer.Id, PermissionSetId = ps.Id));
            }
            insert psa;
        }

        Test.startTest();
        LoanReviewService.Outcome outcome;
        System.runAs(officer) {
            outcome = LoanReviewService.approveForManagerReview(officerApp.Name, 'Verified');
        }
        Test.stopTest();

        Assert.isTrue(outcome.success, outcome.message);
        Assert.areEqual(1, BODIES.size(), 'A service decision posts exactly one message, from the trigger');
        Assert.isTrue(BODIES[0].contains('Ready for Manager Approval'), BODIES[0]);
        Assert.isTrue(BODIES[0].contains('*Reviewed by*\\nOfficer'), BODIES[0]);
    }
}