@IsTest
private class OptimaDeLoanServiceTest {

    @TestSetup
    static void setup() {
        Applicant__c applicant = new Applicant__c(Name = 'Ana Lopez', FirstName__c = 'Ana', LastName__c = 'Lopez');
        insert applicant;
        ApplicationForm__c app = new ApplicationForm__c(Name = 'AF-00000901', Status__c = 'Submitted', Product_Name__c = 'Seasonal Loan',
            Requested_Amount__c = 1500, Submitted_Date__c = Datetime.now().addDays(-3), Owner_Name__c = 'Loan Review',
            Owner_Is_Queue__c = true, Primary_Applicant__c = applicant.Id);
        insert app;
        insert new List<DocumentChecklistItem__c>{
            new DocumentChecklistItem__c(Name = 'ID document (front)', Status__c = 'Accepted', IsRequired__c = true, Parent_Application__c = app.Id),
            new DocumentChecklistItem__c(Name = 'Proof of income', Status__c = 'Accepted', IsRequired__c = true, Parent_Application__c = app.Id)
        };
        insert new ApplicationForm__c(Name = 'AF-00000902', Status__c = 'More Information Required', Product_Name__c = 'Seasonal Loan',
            Requested_Amount__c = 800, Owner_Name__c = 'Someone Else', Primary_Applicant__c = applicant.Id);
    }

    static User reviewer(Boolean officer, Boolean manager) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'System Administrator' LIMIT 1];
        User u = new User(Alias = 'odetest', Email = 'odetest@example.com', EmailEncodingKey = 'UTF-8', FirstName = 'Test',
            LastName = 'Reviewer', LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', ProfileId = p.Id,
            TimeZoneSidKey = 'America/El_Salvador', Username = 'odetest' + Crypto.getRandomInteger() + '@example.com');
        insert u;
        List<PermissionSetAssignment> psa = new List<PermissionSetAssignment>();
        for (PermissionSet ps : [SELECT Id, Name FROM PermissionSet WHERE Name IN ('Optima_Mock_Data', 'Optima_DE_Loan_Officer', 'Optima_DE_Loan_Manager')]) {
            if (ps.Name == 'Optima_Mock_Data' || (officer && ps.Name == 'Optima_DE_Loan_Officer') || (manager && ps.Name == 'Optima_DE_Loan_Manager')) {
                psa.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id));
            }
        }
        insert psa;
        return u;
    }

    @IsTest
    static void readActions() {
        System.runAs(reviewer(false, false)) {
            SearchLoanApplicationsAction.Request s = new SearchLoanApplicationsAction.Request();
            s.searchQuery = 'Ana Lopez';
            Assert.isTrue(SearchLoanApplicationsAction.run(new List<SearchLoanApplicationsAction.Request>{ s })[0].loanApplications.contains('AF-00000901'));

            GetLoanApplicationDetailsAction.Request d = new GetLoanApplicationDetailsAction.Request();
            d.loanApplicationId = 'AF0901';
            String details = GetLoanApplicationDetailsAction.run(new List<GetLoanApplicationDetailsAction.Request>{ d })[0].applicationDetails;
            Assert.isTrue(details.contains('Documents: 2 of 2 uploaded'), details);

            GetApplicationStatusAction.Request st = new GetApplicationStatusAction.Request();
            st.loanApplicationId = 'AF-00000901';
            Assert.isTrue(GetApplicationStatusAction.run(new List<GetApplicationStatusAction.Request>{ st })[0].statusSummary.contains('is Submitted'));

            GetReviewNextStepsAction.Request n = new GetReviewNextStepsAction.Request();
            n.loanApplicationId = 'AF-00000901';
            Assert.isTrue(GetReviewNextStepsAction.run(new List<GetReviewNextStepsAction.Request>{ n })[0].nextSteps.contains('Ready for Loan Officer review'));

            ListPendingApplicationsAction.Request p = new ListPendingApplicationsAction.Request();
            Assert.isTrue(ListPendingApplicationsAction.run(new List<ListPendingApplicationsAction.Request>{ p })[0].pendingApplications.contains('AF-00000901'));

            GetMyWorkQueueAction.Request q = new GetMyWorkQueueAction.Request();
            String work = GetMyWorkQueueAction.run(new List<GetMyWorkQueueAction.Request>{ q })[0].myWork;
            Assert.isTrue(work.contains('1 in Loan Review'), work);
            Assert.isTrue(work.contains('Waiting on applicants (1)'), work);
            q.focus = 'overdue';
            Assert.isTrue(GetMyWorkQueueAction.run(new List<GetMyWorkQueueAction.Request>{ q })[0].myWork.startsWith('Your queue: 0'));

            d.loanApplicationId = 'AF-99999999';
            Assert.isTrue(GetLoanApplicationDetailsAction.run(new List<GetLoanApplicationDetailsAction.Request>{ d })[0].applicationDetails.contains('was found'));
        }
    }

    @IsTest
    static void officerThenManagerApprove() {
        System.runAs(reviewer(true, true)) {
            ApproveForManagerReviewAction.Request a = new ApproveForManagerReviewAction.Request();
            a.loanApplicationId = 'AF-00000901';
            a.comments = 'Income verified';
            ApproveForManagerReviewAction.Response ar = ApproveForManagerReviewAction.run(new List<ApproveForManagerReviewAction.Request>{ a })[0];
            Assert.isTrue(ar.success, ar.result);

            FinalApproveLoanAction.Request f = new FinalApproveLoanAction.Request();
            f.loanApplicationId = 'AF-00000901';
            f.approvedAmount = 'abc';
            Assert.isFalse(FinalApproveLoanAction.run(new List<FinalApproveLoanAction.Request>{ f })[0].success);
            f.approvedAmount = '$1,200';
            FinalApproveLoanAction.Response fr = FinalApproveLoanAction.run(new List<FinalApproveLoanAction.Request>{ f })[0];
            Assert.isTrue(fr.success, fr.result);
        }
        ApplicationForm__c app = [SELECT Status__c, Approved_Amount__c FROM ApplicationForm__c WHERE Name = 'AF-00000901'];
        Assert.areEqual('Approved', app.Status__c);
        Assert.areEqual(1200, app.Approved_Amount__c);
        Assert.areEqual(2, [SELECT COUNT() FROM Application_Review__c]);
    }

    @IsTest
    static void rejectAndRequestInfo() {
        System.runAs(reviewer(true, false)) {
            RequestMoreInformationAction.Request m = new RequestMoreInformationAction.Request();
            m.loanApplicationId = 'AF-00000901';
            m.requestedItems = 'Last 3 pay stubs';
            Assert.isTrue(RequestMoreInformationAction.run(new List<RequestMoreInformationAction.Request>{ m })[0].success);

            RejectLoanApplicationAction.Request r = new RejectLoanApplicationAction.Request();
            r.loanApplicationId = 'AF-00000901';
            r.rejectionReason = 'Income not verifiable';
            // More Information Required is not a review stage: nothing changes.
            Assert.isFalse(RejectLoanApplicationAction.run(new List<RejectLoanApplicationAction.Request>{ r })[0].success);
        }
    }

    @IsTest
    static void noPermission() {
        System.runAs(reviewer(false, false)) {
            RejectLoanApplicationAction.Request r = new RejectLoanApplicationAction.Request();
            r.loanApplicationId = 'AF-00000901';
            r.rejectionReason = 'Test';
            RejectLoanApplicationAction.Response res = RejectLoanApplicationAction.run(new List<RejectLoanApplicationAction.Request>{ r })[0];
            Assert.isFalse(res.success);
            Assert.isTrue(res.result.contains('not authorized'), res.result);
        }
        Assert.areEqual('Submitted', [SELECT Status__c FROM ApplicationForm__c WHERE Name = 'AF-00000901'].Status__c);
    }

    @IsTest
    static void helpers() {
        Assert.areEqual('AF-00000006', OptimaDeLoanService.normalizeNumber('AF0006'));
        Assert.areEqual('AF-00000006', OptimaDeLoanService.normalizeNumber('af 6'));
        Assert.areEqual('Maria', OptimaDeLoanService.normalizeNumber('Maria'));
        Assert.isNull(OptimaDeLoanService.parseAmount(''));
    }
}
