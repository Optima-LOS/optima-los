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

    @IsTest
    static void queuedApplicationsFollowTheReviewer() {
        Id reviewQueue = OptimaRouting.queueId(OptimaRouting.REVIEW_QUEUE);
        ApplicationForm app = new ApplicationForm(Status__c = 'In Progress');
        Database.insert(app, AccessLevel.SYSTEM_MODE);
        Database.update(new ApplicationForm(Id = app.Id, Status__c = 'Submitted'), AccessLevel.SYSTEM_MODE);
        Assert.areEqual(reviewQueue, owner(app.Id));

        // Starting the review takes ownership.
        Database.update(new ApplicationForm(Id = app.Id, Status__c = 'Under Review'), AccessLevel.SYSTEM_MODE);
        Assert.areEqual(UserInfo.getUserId(), owner(app.Id), 'Reviewer owns it');

        // Still queued when info was requested (e.g. moved back to the queue): resubmission goes to the requester.
        User other = [SELECT Id FROM User WHERE IsActive = true AND UserType = 'Standard' AND Id != :UserInfo.getUserId()
            AND Profile.Name = 'System Administrator' LIMIT 1];
        Database.update(new ApplicationForm(Id = app.Id, Status__c = 'More Information Required', OwnerId = reviewQueue,
            Officer_Reviewed_By__c = other.Id), AccessLevel.SYSTEM_MODE);
        Database.update(new ApplicationForm(Id = app.Id, OwnerId = reviewQueue), AccessLevel.SYSTEM_MODE);
        Database.update(new ApplicationForm(Id = app.Id, Status__c = 'Submitted'), AccessLevel.SYSTEM_MODE);
        Assert.areEqual(other.Id, owner(app.Id), 'Resubmission returns to whoever asked');
    }

    private static Id owner(Id appId) {
        return [SELECT OwnerId FROM ApplicationForm WHERE Id = :appId].OwnerId;
    }
}
