@IsTest
private class OptimaPhoneWhisperTest {
    private static void setup(Boolean withKey) {
        insert new Optima_Phone_Setting__c(SetupOwnerId = UserInfo.getOrganizationId(), Twilio_Account_Sid__c = 'AC123');
        if (withKey) {
            insert new Optima_Copilot_Setting__c(SetupOwnerId = UserInfo.getOrganizationId(), Groq_Api_Key__c = 'test-groq-key');
        }
    }

    @IsTest
    static void transcribesTheRecording() {
        setup(true);
        OptimaPhoneAgentMock mock = new OptimaPhoneAgentMock('ok');
        mock.twilio = new OptimaTwilioMock();
        mock.groqText = '  jhonsmith@yopmail.com ';
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        Assert.isTrue(OptimaPhoneWhisper.available());
        Assert.areEqual('jhonsmith@yopmail.com', OptimaPhoneWhisper.transcribe('RE1', 'en'));
        Test.stopTest();
        Assert.areEqual(1, mock.groqCalls);
    }

    @IsTest
    static void nothingWithoutAKeyOrRecording() {
        setup(false);
        Assert.isFalse(OptimaPhoneWhisper.available());
        Assert.isNull(OptimaPhoneWhisper.transcribe('RE1', 'en'));
    }

    @IsTest
    static void failuresReturnNull() {
        setup(true);
        OptimaPhoneAgentMock mock = new OptimaPhoneAgentMock('ok');
        mock.twilio = new OptimaTwilioMock();
        mock.twilio.recordingStatusCode = 404;
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        Assert.isNull(OptimaPhoneWhisper.transcribe('RE1', 'es'), 'No recording');
        Assert.isNull(OptimaPhoneWhisper.transcribe(null, 'en'));
        mock.twilio.recordingStatusCode = 200;
        mock.groqStatus = 500;
        Assert.isNull(OptimaPhoneWhisper.transcribe('RE1', 'en'), 'Groq error');
        Test.stopTest();
    }

    @IsTest
    static void promptsInTheCallLanguage() {
        Assert.isTrue(OptimaPhoneWhisper.prompt('es').contains('arroba'));
        Assert.isTrue(OptimaPhoneWhisper.prompt('en').contains('at gmail dot com'));
    }
}
