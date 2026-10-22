@IsTest
private class OptimaSlackDigestTest {

    private static final String OFFICER_EMAIL = 'digest.officer@example.com';
    private static final String MANAGER_EMAIL = 'digest.manager@example.com';

    @TestSetup
    static void setup() {
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Id profileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1].Id;
            List<User> users = new List<User>();
            for (String role : new List<String>{ 'officer', 'manager' }) {
                users.add(new User(
                    Alias = ('dg' + role).left(8), Email = 'digest.' + role + '@example.com', EmailEncodingKey = 'UTF-8',
                    FirstName = 'Digest', LastName = role, LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US',
                    TimeZoneSidKey = 'America/El_Salvador', ProfileId = profileId,
                    UserName = 'optima.digest' + role + '.' + Datetime.now().getTime() + '@example.com'
                ));
            }
            insert users;
            Id reviewQueue = [SELECT Id FROM Group WHERE DeveloperName = 'Optima_Loan_Review' AND Type = 'Queue'].Id;
            insert new GroupMember(GroupId = reviewQueue, UserOrGroupId = users[0].Id);
        }
        User officer = user(OFFICER_EMAIL);
        Id reviewQueue = [SELECT Id FROM Group WHERE DeveloperName = 'Optima_Loan_Review' AND Type = 'Queue'].Id;
        Datetime now = Datetime.now();
        Database.insert(new List<ApplicationForm>{
            new ApplicationForm(Status__c = 'Under Review', Product_Name__c = 'Digest Mine', Requested_Amount__c = 5000,
                OwnerId = officer.Id, Submitted_Date__c = now.addHours(-60)),
            new ApplicationForm(Status__c = 'Submitted', Product_Name__c = 'Digest Unassigned', Requested_Amount__c = 2000,
                OwnerId = reviewQueue, Submitted_Date__c = now.addHours(-2)),
            new ApplicationForm(Status__c = 'Pending Manager Approval', Product_Name__c = 'Digest Approval', Requested_Amount__c = 9000,
                Submitted_Date__c = now.addHours(-30), Officer_Reviewed_By__c = officer.Id, Officer_Reviewed_Date__c = now.addHours(-5),
                Officer_Comments__c = 'Income verified')
        }, AccessLevel.SYSTEM_MODE);
    }

    private static User user(String email) {
        return [SELECT Id, FirstName, Email FROM User WHERE Email = :email LIMIT 1];
    }

    @IsTest
    static void officerDigestLeadsWithWhatNeedsThemAndShowsCards() {
        OptimaSlackDigest.Digest d = OptimaSlackDigest.build(user(OFFICER_EMAIL), true, false);
        String blocks = JSON.serialize(d.blocks);
        Assert.isTrue(d.text.startsWith('Good morning, Digest'), d.text);
        Assert.isTrue(blocks.contains(':red_circle:'), 'overdue first: ' + blocks);
        Assert.isTrue(blocks.contains('Needs you now'), blocks);
        Assert.isTrue(blocks.contains('Digest Mine'), blocks);
        Assert.isTrue(blocks.contains('Unassigned in Loan Review'), blocks);
        Assert.isTrue(blocks.contains('"action_id":"optima_assign"'), blocks);
        Assert.isTrue(blocks.contains('"block_id":"' + OptimaSlackDigest.BLOCK_PREFIX), 'digest cards are tagged');
        Assert.isFalse(blocks.contains('optima_approve'), 'officers get no Approve');

        // The classic fallback lists only counts that aren't zero.
        Assert.isTrue(d.classic.title.startsWith('Good morning'));
        Assert.areEqual(OFFICER_EMAIL, d.classic.recipientEmail);
        for (SlackNotificationService.Field f : d.classic.fields) {
            Assert.areNotEqual('0', f.value, f.label + ' should be hidden');
        }
    }

    @IsTest
    static void managerDigestShowsApprovalsWithButtons() {
        String blocks = JSON.serialize(OptimaSlackDigest.build(user(MANAGER_EMAIL), false, true).blocks);
        Assert.isTrue(blocks.contains('Approvals waiting'), blocks);
        Assert.isTrue(blocks.contains('Digest Approval'), blocks);
        Assert.isTrue(blocks.contains('"action_id":"optima_approve"'), blocks);
        Assert.isTrue(blocks.contains('"action_id":"optima_reject"'), blocks);
        Assert.isFalse(blocks.contains('Needs you now'), 'no officer section');
    }

    @IsTest
    static void nothingToDoIsAllClear() {
        OptimaSlackDigest.Digest d = OptimaSlackDigest.build(user(MANAGER_EMAIL), false, false);
        Assert.isTrue(JSON.serialize(d.blocks).contains('All clear'), JSON.serialize(d.blocks));
        Assert.isTrue(d.classic.fields.isEmpty());
        Assert.isTrue(d.classic.message.startsWith('All clear'));
    }

    private class SlackMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            if (req.getEndpoint().contains('users.lookupByEmail')) {
                res.setBody('{"ok":true,"user":{"id":"UD"}}');
            } else if (req.getBody().contains('"carousel"')) {
                res.setBody('{"ok":false,"error":"invalid_blocks"}');
            } else {
                res.setBody('{"ok":true,"ts":"1.1"}');
                sentClassic = true;
            }
            return res;
        }
    }

    private static Boolean sentClassic = false;

    @IsTest
    static void sendFallsBackToClassicWhenSlackRejectsCards() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        Test.startTest();
        System.enqueueJob(new OptimaSlackDigest.Send());
        Test.stopTest();
        Assert.isTrue(sentClassic, 'the classic digest was sent after the cards were rejected');
    }

    @IsTest
    static void schedulesOnce() {
        Test.startTest();
        OptimaSlackDigest.scheduleDaily(8);
        OptimaSlackDigest.scheduleDaily(8);
        Test.stopTest();
        Assert.areEqual(1, [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :OptimaSlackDigest.JOB_NAME]);
    }
}
