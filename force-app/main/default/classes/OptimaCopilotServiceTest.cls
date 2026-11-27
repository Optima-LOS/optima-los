@IsTest
private class OptimaCopilotServiceTest {

    private static final String OFFICER_EMAIL = 'copilot.officer@example.com';
    private static String parentNumber = 'AF-00000000';
    private static String fileInfo = '{"ok":true,"file":{"id":"F1","mimetype":"audio/webm","transcription":'
        + '{"status":"complete","preview":{"content":"what is on my plate","has_more":false}}}}';

    private class SlackMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            String endpoint = req.getEndpoint();
            if (endpoint.contains('users.info')) {
                res.setBody('{"ok":true,"user":{"id":"U1","profile":{"email":"' + OFFICER_EMAIL + '"}}}');
            } else if (endpoint.contains('files.info')) {
                res.setBody(fileInfo);
            } else if (endpoint.contains('conversations.replies')) {
                res.setBody('{"ok":true,"messages":[{"text":"Ready for manager approval: ' + parentNumber + '","ts":"9.9"}]}');
            } else {
                res.setBody('{"ok":true,"ts":"1"}');
            }
            return res;
        }
    }

    @TestSetup
    static void setup() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        System.runAs(new User(Id = UserInfo.getUserId())) {
            User officer = newUser('cpoffice', OFFICER_EMAIL);
            User nobody = newUser('cpnobody', 'copilot.nobody@example.com');
            insert new List<User>{ officer, nobody };
            OptimaTestDataFactory.grantLendingLicenses(new Set<Id>{ officer.Id });
            Id officerSet = [SELECT Id FROM PermissionSet WHERE Name = 'Optima_Loan_Officer'].Id;
            insert new PermissionSetAssignment(AssigneeId = officer.Id, PermissionSetId = officerSet);
        }
        ApplicationForm form = new ApplicationForm(Status__c = 'Under Review', Product_Name__c = 'Copilot Loan',
            Requested_Amount__c = 4000, Submitted_Date__c = Datetime.now().addHours(-3));
        Database.insert(form, AccessLevel.SYSTEM_MODE);
        OptimaTestDataFactory.addPrimaryApplicants(new List<ApplicationForm>{ form },
            new Applicant(FirstName = 'Rosa', LastName = 'Lopez'));
    }

    private static User newUser(String alias, String email) {
        return new User(
            Alias = alias, Email = email, EmailEncodingKey = 'UTF-8', FirstName = 'Test', LastName = alias,
            LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/El_Salvador',
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1].Id,
            UserName = 'optima.' + alias + '.' + Datetime.now().getTime() + '@example.com'
        );
    }

    private static User officer() {
        return [SELECT Id FROM User WHERE Email = :OFFICER_EMAIL LIMIT 1];
    }

    private static ApplicationForm app() {
        return [SELECT Id, Name, Status__c, Rejection_Reason__c, Officer_Reviewed_By__c, OwnerId
                FROM ApplicationForm WHERE Product_Name__c = 'Copilot Loan' WITH SYSTEM_MODE];
    }

    private static String ask(Id userId, Map<String, Object> intent) {
        return OptimaCopilotService.decide(new Map<String, Object>{
            'kind' => 'decide', 'slackUser' => 'U1', 'userId' => userId, 'channel' => 'D1', 'thread' => null, 'intent' => intent
        }).text;
    }

    @IsTest
    static void readsMessagesIntoIntents() {
        OptimaCopilotService.fakeModelResponse = '```json\n{"intent":"status","application":"12","language":"en"}\n```';
        Map<String, Object> intent = OptimaCopilotService.understand('where is AF-12 at?');
        Assert.areEqual('status', intent.get('intent'));
        Assert.areEqual('AF-00000012', intent.get('application'));

        Assert.areEqual('confirm', OptimaCopilotService.understand('yes').get('intent'));
        Assert.areEqual('es', OptimaCopilotService.understand('sí').get('language'));
        Assert.areEqual('cancel', OptimaCopilotService.understand('no').get('intent'));

        OptimaCopilotService.fakeModelResponse = 'not json';
        Assert.areEqual('help', OptimaCopilotService.understand('blah').get('intent'), 'falls back to help');

        Assert.areEqual('status of AF-1 a@b.com', OptimaCopilotService.cleanText('<@U0BOT> status of AF-1 <mailto:a@b.com|a@b.com>'));
    }

    @IsTest
    static void answersQuestionsForTheMatchedUser() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        Id officerId = officer().Id;
        ApplicationForm a = app();

        String status = ask(officerId, new Map<String, Object>{ 'intent' => 'status', 'application' => a.Name });
        Assert.isTrue(status.contains(a.Name), status);
        Assert.isTrue(ask(officerId, new Map<String, Object>{ 'intent' => 'my_queue' }).startsWith('Your queue'));
        Assert.isTrue(ask(officerId, new Map<String, Object>{ 'intent' => 'team_pending' }).contains(a.Name));
        Assert.isTrue(ask(officerId, new Map<String, Object>{ 'intent' => 'documents', 'application' => a.Name }).contains(a.Name));
        Assert.isTrue(ask(officerId, new Map<String, Object>{ 'intent' => 'help' }).contains('Optima Loan Agent'));
        Assert.isTrue(ask(officerId, new Map<String, Object>{ 'intent' => 'status' }).contains(a.Name),
            'no number: the application asked about last');

        Id nobodyId = [SELECT Id FROM User WHERE Email = 'copilot.nobody@example.com' LIMIT 1].Id;
        Assert.isTrue(ask(nobodyId, new Map<String, Object>{ 'intent' => 'my_queue' }).contains('loan officers and loan managers'));
    }

    @IsTest
    static void listsApplicationsByStatus() {
        Id officerId = officer().Id;
        ApplicationForm a = app();

        String inReview = ask(officerId, new Map<String, Object>{ 'intent' => 'search', 'status' => 'Under Review' });
        Assert.isTrue(inReview.startsWith('*Under Review applications*') && inReview.contains(a.Name), inReview);
        Assert.areEqual('No rejected applications.', ask(officerId, new Map<String, Object>{ 'intent' => 'search', 'status' => 'Rejected' }));
        Assert.areEqual('No rejected applications match "Rosa".',
            ask(officerId, new Map<String, Object>{ 'intent' => 'search', 'status' => 'Rejected', 'query' => 'Rosa' }));

        ask(officerId, new Map<String, Object>{ 'intent' => 'search', 'query' => 'Rosa' });
        Assert.isTrue(ask(officerId, new Map<String, Object>{ 'intent' => 'documents' }).contains(a.Name),
            'one match: the next question is about it');
    }

    @IsTest
    static void decisionsWaitForConfirmationAndRunAsTheSlackUser() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        Id officerId = officer().Id;
        String appNumber = app().Name;

        Assert.isTrue(ask(officerId, new Map<String, Object>{ 'intent' => 'reject', 'application' => appNumber })
            .contains('What is the reason'));
        Assert.isTrue(ask(officerId, new Map<String, Object>{ 'intent' => 'final_approve', 'application' => appNumber })
            .contains('Only loan managers'));

        String question = ask(officerId, new Map<String, Object>{ 'intent' => 'reject', 'application' => appNumber, 'text' => 'Income not verified' });
        Assert.isTrue(question.contains('Reply *yes*'), question);
        Assert.areEqual('Under Review', app().Status__c, 'nothing changes before yes');

        Assert.isTrue(ask(officerId, new Map<String, Object>{ 'intent' => 'cancel' }).contains('cancelled'));
        Assert.isTrue(ask(officerId, new Map<String, Object>{ 'intent' => 'confirm' }).contains('nothing waiting'));

        ask(officerId, new Map<String, Object>{ 'intent' => 'reject', 'application' => appNumber, 'text' => 'Income not verified' });
        Test.startTest();
        String done = ask(officerId, new Map<String, Object>{ 'intent' => 'confirm' });
        Test.stopTest();
        Assert.isTrue(done.startsWith(':white_check_mark:'), done);

        ApplicationForm after = app();
        Assert.areEqual('Rejected', after.Status__c);
        Assert.areEqual(officerId, after.Officer_Reviewed_By__c, 'recorded as the Slack user, not the integration user');
        Assert.areEqual(officerId, [SELECT Reviewed_By__c FROM Application_Review__c WHERE Application__c = :after.Id].Reviewed_By__c);
        Assert.isFalse(OptimaActor.isActing(), 'actor cleared after the request');
    }

    @IsTest
    static void assignsToTheSlackUser() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        Id officerId = officer().Id;
        String reply = ask(officerId, new Map<String, Object>{ 'intent' => 'assign_to_me', 'application' => app().Name });
        Assert.isTrue(reply.contains('assigned to you'), reply);
        Assert.areEqual(officerId, app().OwnerId);
    }

    @IsTest
    static void understandMatchesTheSlackMemberAndHandsOn() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        OptimaCopilotService.fakeModelResponse = '{"intent":"my_queue","language":"en"}';
        String raw = JSON.serialize(new Map<String, Object>{
            'type' => 'event_callback',
            'event' => new Map<String, Object>{ 'type' => 'app_mention', 'user' => 'U1', 'channel' => 'C1', 'ts' => '111.1', 'text' => '<@UBOT> what is on my plate?' }
        });
        Test.startTest();
        System.enqueueJob(new OptimaCopilotService.Understand(raw));
        Test.stopTest();

        Assert.areEqual(1, OptimaCopilotService.lastDecideEvents.size());
        Map<String, Object> decide = OptimaCopilotService.lastDecideEvents[0];
        Assert.areEqual(officer().Id, decide.get('userId'));
        Assert.areEqual('111.1', decide.get('thread'), 'mentions are answered in a thread');
        Assert.areEqual('what is on my plate?', decide.get('text'));
    }

    @IsTest
    static void understandsVoiceClips() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        OptimaCopilotService.fakeModelResponse = '{"intent":"my_queue","language":"en"}';
        String raw = JSON.serialize(new Map<String, Object>{
            'type' => 'event_callback',
            'event' => new Map<String, Object>{ 'type' => 'message', 'subtype' => 'file_share', 'channel_type' => 'im',
                'user' => 'U1', 'channel' => 'D1', 'ts' => '222.1', 'text' => '',
                'files' => new List<Object>{ new Map<String, Object>{ 'id' => 'F1', 'mimetype' => 'audio/webm' } } }
        });
        Test.startTest();
        System.enqueueJob(new OptimaCopilotService.Understand(raw));
        Test.stopTest();

        Assert.areEqual(1, OptimaCopilotService.lastDecideEvents.size());
        Map<String, Object> decide = OptimaCopilotService.lastDecideEvents[0];
        Assert.areEqual('what is on my plate', decide.get('text'));
        Assert.areEqual('what is on my plate', decide.get('heard'));

        decide.put('intent', new Map<String, Object>{ 'intent' => 'help', 'language' => 'en' });
        OptimaCopilotService.Reply reply = OptimaCopilotService.decide((Map<String, Object>) JSON.deserializeUntyped(JSON.serialize(decide)));
        Assert.areEqual('what is on my plate', reply.heard);

        decide.put('intent', new Map<String, Object>{ 'intent' => 'status', 'application' => 'AF-99999999', 'language' => 'en' });
        OptimaCopilotService.Reply warning = OptimaCopilotService.decide((Map<String, Object>) JSON.deserializeUntyped(JSON.serialize(decide)));
        Assert.areEqual('what is on my plate', warning.heard, 'warnings show what was heard too');

        List<Object> card = new List<Object>{ new Map<String, Object>{ 'type' => 'section' } };
        String out = OptimaCopilotService.withHeard('status of AF6', 'AF-00000006 summary', card);
        Assert.isTrue(out.startsWith(':studio_microphone: _Heard:_ "status of AF6"\n\nAF-00000006'), out);
        Assert.areEqual('context', ((Map<String, Object>) card[0]).get('type'), 'the card starts with the Heard line');
        Assert.areEqual('typed', OptimaCopilotService.withHeard(null, 'typed', null));
    }

    private static String voiceEvent() {
        return JSON.serialize(new Map<String, Object>{
            'type' => 'event_callback',
            'event' => new Map<String, Object>{ 'type' => 'message', 'subtype' => 'file_share', 'channel_type' => 'im',
                'user' => 'U1', 'channel' => 'D1', 'ts' => '333.1', 'text' => '',
                'files' => new List<Object>{ new Map<String, Object>{ 'id' => 'F1', 'mimetype' => 'audio/mp4' } } }
        });
    }

    @IsTest
    static void acknowledgesVoiceClipsWhileSlackTranscribes() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        fileInfo = '{"ok":true,"file":{"id":"F1","mimetype":"audio/mp4","transcription":{"status":"none"}}}';
        Test.startTest();
        new OptimaCopilotService.Understand(voiceEvent()).execute(null);
        new OptimaCopilotService.Understand(voiceEvent(), 4).execute(null);
        Test.stopTest();

        Assert.areEqual(0, OptimaCopilotService.lastDecideEvents.size(), 'nothing to answer without a transcript');
        Assert.areEqual(2, OptimaCopilotService.lastReplies.size());
        Assert.isTrue(OptimaCopilotService.lastReplies[0].text.contains('Got your voice note'), OptimaCopilotService.lastReplies[0].text);
        Assert.isTrue(OptimaCopilotService.lastReplies[1].text.contains('couldn\'t make out'), 'gives up after the last check');
    }

    @IsTest
    static void explainsAMissingFilesScope() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        fileInfo = '{"ok":false,"error":"missing_scope"}';
        Test.startTest();
        new OptimaCopilotService.Understand(voiceEvent()).execute(null);
        Test.stopTest();
        Assert.isTrue(OptimaCopilotService.lastReplies[0].text.contains('files:read'), OptimaCopilotService.lastReplies[0].text);
    }

    @IsTest
    static void handleRoutesEvents() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        Map<String, Object> decide = new Map<String, Object>{
            'kind' => 'decide', 'slackUser' => 'U1', 'userId' => officer().Id, 'channel' => 'D1',
            'intent' => new Map<String, Object>{ 'intent' => 'help', 'language' => 'es' }
        };
        OptimaCopilotService.handle(new List<Optima_Copilot_Request__e>{
            new Optima_Copilot_Request__e(Payload__c = JSON.serialize(decide))
        });
        Assert.areEqual(1, OptimaCopilotService.lastReplies.size());
        Assert.areEqual('es', OptimaCopilotService.lastReplies[0].language);
    }

    @IsTest
    static void routesHomeAndButtonEvents() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        String homeOpened = JSON.serialize(new Map<String, Object>{ 'type' => 'event_callback',
            'event' => new Map<String, Object>{ 'type' => 'app_home_opened', 'user' => 'U1', 'tab' => 'home' } });
        String click = JSON.serialize(new Map<String, Object>{ 'type' => 'block_actions', 'user' => new Map<String, Object>{ 'id' => 'U1' },
            'container' => new Map<String, Object>{ 'type' => 'view' },
            'actions' => new List<Object>{ new Map<String, Object>{ 'action_id' => OptimaSlackHome.REFRESH } } });
        Test.startTest();
        OptimaCopilotService.handle(new List<Optima_Copilot_Request__e>{
            new Optima_Copilot_Request__e(Payload__c = homeOpened),
            new Optima_Copilot_Request__e(Payload__c = '{"kind":"home_refresh"}'),
            new Optima_Copilot_Request__e(Payload__c = JSON.serialize(new Map<String, Object>{ 'kind' => 'interaction', 'payload' => click })),
            new Optima_Copilot_Request__e(Payload__c = JSON.serialize(new Map<String, Object>{ 'kind' => 'slack_action', 'action' => 'assign',
                'userId' => officer().Id, 'slackUser' => 'U1', 'appId' => app().Id }))
        });
        Test.stopTest();
        Assert.areEqual(officer().Id, app().OwnerId, 'slack_action handled');
        Assert.isFalse(OptimaSlackHome.lastPublished.isEmpty(), 'Home published for the opener');
    }

    @IsTest
    static void summarizesAnApplicationAndRemembersIt() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        Id officerId = officer().Id;
        ApplicationForm a = app();
        Database.insert(new DocumentChecklistItem(Name = 'ID document (front)', ParentRecordId = a.Id, IsRequired = true,
            Status = 'Rejected', Comments = 'Blurry photo'), AccessLevel.SYSTEM_MODE);

        OptimaCopilotService.Reply r = OptimaCopilotService.decide(new Map<String, Object>{
            'kind' => 'decide', 'slackUser' => 'U1', 'userId' => officerId, 'channel' => 'D1',
            'intent' => new Map<String, Object>{ 'intent' => 'summarize', 'application' => a.Name }
        });
        Assert.isNotNull(r.summaryFacts, 'facts handed to the AI');
        Assert.isTrue(r.summaryFacts.contains('Documents: 0 of 1 verified'), r.summaryFacts);
        Assert.isTrue(r.summaryFacts.contains('Blurry photo'), 'reviewer note included');
        Assert.isTrue(r.linkText.contains('Open ' + a.Name), r.linkText);
        OptimaCopilotSummary.Data data = (OptimaCopilotSummary.Data) JSON.deserialize(r.summaryJson, OptimaCopilotSummary.Data.class);
        Assert.isTrue(OptimaCopilotSummary.prompt(data, 'es').contains('Spanish'));
        Map<String, Object> ai = OptimaCopilotSummary.parseAi('```json {"assessment":"Early stage.","strengths":["6 years in business"],'
            + '"risks":["ID rejected"],"recommendation":"request_information","next_step":"Ask for a clear ID."} ```');
        String card = JSON.serialize(OptimaCopilotSummary.blocks(data, ai, 'en'));
        Assert.isTrue(card.contains('Request more information'), card);
        Assert.isTrue(card.contains(':large_red_square:'), 'rejected document in the bar');
        Assert.isTrue(card.contains('Blurry photo'), card);
        Assert.isTrue(JSON.serialize(OptimaCopilotSummary.blocks(data, null, 'es')).contains('no disponible'), 'Spanish card without AI');
        Assert.isNull(OptimaCopilotSummary.parseAi('not json'));

        // "summarize it" without a number: the application asked about last.
        OptimaCopilotService.Reply again = OptimaCopilotService.decide(new Map<String, Object>{
            'kind' => 'decide', 'slackUser' => 'U1', 'userId' => officerId, 'channel' => 'D1',
            'intent' => new Map<String, Object>{ 'intent' => 'summarize' }
        });
        Assert.isTrue(again.summaryFacts.contains(a.Name), again.text);
    }

    @IsTest
    static void summarizeThisInAPostThread() {
        Test.setMock(HttpCalloutMock.class, new SlackMock());
        parentNumber = app().Name;
        OptimaCopilotService.fakeModelResponse = '{"intent":"summarize","language":"en"}';
        String raw = JSON.serialize(new Map<String, Object>{
            'type' => 'event_callback',
            'event' => new Map<String, Object>{ 'type' => 'app_mention', 'user' => 'U1', 'channel' => 'C1', 'ts' => '10.1',
                'thread_ts' => '9.9', 'text' => '<@UBOT> summarize this' }
        });
        Test.startTest();
        System.enqueueJob(new OptimaCopilotService.Understand(raw));
        Test.stopTest();
        Map<String, Object> intent = (Map<String, Object>) OptimaCopilotService.lastDecideEvents[0].get('intent');
        Assert.areEqual(parentNumber, intent.get('application'), 'number taken from the post the thread is under');
    }
}