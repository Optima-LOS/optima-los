/**
 * Olivia's mobile check (step-up) and sensitive loan answers: code texted through Twilio (mocked) or emailed in
 * Demo mode, verify, payoff estimate, payment history, arrears and fees.
 */
@IsTest
private class OptimaStepUpTest {

    private static final String EMAIL = 'step.customer@example.com';
    private static final String DUI = '02345678-9';
    private static final String NO_MOBILE_EMAIL = 'nomobile.customer@example.com';
    private static final String NO_MOBILE_DUI = '03456789-0';
    private static String lastBody;

    private class TwilioMock implements HttpCalloutMock {
        private Integer status;
        TwilioMock(Integer status) {
            this.status = status;
        }
        public HttpResponse respond(HttpRequest req) {
            lastBody = req.getBody();
            Assert.isTrue(req.getEndpoint().startsWith('callout:Twilio/2010-04-01/Accounts/ACtest/Messages.json'), req.getEndpoint());
            HttpResponse r = new HttpResponse();
            r.setStatusCode(status);
            r.setBody(status == 201 ? '{"sid":"SM1"}' : '{"message":"rejected"}');
            return r;
        }
    }

    private class VoiceMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            lastBody = req.getBody();
            Assert.isTrue(req.getEndpoint().endsWith('/Accounts/ACtest/Calls.json'), req.getEndpoint());
            HttpResponse r = new HttpResponse();
            r.setStatusCode(201);
            r.setBody('{"sid":"CA1"}');
            return r;
        }
    }

    private class TwoFactorMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            lastBody = req.getEndpoint();
            HttpResponse r = new HttpResponse();
            r.setStatusCode(200);
            r.setBody('{"Status":"Success","Details":"session-1"}');
            return r;
        }
    }

    @TestSetup
    static void setup() {
        Id personType = [SELECT Id FROM RecordType WHERE SobjectType = 'Account' AND IsPersonType = TRUE AND IsActive = TRUE LIMIT 1].Id;
        Account c = new Account(RecordTypeId = personType, FirstName = 'Ana', LastName = 'Step', PersonEmail = EMAIL,
            DUI_Number__c = DUI, PersonMobilePhone = '+91 82472 58477');
        Account noMobile = new Account(RecordTypeId = personType, FirstName = 'Luis', LastName = 'Sin', PersonEmail = NO_MOBILE_EMAIL,
            DUI_Number__c = NO_MOBILE_DUI);
        insert new List<Account>{ c, noMobile };
        FinancialAccount loan = new FinancialAccount(
            Name = 'Working Capital Loan', FinancialAccountNumber = 'OPT-LN-TEST-4321', Type = 'Loan', Status = 'Active',
            PrincipalAmount = 5000, Balance__c = 3650, AmountDue = 250, PaymentDueDate = Date.today().addDays(-4),
            InterestRate = 12, Term = 24, Payments_Made__c = 6, Days_Past_Due__c = 4, OpeningDate = Date.today().addMonths(-7)
        );
        insert loan;
        insert new FinancialAccountParty(FinancialAccountId = loan.Id, AccountId = c.Id, Role = 'Owner');
        OptimaDemoLoanSeeder.seedActivity('OPT-LN-TEST-4321', 3, 250, Date.today().addDays(-34), 15);
    }

    private static void useSettings(String channel) {
        OptimaPortalService.settingsCache = (Optima_Portal_Setting__mdt) JSON.deserialize(
            '{"OTP_Enabled__c": false, "OTP_Length__c": 6, "OTP_Validity_Minutes__c": 10, "OTP_Max_Attempts__c": 3, '
                + '"OTP_Max_Resends__c": 2, "OTP_Resend_Cooldown_Seconds__c": 0}',
            Optima_Portal_Setting__mdt.class
        );
        OptimaSmsService.settingsCache = (Optima_Sms_Setting__mdt) JSON.deserialize(
            '{"Channel__c": "' + channel + '", "From_Number__c": "+15550001111", "Account_Sid__c": "ACtest", "Step_Up_Minutes__c": 10}',
            Optima_Sms_Setting__mdt.class
        );
        OptimaEmailService.sendResultOverride = true;
    }

    /** Email check for a customer; returns the verified email key. */
    private static String emailKey(String email, String dui) {
        OptimaLoanOtpService.Challenge c = OptimaLoanOtpService.start(email, dui, 'en');
        Assert.isTrue(OptimaLoanOtpService.verify(c.verificationKey, OptimaLoanOtpService.lastIssuedCode).success);
        return c.verificationKey;
    }

    private static OptimaSendMobileCodeAction.Response sendMobile(String key, String lang) {
        OptimaSendMobileCodeAction.Request r = new OptimaSendMobileCodeAction.Request();
        r.verificationKey = key;
        r.language = lang;
        return OptimaSendMobileCodeAction.run(new List<OptimaSendMobileCodeAction.Request>{ r })[0];
    }

    private static OptimaVerifyMobileCodeAction.Response verifyMobile(String key, String code, Boolean resend) {
        OptimaVerifyMobileCodeAction.Request r = new OptimaVerifyMobileCodeAction.Request();
        r.mobileVerificationKey = key;
        r.code = code;
        r.resend = resend;
        r.language = 'en';
        return OptimaVerifyMobileCodeAction.run(new List<OptimaVerifyMobileCodeAction.Request>{ r })[0];
    }

    private static List<OptimaSensitiveLoanService.Request> ask(String key, String reference, String lang) {
        OptimaSensitiveLoanService.Request r = new OptimaSensitiveLoanService.Request();
        r.mobileVerificationKey = key;
        r.reference = reference;
        r.language = lang;
        return new List<OptimaSensitiveLoanService.Request>{ r };
    }

    @IsTest
    static void textedCodeUnlocksSensitiveAnswers() {
        useSettings('SMS');
        String key = emailKey(EMAIL, DUI);
        Test.setMock(HttpCalloutMock.class, new TwilioMock(201));
        Test.startTest();
        OptimaSendMobileCodeAction.Response sent = sendMobile(key, 'en');
        Test.stopTest();
        Assert.isNotNull(sent.mobileVerificationKey, sent.message);
        Assert.isTrue(sent.message.contains('ending in 8477'), sent.message);
        Assert.isTrue(lastBody.contains('To=%2B918247258477'), lastBody);
        Assert.isTrue(lastBody.contains(OptimaStepUpService.lastIssuedCode), 'code in the text');

        // Not verified yet: sensitive answers ask for the mobile code.
        Assert.isTrue(OptimaPayoffAction.run(ask(sent.mobileVerificationKey, null, 'en'))[0].needsMobileVerification);

        String wrong = OptimaStepUpService.lastIssuedCode == '000000' ? '111111' : '000000';
        OptimaVerifyMobileCodeAction.Response bad = verifyMobile(sent.mobileVerificationKey, wrong, false);
        Assert.isFalse(bad.success);
        Assert.isTrue(bad.message.contains('Attempts left: 2'), bad.message);

        Assert.isTrue(verifyMobile(sent.mobileVerificationKey, OptimaStepUpService.lastIssuedCode, false).success);
        Id customer = [SELECT Id FROM Account WHERE PersonEmail = :EMAIL].Id;
        Assert.areEqual(customer, OptimaStepUpService.stepUpCustomer(sent.mobileVerificationKey));

        String payoff = OptimaPayoffAction.run(ask(sent.mobileVerificationKey, null, 'en'))[0].message;
        Assert.isTrue(payoff.contains('Payoff amount today'), payoff);
        Assert.isTrue(payoff.contains('Outstanding balance: $3,650.00'), payoff);
        Assert.isTrue(payoff.contains('Unpaid fees: $15.00'), payoff);
        Assert.isTrue(payoff.contains('(34 days at 12%)'), payoff);

        String history = OptimaPaymentHistoryAction.run(ask(sent.mobileVerificationKey, '4321', 'es'))[0].message;
        Assert.isTrue(history.contains('Últimos pagos recibidos'), history);
        Assert.isTrue(history.contains('$250.00'), history);
        Assert.isTrue(history.contains('Cuotas pagadas: 6 de 24'), history);

        String arrears = OptimaArrearsAction.run(ask(sent.mobileVerificationKey, 'Working Capital Loan', 'en'))[0].message;
        Assert.isTrue(arrears.contains('Overdue payment: $250.00 (4 days late)'), arrears);
        Assert.isTrue(arrears.contains('Amount to bring the loan up to date: $265.00'), arrears);

        String unknown = OptimaArrearsAction.run(ask(sent.mobileVerificationKey, '9999', 'en'))[0].message;
        Assert.isTrue(unknown.startsWith('Which loan?'), unknown);
    }

    @IsTest
    static void demoModeEmailsTheCodeAndResends() {
        useSettings('Demo');
        String key = emailKey(EMAIL, DUI);
        Integer before = OptimaEmailService.sendAttempts;
        OptimaSendMobileCodeAction.Response sent = sendMobile(key, 'es');
        Assert.isTrue(sent.message.startsWith('Modo de prueba'), sent.message);
        Assert.areEqual(before + 1, OptimaEmailService.sendAttempts, 'code emailed in demo mode');
        Optima_Email_Verification__c v = [
            SELECT Email_Text_Body__c FROM Optima_Email_Verification__c WHERE Context__c = :OptimaStepUpService.CONTEXT LIMIT 1
        ];
        Assert.isTrue(v.Email_Text_Body__c.contains('DEMO'), v.Email_Text_Body__c);

        OptimaVerifyMobileCodeAction.Response again = verifyMobile(sent.mobileVerificationKey, null, true);
        Assert.isTrue(again.message.contains('8477'), again.message);
        Assert.areEqual(before + 2, OptimaEmailService.sendAttempts);
        Assert.isTrue(verifyMobile(sent.mobileVerificationKey, OptimaStepUpService.lastIssuedCode, false).success);
        // A used code cannot be used again.
        Assert.isFalse(verifyMobile(sent.mobileVerificationKey, OptimaStepUpService.lastIssuedCode, false).success);
    }

    @IsTest
    static void refusalsAndLimits() {
        useSettings('Demo');
        // Without the email check, no code is sent.
        Assert.isNull(sendMobile('not-a-key', 'en').mobileVerificationKey);
        Assert.isTrue(sendMobile(null, 'en').message.contains('email code'));

        // No mobile on file.
        String noMobileKey = emailKey(NO_MOBILE_EMAIL, NO_MOBILE_DUI);
        Assert.isTrue(sendMobile(noMobileKey, 'en').message.contains('no mobile number on file'));

        // At most MAX_PER_HOUR codes an hour.
        String key = emailKey(EMAIL, DUI);
        for (Integer i = 0; i < OptimaStepUpService.MAX_PER_HOUR; i++) {
            Assert.isNotNull(sendMobile(key, 'en').mobileVerificationKey);
        }
        OptimaSendMobileCodeAction.Response blocked = sendMobile(key, 'en');
        Assert.isNull(blocked.mobileVerificationKey);
        Assert.isTrue(blocked.message.contains('Too many mobile codes'), blocked.message);

        // Unknown or expired key.
        Assert.isFalse(verifyMobile('ab', '123456', false).success);
        Assert.isNull(OptimaStepUpService.stepUpCustomer(null));
        for (String code : new List<String>{ OptimaStepUpService.NOT_VERIFIED, OptimaStepUpService.NO_MOBILE,
                OptimaStepUpService.SEND_FAILED, OptimaStepUpService.HOURLY_LIMIT, OptimaPortalException.INVALID_CODE,
                OptimaPortalException.CODE_EXPIRED, OptimaPortalException.TOO_MANY_ATTEMPTS,
                OptimaPortalException.RESEND_LIMIT, OptimaPortalException.RESEND_TOO_SOON, null }) {
            Assert.isTrue(String.isNotBlank(OptimaVerifyMobileCodeAction.errorText(code, 'es')));
        }
    }

    @IsTest
    static void twilioFailureSendsNothing() {
        useSettings('WhatsApp');
        String key = emailKey(EMAIL, DUI);
        Test.setMock(HttpCalloutMock.class, new TwilioMock(400));
        Test.startTest();
        OptimaSendMobileCodeAction.Response sent = sendMobile(key, 'en');
        Test.stopTest();
        Assert.isNull(sent.mobileVerificationKey);
        Assert.isTrue(sent.message.contains('could not be sent'), sent.message);
        Assert.isTrue(lastBody.contains('whatsapp%3A'), lastBody);
        Assert.areEqual(0, [SELECT COUNT() FROM Optima_Email_Verification__c WHERE Context__c = :OptimaStepUpService.CONTEXT]);
    }

    @IsTest
    static void answersWithoutActivity() {
        FinancialAccount loan = [
            SELECT Id, Name, FinancialAccountNumber, Balance__c, TotalOutstandingAmount, AmountDue, PaymentDueDate, InterestRate,
                Term, OpeningDate, Days_Past_Due__c, Payments_Made__c
            FROM FinancialAccount WHERE FinancialAccountNumber = 'OPT-LN-TEST-4321'
        ];
        OptimaDemoLoanSeeder.removeActivity(new List<FinancialAccount>{ loan });
        loan.Days_Past_Due__c = 0;
        Assert.isTrue(OptimaSensitiveLoanService.payments(loan, false).contains('No payments recorded yet'));
        Assert.isTrue(OptimaSensitiveLoanService.arrears(loan, true).contains('al día'));
        Assert.isTrue(OptimaSensitiveLoanService.payoff(loan, false).contains('Outstanding balance: $3,650.00'));
    }

    @IsTest
    static void twoFactorSendsTheCodeToIndianMobiles() {
        useSettings('2Factor');
        String key = emailKey(EMAIL, DUI);
        Test.setMock(HttpCalloutMock.class, new TwoFactorMock());
        Test.startTest();
        OptimaSendMobileCodeAction.Response sent = sendMobile(key, 'en');
        Test.stopTest();
        Assert.isNotNull(sent.mobileVerificationKey, sent.message);
        Assert.areEqual('callout:TwoFactor/SMS/918247258477/' + OptimaStepUpService.lastIssuedCode, lastBody);
        OptimaSmsService.settingsCache = (Optima_Sms_Setting__mdt) JSON.deserialize(
            '{"Channel__c": "2Factor", "Two_Factor_Template__c": "OliviaLoanOTP"}', Optima_Sms_Setting__mdt.class);
        OptimaSmsService.sendCode('+918247258477', '654321', 'x');
        Assert.areEqual('callout:TwoFactor/SMS/918247258477/654321/OliviaLoanOTP', lastBody);
        Assert.isTrue(verifyMobile(sent.mobileVerificationKey, OptimaStepUpService.lastIssuedCode, false).success);
        try {
            OptimaSmsService.sendCode('+50371234567', '123456', 'x');
            Assert.fail('2Factor is India only');
        } catch (OptimaSmsService.SmsException e) {
            Assert.isTrue(e.getMessage().contains('Indian'));
        }
    }

    @IsTest
    static void voiceChannelCallsAndReadsTheCode() {
        useSettings('Voice');
        String key = emailKey(EMAIL, DUI);
        Test.setMock(HttpCalloutMock.class, new VoiceMock());
        Test.startTest();
        OptimaSendMobileCodeAction.Response sent = sendMobile(key, 'es');
        Test.stopTest();
        Assert.isNotNull(sent.mobileVerificationKey, sent.message);
        Assert.isTrue(sent.message.contains('llamada'), sent.message);
        String code = OptimaStepUpService.lastIssuedCode;
        String decoded = EncodingUtil.urlDecode(lastBody, 'UTF-8');
        Assert.isTrue(decoded.contains(code.substring(0, 1) + ', ' + code.substring(1, 2) + ', ' + code.substring(2, 3)), decoded);
        Assert.isTrue(decoded.contains('es-MX'), decoded);
        Assert.isTrue(decoded.contains('To=+918247258477'), decoded);
        Assert.isTrue(verifyMobile(sent.mobileVerificationKey, code, false).success);
        Assert.isTrue(OptimaSmsService.callScript('1234', 'en').contains('1, 2, 3, 4'));
    }

    @IsTest
    static void phoneNumbers() {
        Assert.areEqual('+50371234567', OptimaSmsService.normalizePhone('7123-4567'));
        Assert.areEqual('+50371234567', OptimaSmsService.normalizePhone('503 7123 4567'));
        Assert.areEqual('+918247258477', OptimaSmsService.normalizePhone('0091 82472 58477'));
        Assert.areEqual('+918247258477', OptimaSmsService.normalizePhone('+91 82472-58477'));
        Assert.isNull(OptimaSmsService.normalizePhone('123'));
        Assert.isNull(OptimaSmsService.normalizePhone(null));
        Assert.areEqual('8477', OptimaSmsService.lastFour('+918247258477'));
        OptimaSmsService.settingsCache = null;
        Assert.isNotNull(OptimaSmsService.channel());
        Assert.isTrue(OptimaSmsService.stepUpMinutes() > 0);
    }
}