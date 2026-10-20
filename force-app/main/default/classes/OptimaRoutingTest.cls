@IsTest
private class OptimaRoutingTest {

    @IsTest
    static void routesSubmittedAndManagerStages() {
        Id reviewQueue = OptimaRouting.queueId(OptimaRouting.REVIEW_QUEUE);
        Id managerQueue = OptimaRouting.queueId(OptimaRouting.MANAGER_QUEUE);
        Assert.isNotNull(reviewQueue, 'Loan Review queue exists');
        Assert.isNotNull(managerQueue, 'Manager Approval queue exists');

        ApplicationForm app = new ApplicationForm(Status__c = 'In Progress');
        Database.insert(app, AccessLevel.SYSTEM_MODE);
        Assert.areEqual(UserInfo.getUserId(), owner(app.Id), 'Not routed before submission');

        Database.update(new ApplicationForm(Id = app.Id, Status__c = 'Submitted'), AccessLevel.SYSTEM_MODE);
        Assert.areEqual(reviewQueue, owner(app.Id), 'Submitted goes to Loan Review');

        // The officer takes it, asks for information, the applicant resubmits: it stays with the officer.
        Database.update(new ApplicationForm(Id = app.Id, OwnerId = UserInfo.getUserId(), Status__c = 'Under Review'), AccessLevel.SYSTEM_MODE);
        Database.update(new ApplicationForm(Id = app.Id, Status__c = 'More Information Required'), AccessLevel.SYSTEM_MODE);
        Database.update(new ApplicationForm(Id = app.Id, Status__c = 'Submitted'), AccessLevel.SYSTEM_MODE);
        Assert.areEqual(UserInfo.getUserId(), owner(app.Id), 'Resubmission stays with the officer');

        Database.update(new ApplicationForm(Id = app.Id, Status__c = 'Pending Manager Approval'), AccessLevel.SYSTEM_MODE);
        Assert.areEqual(managerQueue, owner(app.Id), 'Manager review goes to Manager Approval');
    }

    private static Id owner(Id appId) {
        return [SELECT OwnerId FROM ApplicationForm WHERE Id = :appId].OwnerId;
    }
}
