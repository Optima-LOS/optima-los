@IsTest
private class OptimaPhoneCallLogTest {
    private static final String LINK = 'https://optima.example.com/survey/runtimeApp.app?invitationId=0Ki1';

    private static void settings(Boolean surveyOn) {
        insert new Optima_Phone_Setting__c(SetupOwnerId = UserInfo.getOrganizationId(), Survey_Enabled__c = surveyOn, Twilio_Account_Sid__c = 'ACtest');
    }

    private static Map<String, String> twilioFields(String callSid, String direction, String fromNumber, String toNumber) {
        return new Map<String, String>{ 'CallSid' => callSid, 'Direction' => direction, 'From' => fromNumber, 'To' => toNumber };
    }

    private static Optima_Phone_Call__c logged(String callSid) {
        return [
            SELECT Customer_Number__c, Optima_Number__c, Direction__c, Language__c, Started_At__c, Survey_Status__c, Survey_Note__c, Survey_Link__c, Sms_Message_Sid__c
            FROM Optima_Phone_Call__c
            WHERE Call_Sid__c = :callSid
        ];
    }

    @IsTest
    static void consoleTestCallIsLoggedAndTextedAfterItEnds() {
        settings(true);
        OptimaPhoneCallLog.testInvitationLink = LINK;
        OptimaTwilioMock mock = new OptimaTwilioMock();
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        // A console test call: Twilio (From) calls the customer (To).
        OptimaPhoneCallLog.publish(OptimaPhoneCallLog.STEP_STARTED, twilioFields('CA5', 'outbound-api', '+17372508034', '+919999999999'), 'es');
        Test.getEventBus().deliver();
        Test.stopTest();

        Optima_Phone_Call__c call = logged('CA5');
        Assert.areEqual('+919999999999', call.Customer_Number__c);
        Assert.areEqual('+17372508034', call.Optima_Number__c);
        Assert.areEqual('outbound-api', call.Direction__c);
        Assert.areEqual('es', call.Language__c);
        Assert.isNotNull(call.Started_At__c);
        Assert.areEqual(LINK, call.Survey_Link__c);
        Assert.areEqual(OptimaPhoneCallLog.SENT, call.Survey_Status__c, 'note: ' + call.Survey_Note__c);
        Assert.areEqual('SM123', call.Sms_Message_Sid__c);
    }

    @IsTest
    static void languageChoiceUpdatesTheCall() {
        settings(true);
        OptimaPhoneCallLog.testInvitationLink = LINK;
        Test.setMock(HttpCalloutMock.class, new OptimaTwilioMock());

        Test.startTest();
        OptimaPhoneCallLog.publish(OptimaPhoneCallLog.STEP_STARTED, twilioFields('CA6', 'inbound', '+15550001111', '+17372508034'), 'es');
        OptimaPhoneCallLog.publish(OptimaPhoneCallLog.STEP_LANGUAGE, twilioFields('CA6', 'inbound', '+15550001111', '+17372508034'), 'en');
        Test.getEventBus().deliver();
        Test.stopTest();

        Optima_Phone_Call__c call = logged('CA6');
        Assert.areEqual('+15550001111', call.Customer_Number__c, 'an inbound caller is the From number');
        Assert.areEqual('+17372508034', call.Optima_Number__c);
        Assert.areEqual('en', call.Language__c);
        Assert.areEqual(1, [SELECT COUNT() FROM Optima_Phone_Call__c], 'one record per call');
    }

    @IsTest
    static void missingSurveySkipsTheCall() {
        settings(true);

        Test.startTest();
        OptimaPhoneCallLog.publish(OptimaPhoneCallLog.STEP_STARTED, twilioFields('CA7', 'inbound', '+15550001111', '+17372508034'), 'es');
        Test.getEventBus().deliver();
        Test.stopTest();

        Optima_Phone_Call__c call = logged('CA7');
        Assert.areEqual(OptimaPhoneCallLog.SKIPPED, call.Survey_Status__c);
        Assert.isTrue(call.Survey_Note__c.contains('optima_call_feedback'), call.Survey_Note__c);
    }

    @IsTest
    static void nothingHappensWhenTheSurveyIsOff() {
        settings(false);

        Test.startTest();
        OptimaPhoneCallLog.publish(OptimaPhoneCallLog.STEP_STARTED, twilioFields('CA8', 'inbound', '+15550001111', '+17372508034'), 'es');
        Test.getEventBus().deliver();
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Optima_Phone_Call__c]);
    }

    @IsTest
    static void stepsWithoutACallSidAreIgnored() {
        settings(true);

        Test.startTest();
        OptimaPhoneCallLog.publish(OptimaPhoneCallLog.STEP_STARTED, new Map<String, String>{ 'From' => '+15550001111' }, 'es');
        OptimaPhoneCallLog.publish(OptimaPhoneCallLog.STEP_STARTED, null, 'es');
        OptimaPhoneCallLog.handle(new List<Optima_Phone_Call_Event__e>{ new Optima_Phone_Call_Event__e(Step__c = 'started') });
        Test.getEventBus().deliver();
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Optima_Phone_Call__c]);
    }

    // ---------- callback requests ----------

    private static void callbackSettings(String email) {
        insert new Optima_Phone_Setting__c(
            SetupOwnerId = UserInfo.getOrganizationId(),
            Survey_Enabled__c = false,
            Callback_Request__c = true,
            Callback_Email__c = email
        );
    }

    private static Optima_Phone_Call__c callbackLogged(String callSid) {
        return [
            SELECT Customer_Number__c, Language__c, Survey_Status__c, Callback_Requested_At__c, Callback_Caller_Said__c, Callback_Email_Note__c
            FROM Optima_Phone_Call__c
            WHERE Call_Sid__c = :callSid
        ];
    }

    @IsTest
    static void callbackEmailsTheAdvisorUserEvenWithTheSurveyOff() {
        String myEmail = [SELECT Email FROM User WHERE Id = :UserInfo.getUserId()].Email;
        callbackSettings(myEmail);

        Test.startTest();
        Assert.isTrue(
            OptimaPhoneCallLog.publishCallback(twilioFields('CA9', 'inbound', '+15550001111', '+17372508034'), 'es', ' quiero hablar con un asesor ')
        );
        Test.getEventBus().deliver();
        Test.stopTest();

        Optima_Phone_Call__c call = callbackLogged('CA9');
        Assert.areEqual('+15550001111', call.Customer_Number__c);
        Assert.areEqual('es', call.Language__c);
        Assert.isNotNull(call.Callback_Requested_At__c);
        Assert.areEqual('quiero hablar con un asesor', call.Callback_Caller_Said__c);
        Assert.isTrue(call.Callback_Email_Note__c.startsWith('Email sent to '), call.Callback_Email_Note__c);
        Assert.isTrue(call.Callback_Email_Note__c.containsIgnoreCase(myEmail), call.Callback_Email_Note__c);
        Assert.isNull(call.Survey_Status__c, 'no survey while the survey is off');
    }

    @IsTest
    static void callbackToAnOutsideAddressForAConsoleTestCall() {
        callbackSettings('advisor@example.com');

        Test.startTest();
        OptimaPhoneCallLog.publishCallback(twilioFields('CA10', 'outbound-api', '+17372508034', '+919999999999'), 'en', 'agent please');
        Test.getEventBus().deliver();
        Test.stopTest();

        Optima_Phone_Call__c call = callbackLogged('CA10');
        Assert.areEqual('+919999999999', call.Customer_Number__c, 'a console test call: the customer is the To number');
        Assert.areEqual('Email sent to advisor@example.com', call.Callback_Email_Note__c);
    }

    @IsTest
    static void callbackWithoutAnEmailIsNoted() {
        callbackSettings(null);

        Test.startTest();
        OptimaPhoneCallLog.publishCallback(twilioFields('CA11', 'inbound', '+15550001111', '+17372508034'), 'es', 'asesor');
        Test.getEventBus().deliver();
        Test.stopTest();

        Assert.areEqual('Not sent: the Callback Email setting is blank', callbackLogged('CA11').Callback_Email_Note__c);
    }

    @IsTest
    static void callbackNeedsACallSidAndCountsOncePerCall() {
        callbackSettings('advisor@example.com');

        Test.startTest();
        Assert.isFalse(OptimaPhoneCallLog.publishCallback(new Map<String, String>{ 'From' => '+15550001111' }, 'es', 'asesor'));
        Assert.isFalse(OptimaPhoneCallLog.publishCallback(null, 'es', 'asesor'));
        OptimaPhoneCallLog.publishCallback(twilioFields('CA12', 'inbound', '+15550001111', '+17372508034'), 'es', 'asesor');
        OptimaPhoneCallLog.publishCallback(twilioFields('CA12', 'inbound', '+15550001111', '+17372508034'), 'es', 'otra vez');
        Test.getEventBus().deliver();
        Test.stopTest();

        Assert.areEqual(1, [SELECT COUNT() FROM Optima_Phone_Call__c]);
        Assert.areEqual('asesor', callbackLogged('CA12').Callback_Caller_Said__c, 'the first request counts');
    }

    @IsTest
    static void callbackEmailSaysWhoToCallAndWhatTheySaid() {
        Optima_Phone_Call__c call = new Optima_Phone_Call__c(Call_Sid__c = 'CA13', Customer_Number__c = '+15550001111', Language__c = 'es');
        insert call;
        call = [SELECT Id, Name, Customer_Number__c, Language__c FROM Optima_Phone_Call__c WHERE Id = :call.Id];

        Messaging.SingleEmailMessage mail = OptimaPhoneCallLog.callbackEmail(
            call, Datetime.newInstanceGmt(2026, 11, 17, 12, 0, 0), 'quiero un asesor', 'advisor@example.com', null
        );
        Assert.areEqual('Callback request: please call +15550001111', mail.getSubject());
        Assert.areEqual(new List<String>{ 'advisor@example.com' }, mail.getToAddresses());
        String body = mail.getPlainTextBody();
        Assert.isTrue(body.contains('Please call them back on: +15550001111'), body);
        Assert.isTrue(body.contains('Language: Spanish'), body);
        Assert.isTrue(body.contains('They said: "quiero un asesor"'), body);
        Assert.isTrue(body.contains('Call record: ' + call.Name), body);
        Assert.isTrue(body.contains('/' + call.Id), body);

        User me = [SELECT Id, Name, TimeZoneSidKey FROM User WHERE Id = :UserInfo.getUserId()];
        Messaging.SingleEmailMessage toUser = OptimaPhoneCallLog.callbackEmail(call, System.now(), null, 'x@example.com', me);
        Assert.areEqual(me.Id, toUser.getTargetObjectId(), 'a Salesforce user is emailed by user, not by address');
        Assert.isTrue(toUser.getPlainTextBody().contains('(nothing recorded)'), toUser.getPlainTextBody());
    }
}