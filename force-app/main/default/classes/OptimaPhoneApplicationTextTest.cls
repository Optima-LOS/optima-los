@IsTest
private class OptimaPhoneApplicationTextTest {
    private static final String CALL_SID = 'CA0123456789abcdef0123456789abcdef';

    @TestSetup
    static void setup() {
        insert new Optima_Phone_Setting__c(SetupOwnerId = UserInfo.getOrganizationId(), Twilio_Account_Sid__c = 'AC123');
    }

    @IsTest
    static void acceptsOnlyTwilioCallIds() {
        Assert.areEqual(CALL_SID, OptimaPhoneApplicationText.cleanCallSid('  ' + CALL_SID + ' '));
        Assert.isNull(OptimaPhoneApplicationText.cleanCallSid(null));
        Assert.isNull(OptimaPhoneApplicationText.cleanCallSid('CA123'));
        Assert.isNull(OptimaPhoneApplicationText.cleanCallSid('+50370123456'));
    }

    @IsTest
    static void textsTheCallerFromTheOptimaNumber() {
        OptimaTwilioMock mock = new OptimaTwilioMock();
        mock.callStatus = 'in-progress';
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        OptimaPhoneApplicationText.enqueue(CALL_SID, 'APP-0042', 'https://example.com/app?token=abc', 'en');
        Test.stopTest();

        HttpRequest sms = mock.sms();
        Assert.isNotNull(sms, 'A text should be sent');
        String body = EncodingUtil.urlDecode(sms.getBody(), 'UTF-8');
        Assert.isTrue(body.contains('To=+50370123456'), body);
        Assert.isTrue(body.contains('From=+15005550006'), body);
        Assert.isTrue(body.contains('APP-0042') && body.contains('https://example.com/app?token=abc'), body);
    }

    @IsTest
    static void textsTheCalledNumberOnAnOutboundCall() {
        OptimaTwilioMock mock = new OptimaTwilioMock();
        mock.callDirection = 'outbound-api';
        mock.callFrom = '+15005550006';
        mock.callTo = '+50377776666';
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        OptimaPhoneApplicationText.enqueue(CALL_SID, 'APP-0042', 'https://example.com', 'es');
        Test.stopTest();

        String body = EncodingUtil.urlDecode(mock.sms().getBody(), 'UTF-8');
        Assert.isTrue(body.contains('To=+50377776666'), body);
        Assert.isTrue(body.contains('From=+15005550006'), body);
        Assert.isTrue(body.contains('Complétala aquí'), body);
    }

    @IsTest
    static void ignoresRequestsThatAreNotFromACall() {
        OptimaTwilioMock mock = new OptimaTwilioMock();
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        OptimaPhoneApplicationText.enqueue('not-a-call', 'APP-0042', 'https://example.com', 'en');
        Test.stopTest();
        Assert.areEqual(0, mock.requests.size());
    }

    @IsTest
    static void aFailedTextDoesNotThrow() {
        OptimaTwilioMock mock = new OptimaTwilioMock();
        mock.smsStatusCode = 400;
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        OptimaPhoneApplicationText.enqueue(CALL_SID, 'APP-0042', 'https://example.com', 'en');
        Test.stopTest();
        Assert.isNotNull(mock.sms(), 'The text was attempted');
    }
}
