@IsTest
private class LoanAgentActionsTest {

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
        Applicant__c applicant = new Applicant__c(
            Name = 'Jane Doe', First_Name__c = 'Jane', Last_Name__c = 'Doe',
            DUI_Number__c = '01234567-8'
        );
        Database.insert(applicant, AccessLevel.SYSTEM_MODE);

        Application_Form__c submitted = new Application_Form__c(
            Status__c = 'Submitted', Product_Name__c = 'Personal Loan', Product_Type__c = 'Loan',
            Requested_Amount__c = 25000, Term_Months__c = 36, Primary_Applicant__c = applicant.Id,
            Submitted_Date__c = Datetime.now()
        );
        Application_Form__c approved = new Application_Form__c(
            Status__c = 'Approved', Product_Name__c = 'Home Loan', Product_Type__c = 'Loan',
            Requested_Amount__c = 90000
        );
        Application_Form__c withManager = new Application_Form__c(
            Status__c = 'Pending Manager Approval', Product_Name__c = 'Auto Loan', Product_Type__c = 'Loan'
        );
        Application_Form__c moreInfo = new Application_Form__c(
            Status__c = 'More Information Required', Product_Name__c = 'Business Loan', Product_Type__c = 'Loan'
        );
        Database.insert(
            new List<Application_Form__c>{ submitted, approved, withManager, moreInfo },
            AccessLevel.SYSTEM_MODE
        );

        Database.insert(new List<DocumentChecklistItem>{
            new DocumentChecklistItem(Name = 'Pay stubs', ParentRecordId = submitted.Id,
                IsRequired = true, Status = 'New', Sort_Order__c = 1),
            new DocumentChecklistItem(Name = 'Bank statement', ParentRecordId = submitted.Id,
                IsRequired = true, Status = 'Rejected', Comments = 'Unreadable scan', Sort_Order__c = 2),
            new DocumentChecklistItem(Name = 'ID copy', ParentRecordId = submitted.Id,
                IsRequired = true, Status = 'Accepted', Sort_Order__c = 3)
        }, AccessLevel.SYSTEM_MODE);
    }

    // Runs as a user who only has the agent permission set, like the agent user.
    private static User agentUser() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            Alias = 'loanagt', Email = 'loanagent@example.com', EmailEncodingKey = 'UTF-8',
            LastName = 'Agent', LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US',
            ProfileId = p.Id, TimeZoneSidKey = 'America/El_Salvador',
            UserName = 'loanagent' + Datetime.now().getTime() + '@example.com'
        );
        insert u;
        PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = 'Optima_Loan_Agent_Access'];
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
        return u;
    }

    private static String submittedNumber() {
        return [SELECT Name FROM Application_Form__c WHERE Status__c = 'Submitted' WITH SYSTEM_MODE].Name;
    }

    @IsTest
    static void searchFindsByNumberNameAndStatus() {
        String appNumber = submittedNumber();
        System.runAs(agentUser()) {
            String byNumber = run(new SearchLoanApplicationsAction.Request(), appNumber);
            Assert.isTrue(byNumber.contains(appNumber), byNumber);
            Assert.isTrue(byNumber.contains('Jane Doe'), byNumber);

            String byName = run(new SearchLoanApplicationsAction.Request(), 'Jane Doe');
            Assert.isTrue(byName.contains(appNumber), byName);

            String byStatus = run(new SearchLoanApplicationsAction.Request(), 'Approved');
            Assert.isTrue(byStatus.contains('Home Loan'), byStatus);

            String none = run(new SearchLoanApplicationsAction.Request(), 'zzz-no-match');
            Assert.isTrue(none.startsWith('No loan applications match'), none);
        }
    }

    @IsTest
    static void detailsHideIdentityData() {
        String appNumber = submittedNumber();
        System.runAs(agentUser()) {
            GetLoanApplicationDetailsAction.Request req = new GetLoanApplicationDetailsAction.Request();
            req.loanApplicationId = appNumber;
            String details = GetLoanApplicationDetailsAction.run(
                new List<GetLoanApplicationDetailsAction.Request>{ req })[0].applicationDetails;

            Assert.isTrue(details.contains('Status: Submitted'), details);
            Assert.isTrue(details.contains('Term: 36 months'), details);
            Assert.isTrue(details.contains('Pay stubs (Pending)'), details);
            Assert.isTrue(details.contains('Bank statement (Rejected) - Unreadable scan'), details);
            Assert.isFalse(details.contains('ID copy'), 'Verified documents are not missing');
            Assert.isFalse(details.contains('01234567-8'), 'DUI number must never be returned');
        }
    }

    @IsTest
    static void detailsAcceptRecordIdAndReportUnknown() {
        Id appId = [SELECT Id FROM Application_Form__c WHERE Status__c = 'Submitted' WITH SYSTEM_MODE].Id;
        System.runAs(agentUser()) {
            GetLoanApplicationDetailsAction.Request byId = new GetLoanApplicationDetailsAction.Request();
            byId.loanApplicationId = appId;
            GetLoanApplicationDetailsAction.Request unknown = new GetLoanApplicationDetailsAction.Request();
            unknown.loanApplicationId = 'APP-999999';

            List<GetLoanApplicationDetailsAction.Response> res = GetLoanApplicationDetailsAction.run(
                new List<GetLoanApplicationDetailsAction.Request>{ byId, unknown });

            Assert.isTrue(res[0].applicationDetails.contains('Personal Loan'), res[0].applicationDetails);
            Assert.isTrue(res[1].applicationDetails.contains('No loan application "APP-999999"'), res[1].applicationDetails);
        }
    }

    @IsTest
    static void pendingListsOnlyReviewStatuses() {
        System.runAs(agentUser()) {
            ListPendingApplicationsAction.Request req = new ListPendingApplicationsAction.Request();
            req.reviewerId = 'not-an-id';
            String pending = ListPendingApplicationsAction.run(
                new List<ListPendingApplicationsAction.Request>{ req })[0].pendingApplications;

            Assert.isTrue(pending.contains('Personal Loan'), pending);
            Assert.isTrue(pending.contains('Auto Loan'), 'Pending Manager Approval is pending review');
            Assert.isFalse(pending.contains('Home Loan'), 'Approved applications are not pending');
            Assert.isFalse(pending.contains('Business Loan'), 'More Information Required waits on the applicant');

            req.reviewerId = UserInfo.getUserId();
            String mine = ListPendingApplicationsAction.run(
                new List<ListPendingApplicationsAction.Request>{ req })[0].pendingApplications;
            Assert.areEqual('There are no loan applications pending review.', mine);
        }
    }

    @IsTest
    static void statusAndNextSteps() {
        String appNumber = submittedNumber();
        System.runAs(agentUser()) {
            GetApplicationStatusAction.Request s = new GetApplicationStatusAction.Request();
            s.loanApplicationId = appNumber;
            String status = GetApplicationStatusAction.run(
                new List<GetApplicationStatusAction.Request>{ s })[0].statusSummary;
            Assert.isTrue(status.startsWith(appNumber + ' is Submitted.'), status);

            GetReviewNextStepsAction.Request n = new GetReviewNextStepsAction.Request();
            n.loanApplicationId = appNumber;
            String next = GetReviewNextStepsAction.run(
                new List<GetReviewNextStepsAction.Request>{ n })[0].nextSteps;
            Assert.isTrue(next.contains('Ready for Loan Officer review'), next);
            Assert.isTrue(next.contains('Outstanding required documents'), next);

            for (Application_Form__c app : [SELECT Name, Status__c FROM Application_Form__c
                                            WHERE Status__c IN ('Pending Manager Approval', 'More Information Required')]) {
                n.loanApplicationId = app.Name;
                String step = GetReviewNextStepsAction.run(
                    new List<GetReviewNextStepsAction.Request>{ n })[0].nextSteps;
                Assert.isFalse(step.contains('No defined next step'), step);
            }
        }
    }

    @IsTest
    static void userWithoutAccessSeesNothing() {
        String appNumber = submittedNumber();
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User noAccess = new User(
            Alias = 'noacc', Email = 'noaccess@example.com', EmailEncodingKey = 'UTF-8',
            LastName = 'NoAccess', LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US',
            ProfileId = p.Id, TimeZoneSidKey = 'America/El_Salvador',
            UserName = 'noaccess' + Datetime.now().getTime() + '@example.com'
        );
        insert noAccess;

        System.runAs(noAccess) {
            String result = run(new SearchLoanApplicationsAction.Request(), appNumber);
            Assert.isFalse(result.contains(appNumber), result);
        }
    }

    private static String run(SearchLoanApplicationsAction.Request req, String query) {
        req.searchQuery = query;
        return SearchLoanApplicationsAction.run(
            new List<SearchLoanApplicationsAction.Request>{ req })[0].loanApplications;
    }
}
