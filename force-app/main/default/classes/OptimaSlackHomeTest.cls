@IsTest
private class OptimaSlackHomeTest {

    private static final String OFFICER_EMAIL = 'home.officer@example.com';
    private static final String MANAGER_EMAIL = 'home.manager@example.com';

    private class SlackMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            String endpoint = req.getEndpoint();
            if (endpoint.contains('users.info')) {
                res.setBody('{"ok":true,"user":{"id":"UO","profile":{"email":"' + OFFICER_EMAIL + '"}}}');
            } else if (endpoint.contains('users.lookupByEmail')) {
                res.setBody('{"ok":true,"user":{"id":"U' + endpoint.substringAfter('email=').left(6) + '"}}');
            } else {
                res.setBody('{"ok":true}');
            }
            return res;
        }
    }

    @TestSetup
    static void setup() {
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Id profileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1].Id;
            List<User> users = new List<User>();
            for (String role : new List<String>{ 'officer', 'manager', 'nobody' }) {
                users.add(new User(
                    Alias = ('hm' + role).left(8), Email = 'home.' + role + '@example.com', EmailEncodingKey = 'UTF-8',
                    FirstName = 'Home', LastName = role, LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US',
                    TimeZoneSidKey = 'America/El_Salvador', ProfileId = profileId,
                    UserName = 'optima.home' + role + '.' + Datetime.now().getTime() + '@example.com'
                ));
            }
            insert users;
            OptimaTestDataFactory.grantLendingLicenses(new Set<Id>{ users[0].Id, users[1].Id });
            Map<String, Id> ps = new Map<String, Id>();
            for (PermissionSet p : [SELECT Id, Name FROM PermissionSet WHERE Name IN ('Optima_Loan_Officer', 'Optima_Loan_Manager')]) {
                ps.put(p.Name, p.Id);
            }
            insert new List<PermissionSetAssignment>{
                new PermissionSetAssignment(AssigneeId = users[0].Id, PermissionSetId = ps.get('Optima_Loan_Officer')),
                new PermissionSetAssignment(AssigneeId = users[1].Id, PermissionSetId = ps.get('Optima_Loan_Manager'))
            };
        }
        User officer = user(OFFICER_EMAIL);
        Id reviewQueue = [SELECT Id FROM Group WHERE DeveloperName = 'Optima_Loan_Review' AND Type = 'Queue'].Id;
        Datetime now = Datetime.now();
        List<ApplicationForm> forms = new List<ApplicationForm>{
            new ApplicationForm(Status__c = 'Under Review', Product_Name__c = 'Home Mine', Requested_Amount__c = 5000,
                OwnerId = officer.Id, Submitted_Date__c = now.addHours(-60)),
            new ApplicationForm(Status__c = 'Submitted', Product_Name__c = 'Home Unassigned', Requested_Amount__c = 2000,
                OwnerId = reviewQueue, Submitted_Date__c = now.addHours(-2)),
            new ApplicationForm(Status__c = 'Pending Manager Approval', Product_Name__c = 'Home Approval', Requested_Amount__c = 9000,
                Submitted_Date__c = now.addHours(-30), Officer_Reviewed_By__c = officer.Id, Officer_Reviewed_Date__c = now.addHours(-5),
                Officer_Comments__c = 'Income verified')
        };
        Database.insert(forms, AccessLevel.SYSTEM_MODE);
    }

    private static User user(String email) {
        return [SELECT Id, Name, FirstName, Email, TimeZoneSidKey FROM User WHERE Email = :email LIMIT 1];
    }

    @IsTest
    static void officerSeesTheirWorkAndUnassignedApplications() {
        String view = JSON.serialize(OptimaSlackHome.view(user(OFFICER_EMAIL)));
        Assert.isTrue(view.contains('"type":"home"'), view);
        Assert.isTrue(view.contains('"type":"carousel"'), 'card layout');
        Assert.isTrue(view.contains('"type":"card"'), 'card layout');
        Assert.isTrue(view.contains('My work'), view);
        Assert.isTrue(view.contains('Needs you now'), view);
        Assert.isTrue(view.contains('Home Mine'), 'own application listed');
        Assert.isTrue(view.contains(':red_circle:'), 'overdue flagged');
        Assert.isTrue(view.contains('Unassigned in Loan Review (1)'), view.substringAfter('Unassigned').left(400) + ' || ' + [SELECT Owner.Name, Status__c FROM ApplicationForm WHERE Product_Name__c = 'Home Unassigned' WITH SYSTEM_MODE]);
        Assert.isTrue(view.contains('"action_id":"optima_assign"'), 'Assign to me button');
        Assert.isTrue(view.contains('"action_id":"optima_home_refresh"'), 'Refresh button');
        Assert.isFalse(view.contains('"action_id":"optima_approve"'), 'officers get no Approve');
    }

    @IsTest
    static void managerSeesApprovalsWithButtons() {
        String view = JSON.serialize(OptimaSlackHome.view(user(MANAGER_EMAIL)));
        Assert.isTrue(view.contains('Approvals'), view);
        Assert.isTrue(view.contains('Home Approval'), view);
        Assert.isTrue(view.contains('Sent by'), view);
        Assert.isTrue(view.contains('Income verified'), 'officer comment shown');
        Assert.isTrue(view.contains('"action_id":"optima_approve"'), view);
        Assert.isTrue(view.contains('"action_id":"optima_reject"'), view);
        Assert.isTrue(view.contains('"type":"data_visualization"'), 'pipeline chart');
        Assert.isTrue(view.contains('Team pipeline'), view);
        Assert.isFalse(view.contains('My work'), 'managers without the officer permission skip the officer section');
    }

    @IsTest
    static void classicLayoutStaysAvailable() {
        String officer = JSON.serialize(OptimaSlackHome.classicView(user(OFFICER_EMAIL)));
        Assert.isFalse(officer.contains('"type":"carousel"'), 'no new blocks in the fallback');
        Assert.isTrue(officer.contains(':warning:'), 'overdue flagged');
        Assert.isTrue(officer.contains('"action_id":"optima_assign"'), officer);
        String manager = JSON.serialize(OptimaSlackHome.classicView(user(MANAGER_EMAIL)));
        Assert.isTrue(manager.contains('sent by'), manager);
        Assert.isTrue(manager.contains('Team pipeline'), manager);
        Assert.isFalse(manager.contains('data_visualization'), manager);
    }

    @IsTest
    static void cardHelpers() {
        Assert.areEqual('▰▰▰▱', OptimaSlackHome.docsBar(3, 4));
        Assert.areEqual('▱▱', OptimaSlackHome.docsBar(0, 2));
        Assert.areEqual(10, OptimaSlackHome.docsBar(5, 40).length(), 'at most 10 marks');
        OptimaHomeController.WorkItem w = new OptimaHomeController.WorkItem();
        w.hoursWaiting = 60;
        Assert.areEqual(':red_circle:', OptimaSlackHome.urgency(w, 48));
        w.hoursWaiting = 30;
        Assert.areEqual(':large_yellow_circle:', OptimaSlackHome.urgency(w, 48));
        w.hoursWaiting = 2;
        Assert.areEqual(':large_green_circle:', OptimaSlackHome.urgency(w, 48));
        Assert.areEqual('A &amp; B &lt;x&gt;', OptimaSlackHome.esc('A & B <x>'));
        Assert.isTrue(OptimaSlackHome.blocksRejected('{"ok":false,"error":"invalid_blocks"}'));
        Assert.isFalse(OptimaSlackHome.blocksRejected('{"ok":false,"error":"not_authed"}'));
    }

    private class RejectCardsMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody(req.getBody().contains('"carousel"') ? '{"ok":false,"error":"invalid_blocks"}' : '{"ok":true}');
            return res;
        }
    }

    @IsTest
    static void fallsBackToClassicWhenSlackRejectsCards() {
        Test.setMock(HttpCalloutMock.class, new RejectCardsMock());
        OptimaSlackHome.sendInTests = true;
        Test.startTest();
        OptimaSlackHome.publish(user(OFFICER_EMAIL), 'UO');
        Test.stopTest();
        Assert.areEqual(2, OptimaSlackHome.lastPublished.size(), 'cards, then classic');
        Assert.isTrue(JSON.serialize(OptimaSlackHome.lastPublished[0]).contains('"carousel"'));
        Assert.isFalse(JSON.serialize(OptimaSlackHome.lastPublished[1]).contains('"carousel"'));
    }

    @IsTest
    static void digestCardClicksAreAnsweredInAThread() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        Id unassigned = [SELECT Id FROM ApplicationForm WHERE Product_Name__c = 'Home Unassigned' WITH SYSTEM_MODE].Id;
        Map<String, Object> fromDigest = new Map<String, Object>{
            'type' => 'block_actions', 'trigger_id' => 'T1', 'user' => new Map<String, Object>{ 'id' => 'UO' },
            'container' => new Map<String, Object>{ 'type' => 'message', 'channel_id' => 'D1', 'message_ts' => '1.2' },
            'message' => new Map<String, Object>{ 'blocks' => new List<Object>{ new Map<String, Object>{ 'type' => 'carousel' } } },
            'actions' => new List<Object>{ new Map<String, Object>{
                'action_id' => OptimaSlackActions.ASSIGN, 'value' => unassigned, 'block_id' => OptimaSlackDigest.BLOCK_PREFIX + 'u_' + unassigned } }
        };
        Test.startTest();
        System.enqueueJob(new OptimaSlackActions.Interact(JSON.serialize(fromDigest)));
        Test.stopTest();
        Assert.areEqual(1, OptimaSlackActions.lastActions.size());
        Assert.isNull(OptimaSlackActions.lastActions[0].get('blocks'), 'the digest is not rewritten');
        Assert.areEqual('1.2', OptimaSlackActions.lastActions[0].get('ts'), 'the answer goes in its thread');
    }

    @IsTest
    static void othersAreToldWhy() {
        Assert.isTrue(JSON.serialize(OptimaSlackHome.view(null)).contains('couldn'));
        Assert.isTrue(JSON.serialize(OptimaSlackHome.view(user('home.nobody@example.com'))).contains('loan officers and loan managers'));
        Assert.isTrue(OptimaSlackHome.greeting(9).contains('morning'));
        Assert.isTrue(OptimaSlackHome.greeting(20).contains('evening'));
        Assert.areEqual('3h', OptimaSlackHome.duration(Datetime.now().addHours(-3)));
        Assert.areEqual('2d', OptimaSlackHome.duration(Datetime.now().addHours(-50)));
    }

    @IsTest
    static void publishesForTheOpenerAndForEveryoneOnRefresh() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        Test.startTest();
        System.enqueueJob(new OptimaSlackHome.Publish('UO'));
        System.enqueueJob(new OptimaSlackHome.Publish(null));
        Test.stopTest();
        Set<Object> published = new Set<Object>();
        for (Map<String, Object> p : OptimaSlackHome.lastPublished) {
            published.add(p.get('user_id'));
        }
        Assert.isTrue(published.contains('UO'), 'the opener: ' + published);
        Assert.isTrue(published.size() >= 3, 'opener plus each officer and manager: ' + published);
    }

    @IsTest
    static void homeButtonsWork() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        Id approval = [SELECT Id FROM ApplicationForm WHERE Product_Name__c = 'Home Approval' WITH SYSTEM_MODE].Id;
        Map<String, Object> fromHome = new Map<String, Object>{
            'type' => 'block_actions', 'trigger_id' => 'T1', 'user' => new Map<String, Object>{ 'id' => 'UO' },
            'container' => new Map<String, Object>{ 'type' => 'view', 'view_id' => 'V1' },
            'actions' => new List<Object>{ new Map<String, Object>{ 'action_id' => OptimaSlackHome.REFRESH } }
        };
        Test.startTest();
        System.enqueueJob(new OptimaSlackActions.Interact(JSON.serialize(fromHome)));
        Test.stopTest();
        Assert.areEqual('UO', OptimaSlackHome.lastPublished[0].get('user_id'), 'Refresh republishes the clicker\'s Home');

        // A failure from the Home tab goes to the person's DM (there is no channel).
        OptimaSlackActions.decide(new Map<String, Object>{
            'action' => 'approve', 'userId' => user(OFFICER_EMAIL).Id, 'slackUser' => 'UO', 'appId' => approval
        });
        OptimaSlackActions.PostUpdate post = OptimaSlackActions.lastUpdates[0];
        Assert.isFalse(post.success, 'officers cannot give final approval');
        Assert.isNull(post.channel);
    }

    @IsTest
    static void loanChangesRequestOneRefresh() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        OptimaSlackHome.refreshInTests = true;
        ApplicationForm a = [SELECT Id FROM ApplicationForm WHERE Product_Name__c = 'Home Mine' WITH SYSTEM_MODE];
        a.Status__c = 'More Information Required';
        Test.startTest();
        Database.update(a, AccessLevel.SYSTEM_MODE);
        Test.stopTest();
        Assert.isTrue(OptimaSlackHome.refreshWasRequested(), 'status change requests a Home refresh');
    }
}