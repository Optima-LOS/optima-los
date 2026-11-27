@IsTest
private class OptimaPhoneSurveySenderTest {
    private static final String LINK = 'https://optima.example.com/survey/runtimeApp.app?invitationId=0Ki1';

    private static Optima_Phone_Call__c waitingCall(String language, String accountSid) {
        insert new Optima_Phone_Setting__c(
            SetupOwnerId = UserInfo.getOrganizationId(),
            Survey_Enabled__c = true,
            Twilio_Account_Sid__c = accountSid,
            Assistant_Name__c = 'Olivia'
        );
        Optima_Phone_Call__c call = new Optima_Phone_Call__c(
            Call_Sid__c = 'CA1',
            Customer_Number__c = '+919999999999',
            Optima_Number__c = '+17372508034',
            Language__c = language,
            Survey_Link__c = LINK,
            Survey_Status__c = OptimaPhoneCallLog.WAITING
        );
        insert call;
        return call;
    }

    /** Runs one "has the call ended?" check against the pretend Twilio API. */
    private static Optima_Phone_Call__c check(Optima_Phone_Call__c call, OptimaTwilioMock mock, Integer checkNumber) {
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.enqueueJob(new OptimaPhoneSurveySender(call.Id, checkNumber));
        Test.stopTest();
        return [
            SELECT Survey_Status__c, Survey_Note__c, Sms_Message_Sid__c, Call_Status__c, Duration_Seconds__c, Survey_Checks__c, Survey_Sent_At__c, Ended_At__c
            FROM Optima_Phone_Call__c
            WHERE Id = :call.Id
        ];
    }

    @IsTest
    static void finishedCallGetsTheSurveyTextInSpanish() {
        Optima_Phone_Call__c call = waitingCall('es', 'ACtest');
        OptimaTwilioMock mock = new OptimaTwilioMock();

        Optima_Phone_Call__c result = check(call, mock, 1);

        Assert.areEqual(OptimaPhoneCallLog.SENT, result.Survey_Status__c, 'note: ' + result.Survey_Note__c);
        Assert.areEqual('SM123', result.Sms_Message_Sid__c);
        Assert.areEqual('completed', result.Call_Status__c);
        Assert.areEqual(95, result.Duration_Seconds__c);
        Assert.areEqual(1, result.Survey_Checks__c);
        Assert.isNotNull(result.Survey_Sent_At__c);
        Assert.isNotNull(result.Ended_At__c);
        Assert.isTrue(mock.requests[0].getEndpoint().endsWith('/Accounts/ACtest/Calls/CA1.json'), mock.requests[0].getEndpoint());
        Assert.areEqual('GET', mock.requests[0].getMethod());
        Assert.areEqual(OptimaTwilioClient.AUTH_HEADER, mock.requests[0].getHeader('Authorization'), 'Salesforce fills in the sign-in at send time');
        HttpRequest sms = mock.sms();
        Assert.areEqual(OptimaTwilioClient.AUTH_HEADER, sms.getHeader('Authorization'));
        Assert.isTrue(sms.getEndpoint().startsWith('callout:Optima_Twilio_API/2010-04-01/Accounts/ACtest/'), sms.getEndpoint());
        String body = EncodingUtil.urlDecode(sms.getBody(), 'UTF-8');
        Assert.isTrue(body.contains('To=+919999999999'), body);
        Assert.isTrue(body.contains('From=+17372508034'), body);
        Assert.isTrue(body.contains('¡Gracias por llamar a Optima! ¿Cómo te atendió Olivia? Cuéntanos en 3 preguntas: ' + LINK), body);
    }

    @IsTest
    static void messagesFollowTheCallLanguageAndAssistantName() {
        Assert.areEqual(
            'Thanks for calling Optima! How did Olivia do? Tell us in 3 quick questions: L',
            OptimaPhoneSurveySender.message('en', 'Olivia', 'L')
        );
        Assert.areEqual(
            'Thanks for calling Optima! How did our virtual assistant do? Tell us in 3 quick questions: L',
            OptimaPhoneSurveySender.message('en', null, 'L')
        );
        Assert.areEqual(
            '¡Gracias por llamar a Optima! ¿Cómo te atendió nuestra asistente virtual? Cuéntanos en 3 preguntas: L',
            OptimaPhoneSurveySender.message(null, ' ', 'L')
        );
    }

    @IsTest
    static void smsFromNumberSettingWins() {
        Optima_Phone_Call__c call = waitingCall('en', 'ACtest');
        Optima_Phone_Setting__c setting = Optima_Phone_Setting__c.getOrgDefaults();
        setting.Sms_From_Number__c = '+15550009999';
        update setting;
        OptimaTwilioMock mock = new OptimaTwilioMock();

        check(call, mock, 1);

        String body = EncodingUtil.urlDecode(mock.sms().getBody(), 'UTF-8');
        Assert.isTrue(body.contains('From=+15550009999'), body);
        Assert.isTrue(body.contains('Thanks for calling Optima!'), body);
    }

    @IsTest
    static void smsTemplateSettingSendsTheTwilioTemplateInstead() {
        Optima_Phone_Call__c call = waitingCall('es', 'ACtest');
        Optima_Phone_Setting__c setting = Optima_Phone_Setting__c.getOrgDefaults();
        setting.Sms_Template__c = ' sms_feedback_surveys ';
        update setting;
        OptimaTwilioMock mock = new OptimaTwilioMock();

        Optima_Phone_Call__c result = check(call, mock, 1);

        Assert.areEqual(OptimaPhoneCallLog.SENT, result.Survey_Status__c, 'note: ' + result.Survey_Note__c);
        Assert.areEqual('Sent Twilio template sms_feedback_surveys (no survey link)', result.Survey_Note__c);
        String body = EncodingUtil.urlDecode(mock.sms().getBody(), 'UTF-8');
        Assert.isTrue(body.contains('Body=sms_feedback_surveys'), body);
        Assert.isFalse(body.contains(LINK), body);
    }

    @IsTest
    static void stillRunningCallQueuesAnotherCheck() {
        Optima_Phone_Call__c call = waitingCall('es', 'ACtest');
        OptimaTwilioMock mock = new OptimaTwilioMock();
        mock.callStatus = 'in-progress';

        Optima_Phone_Call__c result = check(call, mock, 1);

        Assert.areEqual(OptimaPhoneCallLog.WAITING, result.Survey_Status__c);
        Assert.areEqual('in-progress', result.Call_Status__c);
        Assert.areEqual(1, OptimaPhoneSurveySender.chainedInTest);
        Assert.isNull(mock.sms());
    }

    @IsTest
    static void lastCheckGivesUp() {
        Optima_Phone_Call__c call = waitingCall('es', 'ACtest');
        OptimaTwilioMock mock = new OptimaTwilioMock();
        mock.callStatus = 'in-progress';

        Optima_Phone_Call__c result = check(call, mock, OptimaPhoneSurveySender.WAIT_MINUTES.size());

        Assert.areEqual(OptimaPhoneCallLog.SKIPPED, result.Survey_Status__c);
        Assert.isTrue(result.Survey_Note__c.contains('still going'), result.Survey_Note__c);
    }

    @IsTest
    static void shortCallsAreSkipped() {
        Optima_Phone_Call__c call = waitingCall('es', 'ACtest');
        OptimaTwilioMock mock = new OptimaTwilioMock();
        mock.duration = '5';

        Optima_Phone_Call__c result = check(call, mock, 1);

        Assert.areEqual(OptimaPhoneCallLog.SKIPPED, result.Survey_Status__c);
        Assert.isTrue(result.Survey_Note__c.contains('shorter than 20 seconds'), result.Survey_Note__c);
        Assert.isNull(mock.sms());
    }

    @IsTest
    static void unansweredCallsAreSkipped() {
        Optima_Phone_Call__c call = waitingCall('es', 'ACtest');
        OptimaTwilioMock mock = new OptimaTwilioMock();
        mock.callStatus = 'no-answer';
        mock.duration = null;

        Optima_Phone_Call__c result = check(call, mock, 1);

        Assert.areEqual(OptimaPhoneCallLog.SKIPPED, result.Survey_Status__c);
        Assert.isTrue(result.Survey_Note__c.contains('no-answer'), result.Survey_Note__c);
    }

    @IsTest
    static void twilioErrorMarksTheSurveyFailed() {
        Optima_Phone_Call__c call = waitingCall('es', 'ACtest');
        OptimaTwilioMock mock = new OptimaTwilioMock();
        mock.smsStatusCode = 400;

        Optima_Phone_Call__c result = check(call, mock, 1);

        Assert.areEqual(OptimaPhoneCallLog.FAILED, result.Survey_Status__c);
        Assert.isTrue(result.Survey_Note__c.contains('Twilio 400: The number is unverified'), result.Survey_Note__c);
    }

    @IsTest
    static void missingAccountSidFails() {
        Optima_Phone_Call__c call = waitingCall('es', null);

        Optima_Phone_Call__c result = check(call, new OptimaTwilioMock(), 1);

        Assert.areEqual(OptimaPhoneCallLog.FAILED, result.Survey_Status__c);
        Assert.isTrue(result.Survey_Note__c.contains('Twilio_Account_Sid__c'), result.Survey_Note__c);
    }

    @IsTest
    static void callsNoLongerWaitingAreLeftAlone() {
        Optima_Phone_Call__c call = waitingCall('es', 'ACtest');
        call.Survey_Status__c = OptimaPhoneCallLog.SENT;
        update call;
        OptimaTwilioMock mock = new OptimaTwilioMock();

        check(call, mock, 1);

        Assert.areEqual(0, mock.requests.size());
    }

    @IsTest
    static void scheduleQueuesTheFirstCheckAndStopsAfterTheLast() {
        Optima_Phone_Call__c call = waitingCall('es', 'ACtest');
        Test.setMock(HttpCalloutMock.class, new OptimaTwilioMock());

        Test.startTest();
        Assert.isNull(OptimaPhoneSurveySender.schedule(call.Id, 1));
        Assert.isTrue(OptimaPhoneSurveySender.schedule(call.Id, OptimaPhoneSurveySender.WAIT_MINUTES.size() + 1).contains('still going'));
        Test.stopTest();

        Assert.areEqual(OptimaPhoneCallLog.SENT, [SELECT Survey_Status__c FROM Optima_Phone_Call__c WHERE Id = :call.Id].Survey_Status__c);
    }

    @IsTest
    static void callerNumberIsNeeded() {
        Optima_Phone_Call__c call = new Optima_Phone_Call__c(Customer_Number__c = 'anonymous', Survey_Link__c = LINK);
        OptimaTwilioClient.CallInfo info = new OptimaTwilioClient.CallInfo();
        info.status = 'completed';
        info.durationSeconds = 60;

        Assert.areEqual('No caller number to text', OptimaPhoneSurveySender.skipReason(call, info, new Optima_Phone_Setting__c()));
        call.Customer_Number__c = '+15550001111';
        call.Survey_Link__c = null;
        Assert.areEqual('No survey link', OptimaPhoneSurveySender.skipReason(call, info, new Optima_Phone_Setting__c()));
    }
}