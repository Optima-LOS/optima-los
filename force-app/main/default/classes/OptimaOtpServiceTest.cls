/**
 * Email OTP flows through OptimaPortalController: registration and resume challenges, wrong-code
 * locking, expiry, resend limits, no-enumeration on resume, and the OTP-disabled fallbacks.
 * OTP settings are pinned per test; emails are stubbed through OptimaEmailService.sendResultOverride.
 */
@IsTest
private class OptimaOtpServiceTest {

    @TestSetup
    static void createCatalog() {
        OptimaTestDataFactory.createCatalog();
    }
    private static final String EMAIL = 'otp.user@example.com';
    private static final String OTP_SETTINGS =
        '{"OTP_Enabled__c": true, "OTP_Length__c": 6, "OTP_Validity_Minutes__c": 10, "OTP_Max_Attempts__c": 3, ' +
        '"OTP_Max_Resends__c": 2, "OTP_Resend_Cooldown_Seconds__c": 0}';

    // ------------------------------------------------------------------ helpers

    private static void useSettings(String settingsJson) {
        OptimaPortalService.settingsCache = (Optima_Portal_Setting__mdt) JSON.deserialize(
            settingsJson,
            Optima_Portal_Setting__mdt.class
        );
        OptimaEmailService.sendResultOverride = true;
    }

    private static String payload(String email) {
        return JSON.serialize(
            new Map<String, Object>{
                'productCode' => 'Savings_Electronic',
                'firstName' => 'Ana',
                'lastName' => 'Perez',
                'email' => email,
                'mobilePhone' => '7012-3456',
                'dui' => '01234567-8',
                'dateOfBirth' => '1990-05-15',
                'privacyConsent' => true,
                'language' => 'en',
                'initialDeposit' => 50
            }
        );
    }

    private static Optima_Email_Verification__c verificationFor(String verificationKey) {
        String keyHash = OptimaTokenService.hashToken(verificationKey);
        return [
            SELECT
                Id,
                Status__c,
                Context__c,
                Email__c,
                Language__c,
                Attempts__c,
                Resend_Count__c,
                Code_Hash__c,
                Payload_JSON__c,
                Application__c,
                Verified_At__c,
                Expires_At__c
            FROM Optima_Email_Verification__c
            WHERE Verification_Key_Hash__c = :keyHash
        ];
    }

    private static String wrongCode(String code) {
        Integer lastDigit = Integer.valueOf(code.right(1));
        return code.left(code.length() - 1) + String.valueOf(Math.mod(lastDigit + 1, 10));
    }

    private static OptimaPortalModels.OtpVerifyResult registerVerified(String email) {
        OptimaPortalModels.OtpChallenge challenge = OptimaPortalController.startRegistration(payload(email));
        return OptimaPortalController.verifyRegistration(challenge.verificationKey, OptimaOtpService.lastIssuedCode);
    }

    private static void assertCode(String expectedCode, Exception e) {
        Assert.isInstanceOfType(e, AuraHandledException.class);
        Assert.areEqual(expectedCode, e.getMessage());
    }

    // ------------------------------------------------------------------ registration

    @IsTest
    static void startRegistrationOnlyCreatesTheChallenge() {
        useSettings(OTP_SETTINGS);

        Test.startTest();
        OptimaPortalModels.OtpChallenge challenge = OptimaPortalController.startRegistration(payload(EMAIL));
        Test.stopTest();

        Assert.isTrue(challenge.otpRequired);
        Assert.isTrue(Pattern.matches('[0-9a-f]{64}', challenge.verificationKey));
        Assert.areEqual('ot***@example.com', challenge.maskedEmail);
        Assert.areEqual(6, challenge.codeLength);
        Assert.areEqual(600, challenge.expiresInSeconds);
        Assert.areEqual(0, challenge.resendCooldownSeconds);
        Assert.areEqual(2, challenge.resendsRemaining);
        Assert.isFalse(challenge.linkEmailed);
        Assert.isNull(challenge.registration);
        Assert.areEqual(1, OptimaEmailService.sendAttempts, 'The code is emailed');

        String code = OptimaOtpService.lastIssuedCode;
        Assert.isTrue(Pattern.matches('\\d{6}', code), code);
        Optima_Email_Verification__c verification = verificationFor(challenge.verificationKey);
        Assert.areEqual('Pending', verification.Status__c);
        Assert.areEqual('Registration', verification.Context__c);
        Assert.areEqual(EMAIL, verification.Email__c);
        Assert.areEqual('en', verification.Language__c);
        Assert.areEqual(0, verification.Attempts__c.intValue());
        Assert.areEqual(0, verification.Resend_Count__c.intValue());
        Assert.areEqual(64, verification.Code_Hash__c.length(), 'Only a hash of the code is stored');
        Assert.isFalse(verification.Code_Hash__c.contains(code));
        Assert.isTrue(verification.Payload_JSON__c.contains('Savings_Electronic'));
        Assert.isNull(verification.Application__c);
        Assert.areEqual(0, [SELECT COUNT() FROM ApplicationForm], 'Nothing is registered before verification');
        Assert.areEqual(0, [SELECT COUNT() FROM Lead WHERE Email = :EMAIL]);
    }

    @IsTest
    static void verifyRegistrationCreatesTheApplication() {
        useSettings(OTP_SETTINGS);
        OptimaPortalModels.OtpChallenge challenge = OptimaPortalController.startRegistration(payload(EMAIL));
        String code = OptimaOtpService.lastIssuedCode;

        Test.startTest();
        OptimaPortalModels.OtpVerifyResult wrong = OptimaPortalController.verifyRegistration(
            challenge.verificationKey,
            wrongCode(code)
        );
        OptimaPortalModels.OtpVerifyResult verified = OptimaPortalController.verifyRegistration(
            challenge.verificationKey,
            code
        );
        Test.stopTest();

        Assert.isFalse(wrong.success);
        Assert.areEqual('INVALID_CODE', wrong.errorCode);
        Assert.areEqual(2, wrong.attemptsRemaining);

        Assert.isTrue(verified.success);
        Assert.isNull(verified.errorCode);
        Assert.areEqual(OptimaTokenService.lastIssuedToken, verified.accessToken);
        Assert.areEqual(verified.accessToken, verified.registration.accessToken);
        Assert.isTrue(verified.applicationNumber.startsWith('AF-'));
        Assert.areEqual('en', verified.language);
        Assert.areEqual('en', verified.registration.language);

        ApplicationForm form = [SELECT Id FROM ApplicationForm WHERE Name = :verified.applicationNumber];
        Optima_Email_Verification__c verification = verificationFor(challenge.verificationKey);
        Assert.areEqual('Verified', verification.Status__c);
        Assert.isNotNull(verification.Verified_At__c);
        Assert.areEqual(form.Id, verification.Application__c);
        Assert.isNull(verification.Payload_JSON__c, 'Payload is cleared once used');
        Assert.areEqual(
            verified.applicationNumber,
            OptimaPortalController.getApplication(verified.accessToken).applicationNumber,
            'The returned token opens the application'
        );

        OptimaPortalModels.OtpVerifyResult replay = OptimaPortalController.verifyRegistration(
            challenge.verificationKey,
            code
        );
        Assert.isFalse(replay.success);
        Assert.areEqual('CODE_EXPIRED', replay.errorCode, 'A used challenge cannot be replayed');
        Assert.areEqual(1, [SELECT COUNT() FROM ApplicationForm]);
        try {
            OptimaPortalController.resendOtp(challenge.verificationKey);
            Assert.fail('Expected CODE_EXPIRED');
        } catch (Exception e) {
            assertCode('CODE_EXPIRED', e);
        }
    }

    @IsTest
    static void wrongCodesLockTheChallenge() {
        useSettings(OTP_SETTINGS);
        OptimaPortalModels.OtpChallenge challenge = OptimaPortalController.startRegistration(payload(EMAIL));
        String key = challenge.verificationKey;
        String code = OptimaOtpService.lastIssuedCode;

        Test.startTest();
        OptimaPortalModels.OtpVerifyResult first = OptimaPortalController.verifyRegistration(key, wrongCode(code));
        OptimaPortalModels.OtpVerifyResult second = OptimaPortalController.verifyRegistration(key, 'abc');
        OptimaPortalModels.OtpVerifyResult third = OptimaPortalController.verifyRegistration(key, wrongCode(code));
        OptimaPortalModels.OtpVerifyResult afterLock = OptimaPortalController.verifyRegistration(key, code);
        Test.stopTest();

        Assert.areEqual('INVALID_CODE', first.errorCode);
        Assert.areEqual(2, first.attemptsRemaining);
        Assert.areEqual('INVALID_CODE', second.errorCode);
        Assert.areEqual(1, second.attemptsRemaining);
        Assert.areEqual('TOO_MANY_ATTEMPTS', third.errorCode);
        Assert.areEqual(0, third.attemptsRemaining);
        Assert.isFalse(afterLock.success);
        Assert.areEqual('TOO_MANY_ATTEMPTS', afterLock.errorCode, 'The right code is refused once locked');

        Optima_Email_Verification__c verification = verificationFor(key);
        Assert.areEqual('Locked', verification.Status__c);
        Assert.areEqual(3, verification.Attempts__c.intValue());
        Assert.areEqual(0, [SELECT COUNT() FROM ApplicationForm]);
    }

    @IsTest
    static void expiredCodesCanBeReplacedByResend() {
        useSettings(OTP_SETTINGS);
        OptimaPortalModels.OtpChallenge challenge = OptimaPortalController.startRegistration(payload(EMAIL));
        String key = challenge.verificationKey;
        String oldCode = OptimaOtpService.lastIssuedCode;
        Optima_Email_Verification__c verification = verificationFor(key);
        update new Optima_Email_Verification__c(Id = verification.Id, Expires_At__c = Datetime.now().addMinutes(-1));

        Test.startTest();
        OptimaPortalModels.OtpVerifyResult expired = OptimaPortalController.verifyRegistration(key, oldCode);
        Assert.areEqual('CODE_EXPIRED', expired.errorCode);
        Assert.areEqual('Expired', verificationFor(key).Status__c);

        OptimaPortalModels.OtpChallenge resent = OptimaPortalController.resendOtp(key);
        String newCode = OptimaOtpService.lastIssuedCode;
        Optima_Email_Verification__c refreshed = verificationFor(key);
        Assert.areEqual('Pending', refreshed.Status__c);
        Assert.areEqual(1, refreshed.Resend_Count__c.intValue());
        Assert.isTrue(refreshed.Expires_At__c > Datetime.now());

        if (newCode != oldCode) {
            Assert.areEqual(
                'INVALID_CODE',
                OptimaPortalController.verifyRegistration(key, oldCode).errorCode,
                'The previous code stops working'
            );
        }
        OptimaPortalModels.OtpVerifyResult verified = OptimaPortalController.verifyRegistration(key, newCode);
        Test.stopTest();

        Assert.isTrue(resent.otpRequired);
        Assert.areEqual(key, resent.verificationKey);
        Assert.areEqual(1, resent.resendsRemaining);
        Assert.isTrue(verified.success);
    }

    @IsTest
    static void resendIsLimitedAndThrottled() {
        useSettings(OTP_SETTINGS);
        OptimaPortalModels.OtpChallenge challenge = OptimaPortalController.startRegistration(payload(EMAIL));

        Test.startTest();
        Assert.areEqual(1, OptimaPortalController.resendOtp(challenge.verificationKey).resendsRemaining);
        Assert.areEqual(0, OptimaPortalController.resendOtp(challenge.verificationKey).resendsRemaining);
        try {
            OptimaPortalController.resendOtp(challenge.verificationKey);
            Assert.fail('Expected RESEND_LIMIT');
        } catch (Exception e) {
            assertCode('RESEND_LIMIT', e);
        }

        for (String badKey : new List<String>{ OptimaTokenService.generateToken(), 'not-a-key', null }) {
            try {
                OptimaPortalController.resendOtp(badKey);
                Assert.fail('Expected CODE_EXPIRED');
            } catch (Exception e) {
                assertCode('CODE_EXPIRED', e);
            }
        }

        useSettings('{"OTP_Enabled__c": true, "OTP_Resend_Cooldown_Seconds__c": 300, "OTP_Max_Resends__c": 3}');
        OptimaPortalModels.OtpChallenge throttled = OptimaPortalController.startRegistration(payload('second@example.com'));
        Assert.areEqual(300, throttled.resendCooldownSeconds);
        try {
            OptimaPortalController.resendOtp(throttled.verificationKey);
            Assert.fail('Expected RESEND_TOO_SOON');
        } catch (Exception e) {
            assertCode('RESEND_TOO_SOON', e);
        }

        useSettings(OTP_SETTINGS);
        OptimaPortalModels.OtpChallenge failing = OptimaPortalController.startRegistration(payload('third@example.com'));
        OptimaEmailService.sendResultOverride = false;
        try {
            OptimaPortalController.resendOtp(failing.verificationKey);
            Assert.fail('Expected OTP_SEND_FAILED');
        } catch (Exception e) {
            assertCode('OTP_SEND_FAILED', e);
        }
        Test.stopTest();

        Assert.areEqual(0, verificationFor(failing.verificationKey).Resend_Count__c.intValue(), 'Failed resend is not counted');
    }

    @IsTest
    static void failedCodeEmailLeavesNothingBehind() {
        useSettings(OTP_SETTINGS);
        OptimaEmailService.sendResultOverride = false;

        Test.startTest();
        try {
            OptimaPortalController.startRegistration(payload(EMAIL));
            Assert.fail('Expected OTP_SEND_FAILED');
        } catch (Exception e) {
            assertCode('OTP_SEND_FAILED', e);
        }
        try {
            OptimaPortalController.startRegistration(payload('not-an-email'));
            Assert.fail('Expected INVALID_EMAIL');
        } catch (Exception e) {
            assertCode('INVALID_EMAIL', e);
        }
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Optima_Email_Verification__c]);
    }

    @IsTest
    static void registerApplicantRequiresOtpWhenEnabled() {
        useSettings(OTP_SETTINGS);
        Test.startTest();
        try {
            OptimaPortalController.registerApplicant(payload(EMAIL));
            Assert.fail('Expected OTP_REQUIRED');
        } catch (Exception e) {
            assertCode('OTP_REQUIRED', e);
        }
        Test.stopTest();
        Assert.areEqual(0, [SELECT COUNT() FROM ApplicationForm]);
    }

    @IsTest
    static void invalidStoredPayloadSurfacesAsError() {
        useSettings(OTP_SETTINGS);
        OptimaPortalModels.OtpChallenge challenge = OptimaPortalController.startRegistration(payload(EMAIL));
        Optima_Email_Verification__c verification = verificationFor(challenge.verificationKey);
        verification.Payload_JSON__c = verification.Payload_JSON__c.replace('Savings_Electronic', 'Retired_Product');
        update verification;

        Test.startTest();
        try {
            OptimaPortalController.verifyRegistration(challenge.verificationKey, OptimaOtpService.lastIssuedCode);
            Assert.fail('Expected INVALID_PRODUCT');
        } catch (Exception e) {
            assertCode('INVALID_PRODUCT', e);
        }
        Test.stopTest();
    }

    @IsTest
    static void unknownKeysAreReportedAsExpired() {
        useSettings(OTP_SETTINGS);
        Test.startTest();
        OptimaPortalModels.OtpVerifyResult missing = OptimaPortalController.verifyRegistration(null, '123456');
        OptimaPortalModels.OtpVerifyResult unknown = OptimaPortalController.verifyRegistration(
            OptimaTokenService.generateToken(),
            '123456'
        );
        OptimaPortalModels.OtpVerifyResult malformed = OptimaPortalController.verifyResume('xyz', '1');
        Test.stopTest();

        for (OptimaPortalModels.OtpVerifyResult result : new List<OptimaPortalModels.OtpVerifyResult>{ missing, unknown, malformed }) {
            Assert.isFalse(result.success);
            Assert.areEqual('CODE_EXPIRED', result.errorCode);
            Assert.areEqual(0, result.attemptsRemaining);
        }
    }

    // ------------------------------------------------------------------ resume

    @IsTest
    static void resumeWithMatchingApplicationIssuesNewLink() {
        useSettings(OTP_SETTINGS);
        OptimaPortalModels.OtpVerifyResult registration = registerVerified(EMAIL);
        String firstToken = registration.accessToken;
        Integer sentBefore = OptimaEmailService.sendAttempts;

        Test.startTest();
        OptimaPortalModels.OtpChallenge challenge = OptimaPortalController.startResume(
            EMAIL.toUpperCase(),
            registration.applicationNumber,
            'es',
            null,
            null
        );
        String code = OptimaOtpService.lastIssuedCode;
        OptimaPortalModels.OtpVerifyResult registrationKeyOnResume = OptimaPortalController.verifyRegistration(
            challenge.verificationKey,
            code
        );
        OptimaPortalModels.OtpVerifyResult resumed = OptimaPortalController.verifyResume(challenge.verificationKey, code);
        Test.stopTest();

        Assert.isTrue(challenge.otpRequired);
        Assert.areEqual('ot***@example.com', challenge.maskedEmail);
        Assert.areEqual(sentBefore + 1, OptimaEmailService.sendAttempts, 'The code is emailed to the applicant');
        Assert.areEqual('CODE_EXPIRED', registrationKeyOnResume.errorCode, 'Keys are bound to their context');

        Assert.isTrue(resumed.success);
        Assert.areEqual(registration.applicationNumber, resumed.applicationNumber);
        Assert.areEqual('en', resumed.language, 'The form language is returned, not the request language');
        Assert.areEqual(OptimaTokenService.lastIssuedToken, resumed.accessToken);
        Assert.areNotEqual(firstToken, resumed.accessToken);

        Optima_Email_Verification__c verification = verificationFor(challenge.verificationKey);
        Assert.areEqual('Verified', verification.Status__c);
        Assert.areEqual('Resume', verification.Context__c);
        Assert.areEqual('es', verification.Language__c);
        Assert.isNotNull(verification.Application__c);

        try {
            OptimaPortalController.getApplication(firstToken);
            Assert.fail('Expected INVALID_LINK');
        } catch (Exception e) {
            assertCode('INVALID_LINK', e);
        }
        Assert.areEqual(
            registration.applicationNumber,
            OptimaPortalController.getApplication(resumed.accessToken).applicationNumber
        );
    }

    @IsTest
    static void resumeWithoutMatchLooksTheSameButNeverVerifies() {
        useSettings(OTP_SETTINGS);
        Integer sentBefore = OptimaEmailService.sendAttempts;

        Test.startTest();
        OptimaPortalModels.OtpChallenge challenge = OptimaPortalController.startResume(
            'nobody@example.com',
            'APP-000001',
            'es',
            null,
            null
        );
        OptimaPortalModels.OtpVerifyResult attempt = OptimaPortalController.verifyResume(
            challenge.verificationKey,
            OptimaOtpService.lastIssuedCode
        );
        OptimaPortalModels.OtpChallenge resent = OptimaPortalController.resendOtp(challenge.verificationKey);
        Test.stopTest();

        Assert.isTrue(challenge.otpRequired, 'Same shape as a real challenge');
        Assert.isTrue(Pattern.matches('[0-9a-f]{64}', challenge.verificationKey));
        Assert.areEqual('no***@example.com', challenge.maskedEmail);
        Assert.areEqual(6, challenge.codeLength);
        Assert.areEqual(2, challenge.resendsRemaining);
        Assert.areEqual(sentBefore, OptimaEmailService.sendAttempts, 'No email without a match');

        Assert.isFalse(attempt.success);
        Assert.areEqual('INVALID_CODE', attempt.errorCode, 'Treated as a wrong code');
        Assert.areEqual(2, attempt.attemptsRemaining);
        Assert.areEqual(1, resent.resendsRemaining);

        Optima_Email_Verification__c verification = verificationFor(challenge.verificationKey);
        Assert.isNull(verification.Application__c);
        Assert.areEqual('Resume', verification.Context__c);
        Assert.areEqual(0, verification.Attempts__c.intValue(), 'Resend resets attempts');
    }

    @IsTest
    static void startResumeValidatesInput() {
        useSettings(OTP_SETTINGS);
        Test.startTest();
        Map<String, List<String>> cases = new Map<String, List<String>>{
            'REQUIRED_FIELDS' => new List<String>{ '', 'APP-001001' },
            'INVALID_EMAIL' => new List<String>{ 'bad-email', 'APP-001001' }
        };
        for (String expected : cases.keySet()) {
            try {
                OptimaPortalController.startResume(cases.get(expected)[0], cases.get(expected)[1], 'es', null, null);
                Assert.fail('Expected ' + expected);
            } catch (Exception e) {
                assertCode(expected, e);
            }
        }
        try {
            OptimaPortalController.startResume(EMAIL, ' ', 'es', null, null);
            Assert.fail('Expected REQUIRED_FIELDS');
        } catch (Exception e) {
            assertCode('REQUIRED_FIELDS', e);
        }
        Test.stopTest();
        Assert.areEqual(0, [SELECT COUNT() FROM Optima_Email_Verification__c]);
    }

    // ------------------------------------------------------------------ OTP disabled

    @IsTest
    static void otpDisabledFallsBackToDirectFlows() {
        useSettings('{"OTP_Enabled__c": false}');

        Test.startTest();
        OptimaPortalModels.OtpChallenge challenge = OptimaPortalController.startRegistration(payload(EMAIL));
        String registrationToken = OptimaTokenService.lastIssuedToken;
        OptimaPortalModels.RegistrationResult direct = OptimaPortalController.registerApplicant(
            payload('direct@example.com')
        );
        String tokenBeforeResume = OptimaTokenService.lastIssuedToken;
        OptimaPortalModels.OtpChallenge resume = OptimaPortalController.startResume(
            EMAIL,
            challenge.registration.applicationNumber,
            'en',
            'https://optima.my.site.com/portal',
            '/application'
        );
        Test.stopTest();

        Assert.isFalse(challenge.otpRequired);
        Assert.isNotNull(challenge.registration);
        Assert.areEqual(registrationToken, challenge.registration.accessToken);
        Assert.isTrue(challenge.linkEmailed);
        Assert.areEqual('ot***@example.com', challenge.maskedEmail);

        Assert.isTrue(direct.success);
        Assert.isNotNull(direct.accessToken);

        Assert.isFalse(resume.otpRequired);
        Assert.isTrue(resume.linkEmailed);
        Assert.areNotEqual(tokenBeforeResume, OptimaTokenService.lastIssuedToken, 'A new link was issued');
        ApplicationForm resumedForm = [
            SELECT Link_Sent_Count__c
            FROM ApplicationForm
            WHERE Name = :challenge.registration.applicationNumber
        ];
        Assert.areEqual(2, resumedForm.Link_Sent_Count__c.intValue());
        Assert.areEqual(0, [SELECT COUNT() FROM Optima_Email_Verification__c]);
        Assert.areEqual(2, [SELECT COUNT() FROM ApplicationForm]);
    }

    // ------------------------------------------------------------------ settings, codes and email

    @IsTest
    static void settingsFallBackToDefaults() {
        useSettings('{"OTP_Enabled__c": true}');
        Assert.isTrue(OptimaOtpService.isEnabled(), 'Enabled when checked; other settings fall back to defaults');
        Assert.areEqual(6, OptimaOtpService.codeLength());
        Assert.areEqual(10, OptimaOtpService.validityMinutes());
        Assert.areEqual(5, OptimaOtpService.maxAttempts());
        Assert.areEqual(3, OptimaOtpService.maxResends());
        Assert.areEqual(30, OptimaOtpService.cooldownSeconds());

        useSettings('{"OTP_Length__c": 8, "OTP_Max_Resends__c": 0, "OTP_Resend_Cooldown_Seconds__c": 0}');
        Assert.areEqual(8, OptimaOtpService.codeLength());
        Assert.areEqual(0, OptimaOtpService.maxResends());
        Assert.areEqual(0, OptimaOtpService.cooldownSeconds());

        useSettings('{"OTP_Length__c": 2, "OTP_Validity_Minutes__c": 0}');
        Assert.areEqual(6, OptimaOtpService.codeLength(), 'Too-short codes fall back to 6 digits');
        Assert.areEqual(10, OptimaOtpService.validityMinutes());

        String code = OptimaOtpService.generateCode(8);
        Assert.isTrue(Pattern.matches('\\d{8}', code), code);
    }

    @IsTest
    static void otpEmailIsBrandedAndBilingual() {
        String spanish = OptimaEmailService.buildOtpHtml('Ana', '123456', 10, true, OptimaOtpService.CONTEXT_REGISTRATION);
        Assert.isTrue(spanish.contains('123456'));
        Assert.isTrue(spanish.contains('letter-spacing:10px'));
        Assert.isTrue(spanish.contains('#0A0045'));
        Assert.isTrue(spanish.contains(OptimaEmailService.otpExpiry(10, true).escapeHtml4()));
        Assert.isTrue(spanish.contains('Si no solicitaste este c'));
        Assert.isTrue(OptimaEmailService.otpExpiry(10, true).contains('10 minutos'));

        String english = OptimaEmailService.buildOtpHtml(null, '654321', 1, false, OptimaOtpService.CONTEXT_RESUME);
        Assert.isTrue(english.contains('654321'));
        Assert.isTrue(english.contains('Use this code to resume'));
        Assert.isTrue(english.contains('Hello,'));
        Assert.isTrue(english.contains('request this code, you can ignore this email.'));
        Assert.isTrue(OptimaEmailService.otpExpiry(1, false).contains('1 minute.'));

        Test.startTest();
        Boolean sent = OptimaEmailService.sendOtpCode('ana@example.com', 'Ana', '123456', 10, 'en', 'Registration');
        Test.stopTest();
        Assert.isNotNull(sent, 'Real send path returns a Boolean');
    }
}