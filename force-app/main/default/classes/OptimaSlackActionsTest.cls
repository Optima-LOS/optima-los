@IsTest
private class OptimaSlackActionsTest {

    private static final String MANAGER_EMAIL = 'slack.manager@example.com';

    private class SlackMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody(req.getEndpoint().contains('users.info')
                ? '{"ok":true,"user":{"id":"UM","profile":{"email":"' + MANAGER_EMAIL + '"}}}'
                : req.getEndpoint().contains('views.open') ? '{"ok":true,"view":{"id":"V1","hash":"h1"}}'
                : '{"ok":true,"ts":"1"}');
            return res;
        }
    }

    @TestSetup
    static void setup() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        System.runAs(new User(Id = UserInfo.getUserId())) {
            User manager = new User(
                Alias = 'slkmgr', Email = MANAGER_EMAIL, EmailEncodingKey = 'UTF-8', FirstName = 'Khateeja', LastName = 'Test',
                LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/El_Salvador',
                ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1].Id,
                UserName = 'optima.slkmgr.' + Datetime.now().getTime() + '@example.com'
            );
            User nobody = manager.clone();
            nobody.Alias = 'slknone';
            nobody.Email = 'slack.nobody@example.com';
            nobody.UserName = 'optima.slknone.' + Datetime.now().getTime() + '@example.com';
            insert new List<User>{ manager, nobody };
            OptimaTestDataFactory.grantLendingLicenses(new Set<Id>{ manager.Id });
            Id managerSet = [SELECT Id FROM PermissionSet WHERE Name = 'Optima_Loan_Manager'].Id;
            insert new PermissionSetAssignment(AssigneeId = manager.Id, PermissionSetId = managerSet);
        }
        List<ApplicationForm> forms = new List<ApplicationForm>{
            new ApplicationForm(Status__c = 'Pending Manager Approval', Product_Name__c = 'Slack Loan', Requested_Amount__c = 9000),
            new ApplicationForm(Status__c = 'Under Review', Product_Name__c = 'Slack Queue Loan', Requested_Amount__c = 3000)
        };
        Database.insert(forms, AccessLevel.SYSTEM_MODE);
        OptimaTestDataFactory.addPrimaryApplicants(new List<ApplicationForm>{ forms[0] },
            new Applicant(FirstName = 'Rosa', LastName = 'Lopez'));
    }

    private static User manager() {
        return [SELECT Id, Name, FirstName FROM User WHERE Email = :MANAGER_EMAIL LIMIT 1];
    }

    private static ApplicationForm app(String product) {
        return [SELECT Id, Name, Status__c, Approved_Amount__c, Manager_Reviewed_By__c, OwnerId
                FROM ApplicationForm WHERE Product_Name__c = :product WITH SYSTEM_MODE];
    }

    private static List<Object> postBlocks() {
        return (List<Object>) JSON.deserializeUntyped('[{"type":"header","text":{"type":"plain_text","text":"Ready"}},'
            + '{"type":"actions","elements":[{"type":"button","action_id":"optima_approve","value":"x"},'
            + '{"type":"button","action_id":"optima_link_0","url":"https://example.com/app"}]},'
            + '{"type":"context","elements":[{"type":"mrkdwn","text":"Sent from Salesforce"}]}]');
    }

    private static String click(String actionId, Id appId) {
        return JSON.serialize(new Map<String, Object>{
            'type' => 'block_actions', 'trigger_id' => 'T1', 'user' => new Map<String, Object>{ 'id' => 'UM' },
            'container' => new Map<String, Object>{ 'channel_id' => 'C1', 'message_ts' => '100.1' },
            'message' => new Map<String, Object>{ 'blocks' => postBlocks() },
            'actions' => new List<Object>{ new Map<String, Object>{ 'action_id' => actionId, 'value' => appId } }
        });
    }

    @IsTest
    static void approveClickOpensThePopUpAndKeepsThePost() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        Id appId = app('Slack Loan').Id;
        Test.startTest();
        System.enqueueJob(new OptimaSlackActions.Interact(click(OptimaSlackActions.APPROVE, appId)));
        Test.stopTest();

        Map<String, Object> call = OptimaSlackActions.lastCalls[0];
        Assert.areEqual('views.open', call.get('method'));
        String view = JSON.serialize(call.get('body'));
        Assert.isTrue(view.contains('"callback_id":"optima_approve"'), view);
        Assert.isTrue(view.contains('9000.00'), 'amount pre-filled: ' + view);
        Assert.isTrue(view.contains('Summary'), 'loan summary in the pop-up: ' + view);
        Map<String, Object> viewUpdate = OptimaSlackActions.lastCalls[1];
        Assert.areEqual('views.update', viewUpdate.get('method'), 'the AI assessment is added to the open pop-up');
        Assert.areEqual('V1', ((Map<String, Object>) viewUpdate.get('body')).get('view_id'));
        Assert.areEqual(1, [SELECT COUNT() FROM Optima_Copilot_Pending__c WHERE Slack_User_Id__c = 'M100.1' WITH SYSTEM_MODE]);
    }

    @IsTest
    static void popUpExplainsWhenTheDecisionIsNotPossible() {
        User mgr = manager();
        String wrongStage = JSON.serialize(OptimaSlackActions.decisionView(OptimaSlackActions.APPROVE, app('Slack Queue Loan').Id, mgr, 'C1', '1'));
        Assert.isTrue(wrongStage.contains('nothing to decide'), wrongStage);
        Assert.isFalse(wrongStage.contains('"submit"'), 'no submit button on a notice');

        User nobody = [SELECT Id, Name, FirstName FROM User WHERE Email = 'slack.nobody@example.com' LIMIT 1];
        String noPermission = JSON.serialize(OptimaSlackActions.decisionView(OptimaSlackActions.REJECT, app('Slack Loan').Id, nobody, 'C1', '1'));
        Assert.isTrue(noPermission.contains('Only loan managers'), noPermission);

        String reject = JSON.serialize(OptimaSlackActions.decisionView(OptimaSlackActions.REJECT, app('Slack Loan').Id, mgr, 'C1', '1'));
        Assert.isTrue(reject.contains('Reason for rejection'), reject);
        Assert.isTrue(reject.contains('Summary'), 'the loan summary comes first: ' + reject);
        Assert.isTrue(reject.contains('AI assessment loading'), 'the assessment follows: ' + reject);
        Assert.isFalse(reject.contains('optima_link_summary'), 'no buttons inside the pop-up');
    }

    @IsTest
    static void clicksAndSubmissionsAreHandedOnAsTheSlackUser() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        Id appId = app('Slack Queue Loan').Id;
        String submission = JSON.serialize(new Map<String, Object>{
            'type' => 'view_submission', 'user' => new Map<String, Object>{ 'id' => 'UM' },
            'view' => new Map<String, Object>{
                'callback_id' => OptimaSlackActions.APPROVE,
                'private_metadata' => JSON.serialize(new Map<String, Object>{ 'appId' => appId, 'channel' => 'C1', 'ts' => '100.1' }),
                'state' => new Map<String, Object>{ 'values' => new Map<String, Object>{
                    'amount' => new Map<String, Object>{ 'value' => new Map<String, Object>{ 'value' => '$8,000' } },
                    'text' => new Map<String, Object>{ 'value' => new Map<String, Object>{ 'value' => null } }
                } }
            }
        });
        Test.startTest();
        System.enqueueJob(new OptimaSlackActions.Interact(submission));
        Test.stopTest();
        Map<String, Object> approve = OptimaSlackActions.lastActions[0];
        Assert.areEqual('approve', approve.get('action'));
        Assert.areEqual('$8,000', approve.get('amount'));
        Assert.areEqual('100.1', approve.get('ts'));
    }

    @IsTest
    static void assignClickIsHandedOn() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        Id appId = app('Slack Queue Loan').Id;
        Test.startTest();
        System.enqueueJob(new OptimaSlackActions.Interact(click(OptimaSlackActions.ASSIGN, appId)));
        Test.stopTest();
        Map<String, Object> assign = OptimaSlackActions.lastActions[0];
        Assert.areEqual('assign', assign.get('action'));
        Assert.areEqual(manager().Id, assign.get('userId'));
    }

    @IsTest
    static void decisionsRunAsTheManagerAndRewriteThePost() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        ApplicationForm a = app('Slack Loan');
        User mgr = manager();
        Database.insert(new Optima_Copilot_Pending__c(Slack_User_Id__c = 'M100.1', Action__c = 'message',
            Detail__c = JSON.serialize(postBlocks())), AccessLevel.SYSTEM_MODE);

        Test.startTest();
        OptimaSlackActions.decide(new Map<String, Object>{
            'kind' => 'slack_action', 'action' => 'approve', 'userId' => mgr.Id, 'slackUser' => 'UM',
            'appId' => a.Id, 'channel' => 'C1', 'ts' => '100.1', 'amount' => '$8,000', 'text' => 'Good history'
        });
        OptimaSlackActions.PostUpdate post = OptimaSlackActions.lastUpdates[0];
        Assert.isTrue(post.success, post.text);
        Assert.isTrue(post.text.contains('Approved by ' + mgr.Name), post.text);
        System.enqueueJob(post);
        Test.stopTest();

        ApplicationForm after = app('Slack Loan');
        Assert.areEqual('Approved', after.Status__c);
        Assert.areEqual(8000, after.Approved_Amount__c);
        Assert.areEqual(mgr.Id, after.Manager_Reviewed_By__c, 'recorded as the manager who clicked');

        Map<String, Object> updateCall = OptimaSlackActions.lastCalls[OptimaSlackActions.lastCalls.size() - 1];
        Assert.areEqual('chat.update', updateCall.get('method'));
        String blocks = JSON.serialize(updateCall.get('body'));
        Assert.isFalse(blocks.contains('optima_approve'), 'decision buttons removed: ' + blocks);
        Assert.isTrue(blocks.contains('https://example.com/app'), 'Open link kept');
        Assert.areEqual(0, [SELECT COUNT() FROM Optima_Copilot_Pending__c WITH SYSTEM_MODE], 'stored post cleaned up');
    }

    @IsTest
    static void failuresAreToldOnlyToTheClicker() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        ApplicationForm a = app('Slack Queue Loan');
        OptimaSlackActions.decide(new Map<String, Object>{
            'action' => 'reject', 'userId' => manager().Id, 'slackUser' => 'UM',
            'appId' => a.Id, 'channel' => 'C1', 'ts' => '100.1', 'text' => 'No'
        });
        OptimaSlackActions.PostUpdate post = OptimaSlackActions.lastUpdates[0];
        Assert.isFalse(post.success, 'manager cannot reject at the officer stage');

        Test.startTest();
        System.enqueueJob(post);
        Test.stopTest();
        Assert.areEqual('chat.postEphemeral', OptimaSlackActions.lastCalls[0].get('method'));

        OptimaSlackActions.decide(new Map<String, Object>{
            'action' => 'assign', 'userId' => manager().Id, 'slackUser' => 'UM', 'appId' => a.Id,
            'channel' => 'C1', 'ts' => '100.1', 'blocks' => postBlocks()
        });
        Assert.isTrue(OptimaSlackActions.lastUpdates[1].success, OptimaSlackActions.lastUpdates[1].text);
        Assert.areEqual(manager().Id, app('Slack Queue Loan').OwnerId);
    }

    @IsTest
    static void readsAmounts() {
        Assert.areEqual(8000, OptimaSlackActions.parseAmount('$8,000'));
        Assert.areEqual(8000.5, OptimaSlackActions.parseAmount('8000.50'));
        Assert.areEqual(12.5, OptimaSlackActions.parseAmount('12,50'));
        Assert.isNull(OptimaSlackActions.parseAmount('abc'));
        Assert.isNull(OptimaSlackActions.parseAmount('0'));
    }
}