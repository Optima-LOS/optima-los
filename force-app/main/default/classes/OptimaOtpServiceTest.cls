/**
 * Email OTP flows through OptimaPortalController: registration, resume and existing-customer challenges,
 * wrong-code locking, expiry, resend limits, no-enumeration on resume and existing customers, and the
 * OTP-disabled fallbacks.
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

    // ------------------------------------------------------------------ existing customers

    private static Account customer(String email, String dui) {
        Account c = new Account(
            RecordTypeId = [SELECT Id FROM RecordType WHERE SobjectType = 'Account' AND IsPersonType = TRUE AND IsActive = TRUE LIMIT 1].Id,
            FirstName = 'Rosa',
            LastName = 'Lopez',
            PersonEmail = email,
            PersonMobilePhone = '+503 7012-3456',
            DUI_Number__c = dui
        );
        insert c;
        return c;
    }

    /**
     * An earlier application of the customer, with the details a new application is prefilled from
     * (left Registered so that no customer or opportunity processing starts).
     */
    private static void previousApplication(Id accountId, String dui) {
        ApplicationForm form = new ApplicationForm(Status__c = 'Registered', Product_Name__c = 'Earlier loan', AccountId = accountId);
        insert form;
        OptimaTestDataFactory.addPrimaryApplicants(new List<ApplicationForm>{ form }, new Applicant(
            AccountId = accountId, FirstName = 'Rosa', LastName = 'Lopez', Email = EMAIL, Phone = '+503 7012-3456',
            DUI_Number__c = dui, NIT_Number__c = '0614-150590-101-1', BirthDate = Date.newInstance(1990, 5, 15),
            Address_Line__c = 'Calle 1', Municipality__c = 'Santa Tecla', Occupation__c = 'Cook',
            // A personal customer type: it fits the personal savings product, so the business details carry over.
            Employment_Type__c = 'Individual',
            Employer_Business_Name__c = 'Pupuseria Rosa', Monthly_Income__c = 900, Years_In_Business__c = 4,
            Personal_Info_Completed__c = true));
    }

    @IsTest
    static void registrationWithACustomersEmailIsRedirected() {
        customer(EMAIL, '01234567-8');
        useSettings(OTP_SETTINGS);

        Test.startTest();
        Exception withOtp;
        try {
            OptimaPortalController.startRegistration(payload(EMAIL.toUpperCase()));
        } catch (Exception e) {
            withOtp = e;
        }
        useSettings('{"OTP_Enabled__c": false}');
        Exception withoutOtp;
        try {
            OptimaPortalController.registerApplicant(payload(EMAIL));
        } catch (Exception e) {
            withoutOtp = e;
        }
        Test.stopTest();

        assertCode('EXISTING_CUSTOMER', withOtp);
        assertCode('EXISTING_CUSTOMER', withoutOtp);
        Assert.areEqual(0, OptimaEmailService.sendAttempts, 'No code is sent to an existing customer');
        Assert.areEqual(0, [SELECT COUNT() FROM Optima_Email_Verification__c]);
        Assert.areEqual(0, [SELECT COUNT() FROM ApplicationForm]);
    }

    @IsTest
    static void existingCustomerGetsANewPrefilledApplication() {
        // No ID number on the customer yet: it is matched against their earlier application.
        Account c = customer(EMAIL, null);
        previousApplication(c.Id, '01234567-8');
        useSettings(OTP_SETTINGS);

        Test.startTest();
        OptimaPortalModels.OtpChallenge challenge = OptimaPortalController.startExistingCustomer(
            EMAIL, '012345678', 'Savings_Electronic', 'es', 'https://optima.my.site.com/portal', '/applicationform'
        );
        Integer sentAfterStart = OptimaEmailService.sendAttempts;
        Optima_Email_Verification__c pending = verificationFor(challenge.verificationKey);
        OptimaPortalModels.OtpVerifyResult result = OptimaPortalController.verifyExistingCustomer(
            challenge.verificationKey,
            OptimaOtpService.lastIssuedCode
        );
        Test.stopTest();

        Assert.isTrue(challenge.otpRequired);
        Assert.areEqual('ot***@example.com', challenge.maskedEmail);
        Assert.areEqual(1, sentAfterStart, 'The code is emailed on a match');
        Assert.areEqual('Existing Customer', pending.Context__c);
        Assert.isTrue(pending.Payload_JSON__c.contains(c.Id));

        Assert.isTrue(result.success, String.valueOf(result));
        Assert.isNotNull(result.accessToken);
        Assert.areEqual('es', result.language);

        ApplicationForm form = [
            SELECT AccountId, Lead__c, Status__c, Product_Code__c, Current_Step__c, Primary_Applicant__c
            FROM ApplicationForm
            WHERE Name = :result.applicationNumber
        ];
        Assert.areEqual(c.Id, form.AccountId, 'Linked to the customer');
        Assert.isNull(form.Lead__c, 'No new Lead for an existing customer');
        Assert.areEqual('Registered', form.Status__c);
        Assert.areEqual('Savings_Electronic', form.Product_Code__c);
        Assert.areEqual('personal', form.Current_Step__c);
        Assert.areEqual(0, [SELECT COUNT() FROM Lead]);

        Applicant applicant = [
            SELECT AccountId, FirstName, LastName, Email, Phone, DUI_Number__c, NIT_Number__c, BirthDate, Address_Line__c,
                Municipality__c, Occupation__c, Employment_Type__c, Employer_Business_Name__c, Monthly_Income__c,
                Years_In_Business__c, Personal_Info_Completed__c
            FROM Applicant
            WHERE Id = :form.Primary_Applicant__c
        ];
        Assert.areEqual(c.Id, applicant.AccountId);
        Assert.areEqual('Rosa', applicant.FirstName);
        Assert.areEqual('Lopez', applicant.LastName);
        Assert.areEqual(EMAIL, applicant.Email);
        Assert.areEqual('+503 7012-3456', applicant.Phone);
        Assert.areEqual('01234567-8', applicant.DUI_Number__c);
        Assert.areEqual('0614-150590-101-1', applicant.NIT_Number__c);
        Assert.areEqual(Date.newInstance(1990, 5, 15), applicant.BirthDate);
        Assert.areEqual('Calle 1', applicant.Address_Line__c);
        Assert.areEqual('Santa Tecla', applicant.Municipality__c);
        Assert.areEqual('Cook', applicant.Occupation__c);
        Assert.areEqual('Individual', applicant.Employment_Type__c);
        Assert.areEqual('Pupuseria Rosa', applicant.Employer_Business_Name__c);
        Assert.areEqual(900, applicant.Monthly_Income__c);
        Assert.areEqual(4, applicant.Years_In_Business__c);
        Assert.isFalse(applicant.Personal_Info_Completed__c, 'The customer reviews the prefilled details');
        Assert.isTrue(
            [SELECT COUNT() FROM DocumentChecklistItem WHERE ParentRecordId = :form.Id AND Status = 'New'] > 0,
            'Documents are uploaded again'
        );

        Optima_Email_Verification__c verified = verificationFor(challenge.verificationKey);
        Assert.areEqual('Verified', verified.Status__c);
        Assert.areEqual(form.Id, verified.Application__c);
        Assert.isNull(verified.Payload_JSON__c);
    }

    @IsTest
    static void existingCustomerWithoutMatchLooksTheSameButNeverVerifies() {
        customer(EMAIL, '01234567-8');
        useSettings(OTP_SETTINGS);

        Test.startTest();
        OptimaPortalModels.OtpChallenge wrongId = OptimaPortalController.startExistingCustomer(
            EMAIL, '98765432-1', 'Savings_Electronic', 'en', null, null
        );
        OptimaPortalModels.OtpVerifyResult attempt = OptimaPortalController.verifyExistingCustomer(
            wrongId.verificationKey,
            OptimaOtpService.lastIssuedCode
        );
        OptimaPortalModels.OtpChallenge resent = OptimaPortalController.resendOtp(wrongId.verificationKey);
        OptimaPortalModels.OtpChallenge unknownEmail = OptimaPortalController.startExistingCustomer(
            'nobody@example.com', '01234567-8', 'Savings_Electronic', 'en', null, null
        );
        Test.stopTest();

        Assert.isTrue(wrongId.otpRequired, 'Same shape as a real challenge');
        Assert.isTrue(Pattern.matches('[0-9a-f]{64}', wrongId.verificationKey));
        Assert.areEqual(6, wrongId.codeLength);
        Assert.isTrue(unknownEmail.otpRequired);
        Assert.areEqual(0, OptimaEmailService.sendAttempts, 'No email without a match, not even on resend');

        Assert.isFalse(attempt.success);
        Assert.areEqual('INVALID_CODE', attempt.errorCode, 'Treated as a wrong code');
        Assert.areEqual(1, resent.resendsRemaining);

        Optima_Email_Verification__c verification = verificationFor(wrongId.verificationKey);
        Assert.areEqual('Existing Customer', verification.Context__c);
        Assert.isNull(verification.Payload_JSON__c);
        Assert.areEqual(0, [SELECT COUNT() FROM ApplicationForm]);
    }

    @IsTest
    static void existingCustomerWithoutOtpOpensTheApplicationDirectly() {
        Account c = customer(EMAIL, '01234567-8');
        useSettings('{"OTP_Enabled__c": false}');

        Test.startTest();
        OptimaPortalModels.OtpChallenge direct = OptimaPortalController.startExistingCustomer(
            EMAIL, '01234567-8', 'Savings_Electronic', 'en', null, null
        );
        Exception notFound;
        try {
            OptimaPortalController.startExistingCustomer(EMAIL, '98765432-1', 'Savings_Electronic', 'en', null, null);
        } catch (Exception e) {
            notFound = e;
        }
        Test.stopTest();

        Assert.isFalse(direct.otpRequired);
        Assert.isNotNull(direct.registration.accessToken);
        Assert.areEqual(c.Id, [SELECT AccountId FROM ApplicationForm WHERE Name = :direct.registration.applicationNumber].AccountId);
        assertCode('CUSTOMER_NOT_FOUND', notFound);
        Assert.areEqual(0, [SELECT COUNT() FROM Optima_Email_Verification__c]);
    }

    @IsTest
    static void startExistingCustomerValidatesInput() {
        useSettings(OTP_SETTINGS);
        Map<String, List<String>> inputs = new Map<String, List<String>>{
            'REQUIRED_FIELDS' => new List<String>{ EMAIL, ' ', 'Savings_Electronic' },
            'INVALID_EMAIL' => new List<String>{ 'not-an-email', '01234567-8', 'Savings_Electronic' },
            'INVALID_DUI' => new List<String>{ EMAIL, '<1>', 'Savings_Electronic' },
            'INVALID_PRODUCT' => new List<String>{ EMAIL, '01234567-8', 'No_Such_Product' }
        };

        Test.startTest();
        for (String expected : inputs.keySet()) {
            List<String> input = inputs.get(expected);
            Exception error;
            try {
                OptimaPortalController.startExistingCustomer(input[0], input[1], input[2], 'en', null, null);
            } catch (Exception e) {
                error = e;
            }
            assertCode(expected, error);
        }
        Test.stopTest();
        Assert.areEqual(0, [SELECT COUNT() FROM Optima_Email_Verification__c]);
    }

    @IsTest
    static void existingCustomerCodeEmailWelcomesTheCustomerBack() {
        String english = OptimaEmailService.buildOtpHtml('Rosa', '123456', 10, false, OptimaOtpService.CONTEXT_EXISTING);
        String spanish = OptimaEmailService.buildOtpHtml('Rosa', '123456', 10, true, OptimaOtpService.CONTEXT_EXISTING);
        Assert.isTrue(english.contains('start your new Optima application'));
        Assert.isTrue(spanish.contains('comenzar tu nueva solicitud'));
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