@IsTest
private class LoanReviewServiceTest {

    private static final String OFFICER = 'officer';
    private static final String MANAGER = 'manager';

    private class SlackOk implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"ok":true,"ts":"1"}');
            return res;
        }
    }

    @TestSetup
    static void setup() {
        // Creating Submitted applications posts to Slack (ApplicationFormTrigger).
        Test.setMock(HttpCalloutMock.class, new SlackOk());
        // Users and permission sets first, isolated from the data DML below.
        System.runAs(new User(Id = UserInfo.getUserId())) {
            User officer = newUser(OFFICER);
            User manager = newUser(MANAGER);
            insert new List<User>{ officer, manager };
            OptimaTestDataFactory.grantLendingLicenses(new Set<Id>{ officer.Id, manager.Id });

            Map<String, Id> ps = new Map<String, Id>();
            for (PermissionSet p : [SELECT Id, Name FROM PermissionSet
                                    WHERE Name IN ('Optima_Loan_Agent_Access', 'Optima_Loan_Officer', 'Optima_Loan_Manager')]) {
                ps.put(p.Name, p.Id);
            }
            insert new List<PermissionSetAssignment>{
                new PermissionSetAssignment(AssigneeId = officer.Id, PermissionSetId = ps.get('Optima_Loan_Agent_Access')),
                new PermissionSetAssignment(AssigneeId = officer.Id, PermissionSetId = ps.get('Optima_Loan_Officer')),
                new PermissionSetAssignment(AssigneeId = manager.Id, PermissionSetId = ps.get('Optima_Loan_Agent_Access')),
                new PermissionSetAssignment(AssigneeId = manager.Id, PermissionSetId = ps.get('Optima_Loan_Manager'))
            };
        }

        Lead lead = new Lead(FirstName = 'Jane', LastName = 'Doe', Company = 'Jane Doe', Status = 'New');
        Database.insert(lead, AccessLevel.SYSTEM_MODE);

        List<ApplicationForm> forms = new List<ApplicationForm>{
            new ApplicationForm(Status__c = 'Submitted', Product_Name__c = 'Personal Loan',
                Requested_Amount__c = 25000, Lead__c = lead.Id),
            new ApplicationForm(Status__c = 'Rejected', Product_Name__c = 'Closed Loan')
        };
        Database.insert(forms, AccessLevel.SYSTEM_MODE);
        OptimaTestDataFactory.addPrimaryApplicants(new List<ApplicationForm>{ forms[0] },
            new Applicant(FirstName = 'Jane', LastName = 'Doe'));
    }

    private static User newUser(String role) {
        return new User(
            Alias = role.left(8), Email = role + '@example.com', EmailEncodingKey = 'UTF-8',
            LastName = role, LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US',
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1].Id,
            TimeZoneSidKey = 'America/El_Salvador',
            UserName = 'optima.' + role + '.' + Datetime.now().getTime() + '@example.com'
        );
    }

    private static User userFor(String role) {
        return [SELECT Id FROM User WHERE UserName LIKE :('optima.' + role + '.%') LIMIT 1];
    }

    private static ApplicationForm app(String productName) {
        return [
            SELECT Id, Name, Status__c, Approved_Amount__c, AccountId, Rejection_Reason__c,
                Information_Requested__c, Officer_Reviewed_By__c, Officer_Comments__c,
                Manager_Reviewed_By__c, Lead__r.Status, Lead__r.IsConverted
            FROM ApplicationForm WHERE Product_Name__c = :productName WITH SYSTEM_MODE
        ];
    }

    private static List<Application_Review__c> reviews(Id appId) {
        return [SELECT Action__c, Review_Stage__c, Previous_Status__c, New_Status__c, Reviewed_By__c
                FROM Application_Review__c WHERE Application__c = :appId WITH SYSTEM_MODE ORDER BY Name];
    }

    @IsTest
    static void fullApprovalPathOfficerThenManager() {
        Test.setMock(HttpCalloutMock.class, new SlackOk());
        ApplicationForm personal = app('Personal Loan');
        String appNumber = personal.Name;
        Database.update(new ApplicationForm(Id = personal.Id, Credit_Grade__c = 'B'), AccessLevel.SYSTEM_MODE);
        User officer = userFor(OFFICER);
        User manager = userFor(MANAGER);

        Test.startTest();
        System.runAs(officer) {
            LoanReviewService.Outcome o = LoanReviewService.approveForManagerReview(appNumber, 'Income verified');
            Assert.isTrue(o.success, o.message);
        }
        System.runAs(manager) {
            FinalApproveLoanAction.Request req = new FinalApproveLoanAction.Request();
            req.loanApplicationId = appNumber;
            req.approvedAmount = '$20,000';
            req.comments = 'Approved at reduced amount';
            FinalApproveLoanAction.Response res = FinalApproveLoanAction.run(
                new List<FinalApproveLoanAction.Request>{ req })[0];
            Assert.isTrue(res.success, res.result);
        }
        Test.stopTest();

        ApplicationForm after = app('Personal Loan');
        Assert.areEqual('Approved', after.Status__c);
        Assert.areEqual(20000, after.Approved_Amount__c);
        Assert.areEqual(officer.Id, after.Officer_Reviewed_By__c);
        Assert.areEqual('Income verified', after.Officer_Comments__c);
        Assert.areEqual(manager.Id, after.Manager_Reviewed_By__c);
        // Officers and managers can't convert leads themselves (no Person Account record type): approval either
        // links the customer straight away or hands it to the integration user, and never fails because of it.
        Assert.isTrue(after.AccountId != null || OptimaCustomerService.lastRequested.contains(after.Id),
            'customer linked or requested: ' + OptimaCustomerService.lastError);

        List<Application_Review__c> history = reviews(after.Id);
        Assert.areEqual(2, history.size());
        Assert.areEqual('Approved for Manager Review', history[0].Action__c);
        Assert.areEqual('Loan Officer', history[0].Review_Stage__c);
        Assert.areEqual('Final Approval', history[1].Action__c);
        Assert.areEqual('Pending Manager Approval', history[1].Previous_Status__c);
    }

    @IsTest
    static void officerCannotMakeManagerDecision() {
        Test.setMock(HttpCalloutMock.class, new SlackOk());
        ApplicationForm a = app('Personal Loan');
        a.Status__c = 'Pending Manager Approval';
        Database.update(a, AccessLevel.SYSTEM_MODE);

        System.runAs(userFor(OFFICER)) {
            LoanReviewService.Outcome approve = LoanReviewService.finalApprove(a.Name, null, null);
            Assert.isFalse(approve.success);
            Assert.isTrue(approve.message.contains('not authorized to make Loan Manager decisions'), approve.message);

            LoanReviewService.Outcome reject = LoanReviewService.reject(a.Name, 'Officer trying manager stage');
            Assert.isFalse(reject.success, 'Reject at manager stage needs the manager permission');
        }
        Assert.areEqual('Pending Manager Approval', app('Personal Loan').Status__c);
        Assert.areEqual(0, reviews(a.Id).size(), 'Nothing logged when blocked');
    }

    @IsTest
    static void managerCannotSkipOfficerStage() {
        String appNumber = app('Personal Loan').Name;
        System.runAs(userFor(MANAGER)) {
            LoanReviewService.Outcome o = LoanReviewService.approveForManagerReview(appNumber, null);
            Assert.isFalse(o.success);
            Assert.isTrue(o.message.contains('not authorized to make Loan Officer decisions'), o.message);
        }
    }

    @IsTest
    static void officerRejectsWithReasonAndDisqualifiesLead() {
        Test.setMock(HttpCalloutMock.class, new SlackOk());
        String appNumber = app('Personal Loan').Name;

        System.runAs(userFor(OFFICER)) {
            RejectLoanApplicationAction.Request blank = new RejectLoanApplicationAction.Request();
            blank.loanApplicationId = appNumber;
            blank.rejectionReason = '  ';
            RejectLoanApplicationAction.Response noReason = RejectLoanApplicationAction.run(
                new List<RejectLoanApplicationAction.Request>{ blank })[0];
            Assert.isFalse(noReason.success);
            Assert.isTrue(noReason.result.contains('rejection reason is required'), noReason.result);

            blank.rejectionReason = 'Income could not be verified';
            RejectLoanApplicationAction.Response ok = RejectLoanApplicationAction.run(
                new List<RejectLoanApplicationAction.Request>{ blank })[0];
            Assert.isTrue(ok.success, ok.result);
        }

        ApplicationForm after = app('Personal Loan');
        Assert.areEqual('Rejected', after.Status__c);
        Assert.areEqual('Income could not be verified', after.Rejection_Reason__c);
        Assert.areEqual(LoanReviewService.LEAD_DISQUALIFIED_STATUS, after.Lead__r.Status);
    }

    @IsTest
    static void requestMoreInformationKeepsApplicationOpen() {
        Test.setMock(HttpCalloutMock.class, new SlackOk());
        String appNumber = app('Personal Loan').Name;

        System.runAs(userFor(OFFICER)) {
            RequestMoreInformationAction.Request req = new RequestMoreInformationAction.Request();
            req.loanApplicationId = appNumber;
            req.requestedItems = 'Last 3 months of pay stubs';
            RequestMoreInformationAction.Response res = RequestMoreInformationAction.run(
                new List<RequestMoreInformationAction.Request>{ req })[0];
            Assert.isTrue(res.success, res.result);
        }

        ApplicationForm after = app('Personal Loan');
        Assert.areEqual('More Information Required', after.Status__c);
        Assert.areEqual('Last 3 months of pay stubs', after.Information_Requested__c);
        Assert.areEqual('More Information Requested', reviews(after.Id)[0].Action__c);
    }

    @IsTest
    static void closedApplicationsCannotBeReviewed() {
        String appNumber = app('Closed Loan').Name;
        System.runAs(userFor(OFFICER)) {
            ApproveForManagerReviewAction.Request req = new ApproveForManagerReviewAction.Request();
            req.loanApplicationId = appNumber;
            ApproveForManagerReviewAction.Response res = ApproveForManagerReviewAction.run(
                new List<ApproveForManagerReviewAction.Request>{ req })[0];
            Assert.isFalse(res.success);
            Assert.isTrue(res.result.contains('is Rejected'), res.result);

            Assert.isFalse(LoanReviewService.requestMoreInformation(appNumber, 'Anything').success);
            Assert.isFalse(LoanReviewService.requestMoreInformation(appNumber, '').success);
        }
    }

    @IsTest
    static void invalidAmountIsRejectedNotDefaulted() {
        Test.setMock(HttpCalloutMock.class, new SlackOk());
        ApplicationForm a = app('Personal Loan');
        a.Status__c = 'Pending Manager Approval';
        Database.update(a, AccessLevel.SYSTEM_MODE);

        System.runAs(userFor(MANAGER)) {
            FinalApproveLoanAction.Request req = new FinalApproveLoanAction.Request();
            req.loanApplicationId = a.Name;
            req.approvedAmount = 'fifty thousand';
            FinalApproveLoanAction.Response res = FinalApproveLoanAction.run(
                new List<FinalApproveLoanAction.Request>{ req })[0];
            Assert.isFalse(res.success);
            Assert.isTrue(res.result.contains('not a valid amount'), res.result);
        }
        Assert.areEqual('Pending Manager Approval', app('Personal Loan').Status__c);
    }

    @IsTest
    static void unknownApplicationFailsCleanly() {
        System.runAs(userFor(OFFICER)) {
            LoanReviewService.Outcome o = LoanReviewService.approveForManagerReview('APP-999999', null);
            Assert.isFalse(o.success);
            Assert.isTrue(o.message.contains('No loan application "APP-999999"'), o.message);
        }
    }

    @IsTest
    static void recordPageMessagesFollowSpanishLanguage() {
        String appNumber = app('Closed Loan').Name;
        OptimaLosI18n.languageOverride = 'es';
        System.runAs(userFor(OFFICER)) {
            // Agent, Slack and Copilot callers keep English even for Spanish users.
            LoanReviewService.Outcome english = LoanReviewService.approveForManagerReview(appNumber, null);
            Assert.isTrue(english.message.startsWith('Not completed.'), english.message);

            LoanReviewService.localizeMessages = true;
            LoanReviewService.Outcome spanish = LoanReviewService.approveForManagerReview(appNumber, null);
            Assert.isFalse(spanish.success);
            Assert.isTrue(spanish.message.startsWith('No completado.'), spanish.message);
            Assert.isTrue(spanish.message.contains('está Rechazada'), spanish.message);
            Assert.isTrue(spanish.message.endsWith('No se realizó ningún cambio.'), spanish.message);

            LoanReviewService.Outcome noReason = LoanReviewService.reject(appNumber, ' ');
            Assert.isTrue(noReason.message.contains('Se requiere un motivo de rechazo.'), noReason.message);
        }
    }

    @IsTest
    static void spanishSuccessMessageForRecordPage() {
        Test.setMock(HttpCalloutMock.class, new SlackOk());
        String appNumber = app('Personal Loan').Name;
        OptimaLosI18n.languageOverride = 'es';
        LoanReviewService.localizeMessages = true;
        System.runAs(userFor(OFFICER)) {
            LoanReviewService.Outcome o = LoanReviewService.requestMoreInformation(appNumber, 'Constancia de ingresos');
            Assert.isTrue(o.success, o.message);
            Assert.isTrue(o.message.startsWith('Se solicitó más información para ' + appNumber), o.message);
        }
    }
}
