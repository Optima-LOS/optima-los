@IsTest
private class OptimaRegisterApplicantActionTest {

    private static final String OTP_SETTINGS =
        '{"OTP_Enabled__c": true, "OTP_Length__c": 6, "OTP_Validity_Minutes__c": 10, "OTP_Max_Attempts__c": 3, ' +
        '"OTP_Max_Resends__c": 2, "OTP_Resend_Cooldown_Seconds__c": 0}';

    private static void useSettings(String settingsJson) {
        OptimaPortalService.settingsCache = (Optima_Portal_Setting__mdt) JSON.deserialize(settingsJson, Optima_Portal_Setting__mdt.class);
        OptimaEmailService.sendResultOverride = true;
    }

    private static OptimaRegisterApplicantAction.Request request(String productName, Boolean consent, String email, String lang) {
        OptimaRegisterApplicantAction.Request r = new OptimaRegisterApplicantAction.Request();
        r.productName = productName;
        r.firstName = 'Ana';
        r.lastName = 'Perez';
        r.email = email;
        r.mobilePhone = '+503 7012 3456';
        r.privacyConsent = consent;
        r.language = lang;
        return r;
    }

    private static OptimaVerifyRegistrationAction.Response verify(String key, String code, Boolean resend) {
        OptimaVerifyRegistrationAction.Request v = new OptimaVerifyRegistrationAction.Request();
        v.verificationKey = key;
        v.code = code;
        v.resend = resend;
        v.language = 'en';
        return OptimaVerifyRegistrationAction.run(new List<OptimaVerifyRegistrationAction.Request>{ v })[0];
    }

    @TestSetup
    static void setup() {
        List<Optima_Product__mdt> products = [SELECT DeveloperName FROM Optima_Product__mdt WHERE Active__c = TRUE LIMIT 1];
        Database.insert(new Product2(Name = 'Test Product', ProductCode = products[0].DeveloperName, Family = 'Optima',
            IsActive = true, Display_on_Portal__c = true, Portal_Product_Type__c = 'Savings', Portal_Category__c = 'Personal'),
            AccessLevel.SYSTEM_MODE);
    }

    @IsTest
    static void sendsCodeThenCreatesApplicationOnlyAfterVerification() {
        useSettings(OTP_SETTINGS);
        Test.startTest();
        OptimaRegisterApplicantAction.Response sent = OptimaRegisterApplicantAction.run(
            new List<OptimaRegisterApplicantAction.Request>{ request('Test Product', true, 'ana.perez@example.com', 'en') })[0];
        Assert.isTrue(sent.codeSent, sent.message);
        Assert.isNotNull(sent.verificationKey);
        Assert.areEqual(0, [SELECT COUNT() FROM Application_Form__c], 'Nothing is created before the code is verified');

        OptimaVerifyRegistrationAction.Response wrong = verify(sent.verificationKey, '000000' == OptimaOtpService.lastIssuedCode ? '111111' : '000000', false);
        Assert.isFalse(wrong.success);
        Assert.isTrue(wrong.message.contains('not correct'), wrong.message);

        OptimaVerifyRegistrationAction.Response resent = verify(sent.verificationKey, null, true);
        Assert.isTrue(resent.message.startsWith('We sent a new code'), resent.message);

        OptimaVerifyRegistrationAction.Response ok = verify(sent.verificationKey, OptimaOtpService.lastIssuedCode, false);
        Test.stopTest();
        Assert.isTrue(ok.success, ok.message);
        Assert.isTrue(ok.message.contains('/applicationform?token='), ok.message);
        Assert.areEqual(1, [SELECT COUNT() FROM Application_Form__c]);
    }

    @IsTest
    static void registersDirectlyWhenVerificationIsOff() {
        useSettings('{"OTP_Enabled__c": false}');
        OptimaRegisterApplicantAction.Response res = OptimaRegisterApplicantAction.run(
            new List<OptimaRegisterApplicantAction.Request>{ request('Test Product', true, 'ana.perez@example.com', 'es') })[0];
        Assert.isFalse(res.codeSent);
        Assert.isTrue(res.message.startsWith('Solicitud creada'), res.message);
    }

    @IsTest
    static void explainsProblems() {
        useSettings(OTP_SETTINGS);
        OptimaRegisterApplicantAction.Response noConsent = OptimaRegisterApplicantAction.run(
            new List<OptimaRegisterApplicantAction.Request>{ request('Test Product', false, 'ana@example.com', 'es') })[0];
        Assert.isFalse(noConsent.codeSent);
        Assert.isTrue(noConsent.message.contains('consentimiento'), noConsent.message);

        OptimaRegisterApplicantAction.Response badEmail = OptimaRegisterApplicantAction.run(
            new List<OptimaRegisterApplicantAction.Request>{ request('Test Product', true, 'not-an-email', 'en') })[0];
        Assert.isTrue(badEmail.message.contains('email address is not valid'), badEmail.message);

        OptimaRegisterApplicantAction.Response noProduct = OptimaRegisterApplicantAction.run(
            new List<OptimaRegisterApplicantAction.Request>{ request('Spaceship Loan', true, 'ana@example.com', 'en') })[0];
        Assert.isTrue(noProduct.message.startsWith('I could not find'), noProduct.message);

        Assert.isFalse(verify('not-a-real-key', '123456', false).success);
        Assert.isTrue(OptimaRegisterApplicantAction.errorText('SOMETHING_ELSE', 'en').contains('/registration'));
        Assert.isTrue(OptimaRegisterApplicantAction.errorText('OTP_SEND_FAILED', 'en').contains('You can also register here: https://'));
        Assert.isTrue(OptimaRegisterApplicantAction.errorText('OTP_SEND_FAILED', 'es').contains('/registration'));
        Assert.areEqual(0, [SELECT COUNT() FROM Application_Form__c], 'Nothing is saved on failure');
    }
}
