@IsTest
private class OptimaHomeControllerTest {

    @TestSetup
    static void setup() {
        Datetime now = Datetime.now();
        List<ApplicationForm> apps = new List<ApplicationForm>{
            new ApplicationForm(Status__c = 'Submitted', Requested_Amount__c = 5000, Submitted_Date__c = now.addHours(-72), Product_Name__c = 'Seasonal Loan'),
            new ApplicationForm(Status__c = 'Under Review', Requested_Amount__c = 3000, Submitted_Date__c = now.addHours(-5)),
            new ApplicationForm(Status__c = 'Pending Manager Approval', Requested_Amount__c = 2000, Submitted_Date__c = now.addHours(-30)),
            new ApplicationForm(Status__c = 'Approved', Requested_Amount__c = 8000, Approved_Amount__c = 7500,
                Submitted_Date__c = now.addDays(-2), Manager_Reviewed_Date__c = now),
            new ApplicationForm(Status__c = 'Registered')
        };
        Database.insert(apps, AccessLevel.SYSTEM_MODE);
        Database.insert(new Applicant(FirstName = 'Ana', LastName = 'Lopez', Role = 'Primary Applicant',
            ApplicationFormId = apps[0].Id), AccessLevel.SYSTEM_MODE);
    }

    @IsTest
    static void summarisesPipelineAndWork() {
        OptimaHomeController.Summary s = OptimaHomeController.getSummary();
        Assert.areEqual(3, s.inReview);
        Assert.areEqual(10000, s.inReviewAmount);
        Assert.areEqual(3, s.mine, 'Test user owns everything it created');
        Assert.areEqual(1, s.waiting, 'Only the 72-hour one is over 48 hours');
        Assert.areEqual(1, s.pendingApproval);
        Assert.areEqual(1, s.approvedThisMonth);
        Assert.areEqual(7500, s.approvedAmountThisMonth);
        Assert.areEqual(2.0, s.avgDecisionDays);
        Assert.areEqual(8, s.stages.size(), 'Every stage is listed, even empty ones');
        Assert.areEqual(3, s.attention.size());
        Assert.areEqual('Seasonal Loan', s.attention[0].product, 'Oldest waiting first');
        Assert.isTrue(s.attention[0].hoursWaiting >= 71);
        Assert.areEqual(4, s.latest.size());
    }
}
