@IsTest
private class OptimaSlackDmTest {

    private static User otherUser() {
        return [SELECT Id FROM User WHERE IsActive = true AND UserType = 'Standard' AND Id != :UserInfo.getUserId()
            AND Profile.Name = 'System Administrator' LIMIT 1];
    }

    @TestSetup
    static void setup() {
        ApplicationForm app = new ApplicationForm(Status__c = 'More Information Required', Product_Name__c = 'Seasonal Loan',
            Requested_Amount__c = 8400, Term_Months__c = 23, Submitted_Date__c = Datetime.now().addDays(-3));
        Database.insert(app, AccessLevel.SYSTEM_MODE);
        Database.insert(new DocumentChecklistItem(Name = 'Proof of income', ParentRecordId = app.Id, IsRequired = true,
            Status = 'New'), AccessLevel.SYSTEM_MODE);
    }

    private static ApplicationForm app() {
        return [SELECT Id, Name, OwnerId FROM ApplicationForm LIMIT 1];
    }

    @IsTest
    static void assigningToSomeoneElseMessagesThem() {
        User other = otherUser();
        Database.update(new ApplicationForm(Id = app().Id, OwnerId = other.Id), AccessLevel.SYSTEM_MODE);
        Assert.areEqual(1, OptimaSlackDm.lastQueued.size());
        Assert.isTrue(OptimaSlackDm.lastQueued[0].title.startsWith('Assigned to you'));
        Assert.isNotNull(OptimaSlackDm.lastQueued[0].recipientEmail, 'Sent as a DM');
    }

    @IsTest
    static void resubmissionAndUploadsMessageTheOwner() {
        ApplicationForm a = app();
        DocumentChecklistItem doc = [SELECT Id FROM DocumentChecklistItem LIMIT 1];
        Database.update(new DocumentChecklistItem(Id = doc.Id, Status = 'Pending'), AccessLevel.SYSTEM_MODE);
        Assert.isTrue(OptimaSlackDm.lastQueued[0].title.startsWith('New document uploaded'), 'Upload during review');

        Database.update(new ApplicationForm(Id = a.Id, Status__c = 'Submitted'), AccessLevel.SYSTEM_MODE);
        Assert.isTrue(OptimaSlackDm.lastQueued[0].title.startsWith('Applicant sent the requested information'));
    }

    @IsTest
    static void managerDecisionMessagesTheOfficer() {
        User other = otherUser();
        ApplicationForm a = app();
        Database.update(new ApplicationForm(Id = a.Id, Status__c = 'Pending Manager Approval', Officer_Reviewed_By__c = other.Id),
            AccessLevel.SYSTEM_MODE);
        Database.update(new ApplicationForm(Id = a.Id, Status__c = 'Approved', Approved_Amount__c = 8000), AccessLevel.SYSTEM_MODE);
        Assert.isTrue(OptimaSlackDm.lastQueued[0].title.startsWith('Manager approved'));
    }

    @IsTest
    static void messagesCarryAnOpenButton() {
        ApplicationForm a = [SELECT Id, Name, Status__c, Product_Name__c, Requested_Amount__c, Term_Months__c, Approved_Amount__c,
            Rejection_Reason__c, Manager_Reviewed_By__r.Name, Primary_Applicant__r.FirstName, Primary_Applicant__r.LastName
            FROM ApplicationForm LIMIT 1];
        SlackNotificationService.Notification n = OptimaSlackDm.build('rejected', a, null);
        Assert.areEqual('Open application', n.buttons[0].label);
        Assert.isTrue(n.title.startsWith('Manager rejected'));
    }

    @IsTest
    static void morningDigestGoesToEveryQueueMember() {
        List<SlackNotificationService.Notification> digests = OptimaSlackDigest.buildAll();
        Integer members = [SELECT COUNT() FROM GroupMember WHERE Group.DeveloperName IN ('Optima_Loan_Review', 'Optima_Manager_Approval')];
        Assert.isTrue(digests.size() > 0 || members == 0);
        for (SlackNotificationService.Notification n : digests) {
            Assert.isNotNull(n.recipientEmail);
            Assert.isTrue(n.title.startsWith('Good morning'));
        }
        Test.startTest();
        OptimaSlackDigest.scheduleDaily(8);
        Test.stopTest();
        Assert.areEqual(1, [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :OptimaSlackDigest.JOB_NAME]);
    }

    @IsTest
    static void lookupFindsTheSlackMemberByEmail() {
        Test.setMock(HttpCalloutMock.class, new LookupMock());
        Test.startTest();
        String found = SlackNotificationService.slackUserId('ana@example.com');
        String missing = SlackNotificationService.slackUserId('nobody@example.com');
        Test.stopTest();
        Assert.areEqual('U123', found, SlackNotificationService.lastLookupError);
        Assert.isNull(missing);
    }

    private class LookupMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody(req.getEndpoint().contains('ana')
                ? '{"ok":true,"user":{"id":"U123"}}'
                : '{"ok":false,"error":"users_not_found"}');
            return res;
        }
    }
}
