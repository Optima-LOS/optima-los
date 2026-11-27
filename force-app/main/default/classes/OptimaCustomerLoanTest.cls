/**
 * Olivia "My Loans": email + DUI code check (loan inquiry), and the verified customer's loans and applications.
 */
@IsTest
private class OptimaCustomerLoanTest {

    private static final String EMAIL = 'loan.customer@example.com';
    private static final String DUI = '01234567-8';

    @TestSetup
    static void setup() {
        Account c = new Account(
            RecordTypeId = [SELECT Id FROM RecordType WHERE SobjectType = 'Account' AND IsPersonType = TRUE AND IsActive = TRUE LIMIT 1].Id,
            FirstName = 'Rosa',
            LastName = 'Lopez',
            PersonEmail = EMAIL,
            DUI_Number__c = DUI
        );
        Account other = new Account(
            RecordTypeId = c.RecordTypeId,
            FirstName = 'Otro',
            LastName = 'Cliente',
            PersonEmail = 'other.customer@example.com',
            DUI_Number__c = '09999999-9'
        );
        insert new List<Account>{ c, other };

        ApplicationForm form = new ApplicationForm(
            AccountId = c.Id,
            Status__c = 'Registered',
            Product_Name__c = 'Working Capital Loan',
            Requested_Amount__c = 2500,
            Term_Months__c = 24
        );
        ApplicationForm otherForm = new ApplicationForm(
            AccountId = other.Id,
            Status__c = 'Registered',
            Product_Name__c = 'Seasonal Loan'
        );
        insert new List<ApplicationForm>{ form, otherForm };
        insert new DocumentChecklistItem(ParentRecordId = form.Id, Name = 'DUI copy', IsRequired = true, Status = 'New');

        FinancialAccount loan = new FinancialAccount(
            Name = 'Working Capital Loan',
            FinancialAccountNumber = 'OPT-LN-55551234',
            Type = 'Loan',
            Status = 'Active',
            PrincipalAmount = 3000,
            Balance__c = 2450.5,
            AmountDue = 145.25,
            PaymentDueDate = Date.today().addDays(10),
            InterestRate = 14.5,
            Term = 24,
            Payments_Made__c = 4,
            Days_Past_Due__c = 3,
            OpeningDate = Date.today().addMonths(-4),
            MaturityDate = Date.today().addMonths(20),
            Application_Form__c = form.Id
        );
        insert loan;
        insert new FinancialAccountParty(FinancialAccountId = loan.Id, AccountId = c.Id, Role = 'Owner');
    }

    private static Account rosa() {
        return [SELECT Id FROM Account WHERE PersonEmail = :EMAIL LIMIT 1];
    }

    /** Auto-numbered application name of a customer. */
    private static String formName(String email) {
        return [SELECT Name FROM ApplicationForm WHERE Account.PersonEmail = :email LIMIT 1].Name;
    }

    private static void useSettings() {
        OptimaPortalService.settingsCache = (Optima_Portal_Setting__mdt) JSON.deserialize(
            '{"OTP_Enabled__c": false, "OTP_Length__c": 6, "OTP_Validity_Minutes__c": 10, "OTP_Max_Attempts__c": 3, '
                + '"OTP_Max_Resends__c": 2, "OTP_Resend_Cooldown_Seconds__c": 0}',
            Optima_Portal_Setting__mdt.class
        );
        OptimaEmailService.sendResultOverride = true;
    }

    private static OptimaSendLoanCodeAction.Response send(String email, String dui, String lang) {
        OptimaSendLoanCodeAction.Request r = new OptimaSendLoanCodeAction.Request();
        r.email = email;
        r.idNumber = dui;
        r.language = lang;
        return OptimaSendLoanCodeAction.run(new List<OptimaSendLoanCodeAction.Request>{ r })[0];
    }

    private static OptimaVerifyLoanCodeAction.Response verify(String key, String code, Boolean resend) {
        OptimaVerifyLoanCodeAction.Request r = new OptimaVerifyLoanCodeAction.Request();
        r.verificationKey = key;
        r.code = code;
        r.resend = resend;
        r.language = 'en';
        return OptimaVerifyLoanCodeAction.run(new List<OptimaVerifyLoanCodeAction.Request>{ r })[0];
    }

    private static OptimaMyLoansAction.Response myLoans(String key, String lang) {
        OptimaMyLoansAction.Request r = new OptimaMyLoansAction.Request();
        r.verificationKey = key;
        r.language = lang;
        return OptimaMyLoansAction.run(new List<OptimaMyLoansAction.Request>{ r })[0];
    }

    private static OptimaMyLoansAction.Response details(String key, String reference, String lang) {
        OptimaLoanDetailsAction.Request r = new OptimaLoanDetailsAction.Request();
        r.verificationKey = key;
        r.reference = reference;
        r.language = lang;
        return OptimaLoanDetailsAction.run(new List<OptimaLoanDetailsAction.Request>{ r })[0];
    }

    /** Sends and verifies a code for Rosa; returns the verified key. */
    private static String verifiedKey() {
        useSettings();
        String key = send(EMAIL, DUI, 'en').verificationKey;
        Assert.isTrue(verify(key, OptimaLoanOtpService.lastIssuedCode, false).success);
        return key;
    }

    // ------------------------------------------------------------------ verification

    @IsTest
    static void matchingCustomerIsVerifiedEvenWhenWebsiteCodesAreOff() {
        useSettings();
        OptimaSendLoanCodeAction.Response sent = send(' Loan.Customer@Example.com ', '012345678', 'en');
        Assert.isNotNull(sent.verificationKey);
        Assert.isTrue(sent.message.contains('l***') || sent.message.contains('@example.com'), sent.message);
        Assert.areEqual(1, OptimaEmailService.sendAttempts, 'code emailed');

        OptimaVerifyLoanCodeAction.Response wrong = verify(sent.verificationKey, '000000' == OptimaLoanOtpService.lastIssuedCode ? '111111' : '000000', false);
        Assert.isFalse(wrong.success);
        Assert.isTrue(wrong.message.contains('Attempts left: 2'), wrong.message);
        Assert.isNull(OptimaLoanOtpService.verifiedCustomer(sent.verificationKey), 'not verified yet');

        OptimaVerifyLoanCodeAction.Response ok = verify(sent.verificationKey, OptimaLoanOtpService.lastIssuedCode, false);
        Assert.isTrue(ok.success, ok.message);
        Assert.areEqual(rosa().Id, OptimaLoanOtpService.verifiedCustomer(sent.verificationKey));
        Assert.isTrue(ok.message.contains('Rosa'), ok.message);

        // The same code cannot be used twice.
        Assert.isFalse(verify(sent.verificationKey, OptimaLoanOtpService.lastIssuedCode, false).success);
        Assert.areEqual(1, [SELECT COUNT() FROM ApplicationForm WHERE AccountId = :rosa().Id], 'nothing created');
    }

    @IsTest
    static void wrongDuiSendsNothingButAnswersTheSame() {
        useSettings();
        OptimaSendLoanCodeAction.Response sent = send(EMAIL, '09999999-9', 'es');
        Assert.isNotNull(sent.verificationKey);
        Assert.isTrue(sent.message.startsWith('Si el correo y el DUI coinciden'), sent.message);
        Assert.areEqual(0, OptimaEmailService.sendAttempts, 'no email for a mismatch');
        OptimaVerifyLoanCodeAction.Response res = verify(sent.verificationKey, OptimaLoanOtpService.lastIssuedCode, false);
        Assert.isFalse(res.success, 'even the right code fails without a matching customer');
        Assert.isNull(OptimaLoanOtpService.verifiedCustomer(sent.verificationKey));
        Assert.isTrue(myLoans(sent.verificationKey, 'en').needsVerification);
    }

    @IsTest
    static void resendAndMissingInputs() {
        useSettings();
        OptimaSendLoanCodeAction.Response sent = send(EMAIL, DUI, 'en');
        OptimaVerifyLoanCodeAction.Response again = verify(sent.verificationKey, null, true);
        Assert.isTrue(again.message.contains('new code'), again.message);
        Assert.areEqual(2, OptimaEmailService.sendAttempts);
        Assert.isTrue(verify(sent.verificationKey, OptimaLoanOtpService.lastIssuedCode, false).success);

        Assert.isTrue(verify(null, '123456', false).message.contains('No code has been sent'));
        Assert.isTrue(verify('not-a-key', '123456', false).message.contains('expired'));
        Assert.isTrue(send('', DUI, 'en').message.contains('email and DUI'));
        Assert.isTrue(OptimaVerifyLoanCodeAction.errorText(OptimaPortalException.RESEND_LIMIT, 'es').startsWith('Ya no'));
        Assert.isTrue(OptimaVerifyLoanCodeAction.errorText(null, 'en').contains('2121-0606'));
    }

    // ------------------------------------------------------------------ loans

    @IsTest
    static void myLoansListsOnlyTheCustomersRecords() {
        String key = verifiedKey();
        OptimaMyLoansAction.Response res = myLoans(key, 'en');
        Assert.isFalse(res.needsVerification);
        Assert.isTrue(res.message.contains('Working Capital Loan (ending 1234)'), res.message);
        Assert.isTrue(res.message.contains('balance $2,450.50'), res.message);
        Assert.isTrue(res.message.contains('Next payment: $145.25'), res.message);
        Assert.isTrue(res.message.contains(formName(EMAIL)), res.message);
        Assert.isFalse(res.message.contains(formName('other.customer@example.com')), 'another customer\'s application must not show');

        OptimaMyLoansAction.Response es = myLoans(key, 'es');
        Assert.isTrue(es.message.contains('Sus créditos y cuentas'), es.message);
        Assert.isTrue(es.message.contains('Registrada'), es.message);
    }

    @IsTest
    static void notVerifiedAsksToVerify() {
        Assert.isTrue(myLoans(null, 'en').needsVerification);
        Assert.isTrue(myLoans('garbage', 'es').needsVerification);
        Assert.isTrue(myLoans(rosa().Id, 'en').needsVerification, 'a customer Id is not proof of identity');
        Assert.isTrue(details(null, 'AF-00000001', 'en').needsVerification);

        // A code that was sent but never typed does not verify.
        useSettings();
        String pending = send(EMAIL, DUI, 'en').verificationKey;
        Assert.isTrue(myLoans(pending, 'en').needsVerification);

        // A verification older than an hour no longer works.
        String key = verifiedKey();
        Assert.isFalse(myLoans(key, 'en').needsVerification);
        Optima_Email_Verification__c v = [SELECT Id FROM Optima_Email_Verification__c WHERE Status__c = 'Verified' LIMIT 1];
        update new Optima_Email_Verification__c(Id = v.Id, Verified_At__c = Datetime.now().addMinutes(-61));
        Assert.isTrue(myLoans(key, 'en').needsVerification);
    }

    @IsTest
    static void serviceRejectsNonCustomers() {
        try {
            OptimaCustomerLoanService.myLoans(UserInfo.getUserId(), 'en');
            Assert.fail('expected NotVerifiedException');
        } catch (OptimaCustomerLoanService.NotVerifiedException e) {
            Assert.isNotNull(e);
        }
    }

    @IsTest
    static void detailsOfApplicationAndLoan() {
        String customerId = verifiedKey();
        String app = details(customerId, formName(EMAIL).toLowerCase(), 'en').message;
        Assert.isTrue(app.contains('Status: Registered'), app);
        Assert.isTrue(app.contains('Documents still needed: DUI copy'), app);
        Assert.isTrue(app.contains('Loan opened from this application'), app);

        String loan = details(customerId, '1234', 'es').message;
        Assert.isTrue(loan.contains('Saldo pendiente: $2,450.50'), loan);
        Assert.isTrue(loan.contains('Días de atraso: 3'), loan);
        Assert.isTrue(loan.contains('Cuotas pagadas: 4 de 24'), loan);

        String notMine = details(customerId, formName('other.customer@example.com'), 'en').message;
        Assert.isTrue(notMine.startsWith('I could not find'), notMine);
        Assert.isFalse(notMine.contains('Seasonal Loan'), notMine);

        Assert.isTrue(details(customerId, '', 'en').message.contains('Your loans and accounts'));
    }

    @IsTest
    static void productTheCustomerDoesNotHoldGetsProductInformation() {
        Database.insert(new Product2(Name = 'Asset Acquisition Loan', Name_ES__c = 'Adquisición de activos',
            ProductCode = 'Loan_Asset_Acquisition', Family = 'Optima', IsActive = true, Display_on_Portal__c = true,
            Portal_Product_Type__c = 'Loan', Description = 'Finance machinery and equipment.',
            Description_ES__c = 'Financie maquinaria y equipo.', Min_Amount__c = 1000, Max_Amount__c = 50000), AccessLevel.SYSTEM_MODE);
        String customerId = verifiedKey();

        String en = details(customerId, 'asset acquisition loan', 'en').message;
        Assert.isTrue(en.startsWith('The customer has no loan or application for this product'), en);
        Assert.isTrue(en.contains('Finance machinery and equipment.'), en);

        String es = details(customerId, 'crédito de adquisicion de activos', 'es').message;
        Assert.isTrue(es.contains('Financie maquinaria y equipo.'), es);

        String held = details(customerId, 'Working Capital Loan', 'en').message;
        Assert.isFalse(held.contains('General product information'), held);

        Assert.isNull(OptimaCustomerLoanService.productInfo('my loan', false));
    }

    @IsTest
    static void demoLoanSeeder() {
        String other = formName('other.customer@example.com');
        Id loanId = OptimaDemoLoanSeeder.seed(other, 'OPT-LN-TEST-9876', 900, 80, Date.today().addDays(5), 12, 1, 0, Date.today().addMonths(-1));
        Assert.isNotNull(loanId);
        Account otherCustomer = [SELECT Id FROM Account WHERE PersonEmail = 'other.customer@example.com'];
        Assert.isTrue(OptimaCustomerLoanService.myLoans(otherCustomer.Id, 'en').contains('(ending 9876)'));
        Assert.areEqual(1, OptimaDemoLoanSeeder.remove(new Set<String>{ 'OPT-LN-TEST-9876' }));
        Assert.areEqual(0, [SELECT COUNT() FROM FinancialAccountParty WHERE AccountId = :otherCustomer.Id]);
    }

    @IsTest
    static void customerWithNothing() {
        Account other = [SELECT Id FROM Account WHERE PersonEmail = 'other.customer@example.com'];
        delete [SELECT Id FROM ApplicationForm WHERE AccountId = :other.Id];
        Assert.isTrue(OptimaCustomerLoanService.myLoans(other.Id, 'en').contains('We found no loans'));
    }

    @IsTest
    static void helpers() {
        Assert.areEqual('$1,234,567.80', OptimaCustomerLoanService.money(1234567.8));
        Assert.areEqual('$5.00', OptimaCustomerLoanService.money(5));
        Assert.areEqual('-$12.50', OptimaCustomerLoanService.money(-12.5));
        Assert.areEqual('', OptimaCustomerLoanService.money(null));
        Assert.isTrue(OptimaCustomerLoanService.matchesApplication('AF-00000048', 'AF48'));
        Assert.isTrue(OptimaCustomerLoanService.matchesApplication('AF-00000048', '48'));
        Assert.isFalse(OptimaCustomerLoanService.matchesApplication('AF-00000048', '49'));
        Assert.areEqual('Sin estado', OptimaCustomerLoanService.statusLabel(null, true));
        Assert.areEqual('Under Review', OptimaCustomerLoanService.statusLabel('Under Review', false));
        Assert.isTrue(OptimaLoanOtpService.loanIntro('Hi. Use this code to verify your email and continue your Optima application: 1').contains('Olivia'));
        Assert.isNull(OptimaLoanOtpService.loanIntro(null));
    }

    @IsTest
    static void emailUsesTheLoanWording() {
        useSettings();
        OptimaSendLoanCodeAction.Response sent = send(EMAIL, DUI, 'es');
        Optima_Email_Verification__c v = [SELECT Context__c, Email_Text_Body__c FROM Optima_Email_Verification__c LIMIT 1];
        Assert.areEqual('Loan Inquiry', v.Context__c);
        Assert.isTrue(v.Email_Text_Body__c.contains('consultar tus créditos con Olivia'), v.Email_Text_Body__c);
        Assert.isTrue(v.Email_Text_Body__c.contains(OptimaLoanOtpService.lastIssuedCode));
    }
}