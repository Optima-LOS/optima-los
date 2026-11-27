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
        List<ApplicationForm> apps = new List<ApplicationForm>();
        for (String product : new List<String>{ 'Officer', 'Final', 'Reject', 'Info', 'Quiet' }) {
            apps.add(new ApplicationForm(Status__c = 'Under Review', Product_Name__c = product,
                Requested_Amount__c = 25000));
        }
        Database.insert(apps, AccessLevel.SYSTEM_MODE);
        OptimaTestDataFactory.addPrimaryApplicants(apps, new Applicant(FirstName = 'Jane', LastName = 'Doe',
            DUI_Number__c = '01234567-8', Email = 'jane@example.com'));
    }

    private static ApplicationForm app(String product) {
        return [SELECT Id, Name FROM ApplicationForm WHERE Product_Name__c = :product WITH SYSTEM_MODE];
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
        ApplicationForm officer = app('Officer'), fin = app('Final'), rej = app('Reject'), info = app('Info');

        Test.startTest();
        Database.update(new List<ApplicationForm>{
            new ApplicationForm(Id = officer.Id, Status__c = 'Pending Manager Approval', Officer_Comments__c = 'Income verified'),
            new ApplicationForm(Id = fin.Id, Status__c = 'Approved', Approved_Amount__c = 20000),
            new ApplicationForm(Id = rej.Id, Status__c = 'Rejected', Rejection_Reason__c = 'Income not verified'),
            new ApplicationForm(Id = info.Id, Status__c = 'More Information Required', Information_Requested__c = 'Pay stubs')
        }, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Assert.areEqual(4, BODIES.size(), 'One message per decision');

        String o = bodyFor(officer.Name);
        Assert.isTrue(o.contains(':information_source: Loan Application Ready for Manager Approval'), o);
        Assert.isTrue(o.contains('Income verified'), o);
        Assert.isTrue(o.contains('*Applicant*\\nJane Doe'), o);
        Assert.isTrue(o.contains('*Status*\\nPending Manager Approval'), o);
        Assert.isTrue(o.contains('*Reviewed by*'), o);
        Assert.isTrue(o.contains('/lightning/r/ApplicationForm/' + officer.Id + '/view'), o);
        Assert.isTrue(o.contains('"action_id":"optima_approve"'), o);
        Assert.isTrue(o.contains('"text":"Approve"'), o);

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
        ApplicationForm a = app('Officer'), b = app('Info');
        Database.update(new List<ApplicationForm>{
            new ApplicationForm(Id = a.Id, Status__c = 'In Progress'),
            new ApplicationForm(Id = b.Id, Status__c = 'More Information Required', Information_Requested__c = 'Bank statement')
        }, AccessLevel.SYSTEM_MODE);

        Test.startTest();
        Database.update(new List<ApplicationForm>{
            new ApplicationForm(Id = a.Id, Status__c = 'Submitted'),
            new ApplicationForm(Id = b.Id, Status__c = 'Submitted')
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
        ApplicationForm quiet = app('Quiet');

        Test.startTest();
        Database.update(new ApplicationForm(Id = quiet.Id, Requested_Amount__c = 30000), AccessLevel.SYSTEM_MODE);
        Database.update(new ApplicationForm(Id = quiet.Id, Status__c = 'In Progress'), AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Assert.areEqual(0, BODIES.size(), 'Field edits and non-decision statuses send nothing');
    }

    @IsTest
    static void slackProblemNeverBlocksTheSave() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        SlackNotificationService.sendInTests = true;
        ApplicationForm rej = app('Reject');
        ApplicationFormSlackNotifier.forceFailure = true;

        Test.startTest();
        Database.SaveResult result = Database.update(
            new ApplicationForm(Id = rej.Id, Status__c = 'Rejected', Rejection_Reason__c = 'Test'), AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Assert.isTrue(result.isSuccess(), 'Save succeeds even when notifying fails');
        Assert.areEqual('Rejected', [SELECT Status__c FROM ApplicationForm WHERE Id = :rej.Id WITH SYSTEM_MODE].Status__c);
        Assert.areEqual(0, BODIES.size());
    }

    @IsTest
    static void failedSaveSendsNothing() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        SlackNotificationService.sendInTests = true;
        ApplicationForm rej = app('Reject');

        Test.startTest();
        // Invalid restricted picklist value: the save fails, so nothing may be posted.
        Database.SaveResult result = Database.update(
            new ApplicationForm(Id = rej.Id, Status__c = 'Not A Status'), false, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Assert.isFalse(result.isSuccess());
        Assert.areEqual(0, BODIES.size());
    }

    @IsTest
    static void reviewServiceDecisionPostsExactlyOnce() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        SlackNotificationService.sendInTests = true;
        ApplicationForm officerApp = app('Officer');
        Database.update(new ApplicationForm(Id = officerApp.Id, Credit_Grade__c = 'B'), AccessLevel.SYSTEM_MODE);

        User officer;
        System.runAs(new User(Id = UserInfo.getUserId())) {
            officer = new User(
                Alias = 'offcr', Email = 'officer@example.com', EmailEncodingKey = 'UTF-8', LastName = 'Officer',
                LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/El_Salvador',
                ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1].Id,
                UserName = 'slack.officer.' + Datetime.now().getTime() + '@example.com');
            insert officer;
            OptimaTestDataFactory.grantLendingLicenses(new Set<Id>{ officer.Id });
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

    @IsTest
    static void messagesCarryDecisionButtons() {
        ApplicationForm app = new ApplicationForm(Id = ApplicationForm.SObjectType.getDescribe().getKeyPrefix() + '000000000001AAA',
            Status__c = 'Pending Manager Approval');
        SlackNotificationService.Notification n = ApplicationFormSlackNotifier.addButtons(
            new SlackNotificationService.Notification('LOAN_REVIEW', SlackNotificationService.Status.INFO, 'Ready'), app);
        Assert.areEqual(3, n.buttons.size(), 'Approve, Reject, Open');
        Assert.areEqual('Approve', n.buttons[0].label);
        Assert.areEqual(OptimaSlackActions.APPROVE, n.buttons[0].actionId);
        Assert.areEqual(String.valueOf(app.Id), n.buttons[0].value);
        Assert.areEqual('primary', n.buttons[0].style);
        Assert.areEqual('danger', n.buttons[1].style);
        Assert.isTrue(n.buttons[2].url.endsWith('/view'), n.buttons[2].url);

        app.Status__c = 'Submitted';
        SlackNotificationService.Notification submitted = ApplicationFormSlackNotifier.addButtons(
            new SlackNotificationService.Notification('LOAN_REVIEW', SlackNotificationService.Status.INFO, 'New'), app);
        Assert.areEqual(2, submitted.buttons.size(), 'Assign to me, Open');
        Assert.areEqual(OptimaSlackActions.ASSIGN, submitted.buttons[0].actionId);

        List<SlackNotificationService.Notification> roundTrip = SlackNotificationService.fromWire(SlackNotificationService.toWire(
            new List<SlackNotificationService.Notification>{ n }));
        Assert.areEqual(OptimaSlackActions.REJECT, roundTrip[0].buttons[1].actionId, 'actions survive the relay');
        Assert.isFalse(JSON.serialize(n.buttons).contains('requestInfo'), 'No Request info button');

        Map<String, Object> payload = SlackNotificationService.buildPayload(n, 'C123');
        String json = JSON.serialize(payload);
        Assert.isTrue(json.contains('"type":"actions"'), 'Buttons are rendered as an actions block');
        Assert.isTrue(json.contains('"style":"danger"'));
        Assert.isTrue(json.contains('"action_id":"optima_approve"'), json);
    }
}