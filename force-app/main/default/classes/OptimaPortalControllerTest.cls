/**
 * End-to-end tests of the guest journey through OptimaPortalController. The catalogue (products and
 * their documents) comes from OptimaTestDataFactory; amounts and terms are derived from it.
 */
@IsTest
private class OptimaPortalControllerTest {
    private static final String SAVINGS_CODE = 'Savings_Electronic';
    private static final String LOAN_CODE = 'Loan_Working_Capital';
    private static final String EMAIL = 'maria.lopez@example.com';
    private static final String PDF_BASE64 = EncodingUtil.base64Encode(Blob.valueOf('%PDF-1.4\n%Optima test\n%%EOF'));
    private static final String PNG_BASE64 = EncodingUtil.base64Encode(
        EncodingUtil.convertFromHex('89504E470D0A1A0A0000000D49484452')
    );

    private class TestException extends Exception {
    }

    // ------------------------------------------------------------------ helpers

    @TestSetup
    static void createCatalog() {
        OptimaTestDataFactory.createCatalog();
    }

    private static Optima_Product__mdt productRecord(String code) {
        Product2 p = [
            SELECT ProductCode, Portal_Product_Type__c, Name, Min_Amount__c, Max_Amount__c, Min_Term_Months__c,
                Max_Term_Months__c, Min_Age__c
            FROM Product2
            WHERE ProductCode = :code
        ];
        return (Optima_Product__mdt) JSON.deserialize(JSON.serialize(new Map<String, Object>{
            'DeveloperName' => p.ProductCode, 'Product_Type__c' => p.Portal_Product_Type__c, 'Name_EN__c' => p.Name,
            'Min_Amount__c' => p.Min_Amount__c, 'Max_Amount__c' => p.Max_Amount__c,
            'Min_Term_Months__c' => p.Min_Term_Months__c, 'Max_Term_Months__c' => p.Max_Term_Months__c,
            'Min_Age__c' => p.Min_Age__c
        }), Optima_Product__mdt.class);
    }

    private static Map<String, Object> payload(String productCode, String email) {
        Optima_Product__mdt product = productRecord(productCode);
        Map<String, Object> data = new Map<String, Object>{
            'productCode' => productCode,
            'firstName' => 'Maria',
            'lastName' => 'Lopez',
            'email' => email,
            'mobilePhone' => '7012-3456',
            'dui' => '01234567-8',
            'dateOfBirth' => '1990-05-15',
            'privacyConsent' => true,
            'language' => 'es',
            'siteUrl' => 'https://optima-test.my.site.com/portal',
            'applicationPath' => '/application'
        };
        if (product.Product_Type__c == 'Loan') {
            data.put('requestedAmount', product.Min_Amount__c != null ? product.Min_Amount__c : 1000.00);
            data.put('termMonths', product.Min_Term_Months__c != null ? product.Min_Term_Months__c.intValue() : 12);
            data.put('loanPurpose', 'Inventory for the store');
        } else {
            data.put('initialDeposit', product.Min_Amount__c != null ? product.Min_Amount__c + 20 : 25.00);
        }
        return data;
    }

    private static Map<String, Object> fullPersonalInfo() {
        return new Map<String, Object>{
            'firstName' => 'María José',
            'lastName' => 'López',
            'email' => EMAIL,
            'mobilePhone' => '+503 7012 3456',
            'dui' => '012345678',
            'nit' => '012345678',
            'dateOfBirth' => '1990-05-15',
            'gender' => 'Female',
            'maritalStatus' => 'Married',
            'nationality' => 'Salvadoran',
            'addressLine' => 'Calle El Mirador 123',
            'department' => 'La Libertad',
            'municipality' => 'Santa Tecla',
            'occupation' => 'Merchant',
            'employmentType' => 'SME - Company',
            'employerName' => 'Tienda Maria',
            'monthlyIncome' => 1200.50,
            'yearsInBusiness' => 5
        };
    }

    /** Registers the way the LWC does: start, then verify with the emailed code. */
    private static OptimaPortalModels.RegistrationResult register(Map<String, Object> data) {
        OptimaEmailService.sendResultOverride = true;
        OptimaPortalModels.OtpChallenge challenge = OptimaPortalController.startRegistration(JSON.serialize(data));
        if (challenge.otpRequired != true) {
            return challenge.registration;
        }
        OptimaPortalModels.OtpVerifyResult verified = OptimaPortalController.verifyRegistration(
            challenge.verificationKey,
            OptimaOtpService.lastIssuedCode
        );
        Assert.isTrue(verified.success, 'Verification failed: ' + verified.errorCode);
        Assert.areEqual(verified.accessToken, verified.registration.accessToken);
        return verified.registration;
    }

    private static void assertRegisterFails(Map<String, Object> data, String expectedCode) {
        assertRegisterFails(JSON.serialize(data), expectedCode);
    }

    private static void assertRegisterFails(String rawPayload, String expectedCode) {
        try {
            OptimaPortalController.startRegistration(rawPayload);
            Assert.fail('Expected ' + expectedCode);
        } catch (AuraHandledException e) {
            Assert.areEqual(expectedCode, e.getMessage());
        }
    }

    private static void assertGetApplicationFails(String token, String expectedCode) {
        try {
            OptimaPortalController.getApplication(token);
            Assert.fail('Expected ' + expectedCode);
        } catch (AuraHandledException e) {
            Assert.areEqual(expectedCode, e.getMessage());
        }
    }

    private static void assertSaveFails(String token, Map<String, Object> data, String expectedCode) {
        try {
            OptimaPortalController.savePersonalInfo(token, JSON.serialize(data));
            Assert.fail('Expected ' + expectedCode);
        } catch (AuraHandledException e) {
            Assert.areEqual(expectedCode, e.getMessage());
        }
    }

    private static void assertUploadFails(
        String token,
        String documentId,
        String fileName,
        String base64Data,
        String contentType,
        String expectedCode
    ) {
        try {
            OptimaPortalController.uploadDocument(token, documentId, fileName, base64Data, contentType);
            Assert.fail('Expected ' + expectedCode);
        } catch (AuraHandledException e) {
            Assert.areEqual(expectedCode, e.getMessage());
        }
    }

    private static void assertSubmitFails(String token, Boolean declarationAccepted, String expectedCode) {
        try {
            OptimaPortalController.submitApplication(token, declarationAccepted);
            Assert.fail('Expected ' + expectedCode);
        } catch (AuraHandledException e) {
            Assert.areEqual(expectedCode, e.getMessage());
        }
    }

    private static ApplicationForm formByNumber(String applicationNumber) {
        return [
            SELECT
                Id,
                Name,
                Lead__c,
                Primary_Applicant__c,
                Status__c,
                Channel__c,
                Product_Code__c,
                Product_Name__c,
                Product_Type__c,
                Requested_Amount__c,
                Term_Months__c,
                Loan_Purpose__c,
                Initial_Deposit__c,
                Privacy_Consent__c,
                Declaration_Accepted__c,
                Preferred_Language__c,
                Current_Step__c,
                Registration_Date__c,
                Submitted_Date__c,
                Access_Token_Hash__c,
                Access_Token_Expires__c,
                Link_Sent_Count__c,
                Last_Link_Sent__c
            FROM ApplicationForm
            WHERE Name = :applicationNumber
        ];
    }

    // ------------------------------------------------------------------ catalogue

    @IsTest
    static void getProductsReturnsActiveCatalogueInOrder() {
        List<Product2> active = [SELECT Id FROM Product2 WHERE IsActive = TRUE AND Display_on_Portal__c = TRUE];

        Test.startTest();
        List<OptimaPortalModels.ProductDTO> products = OptimaPortalController.getProducts();
        OptimaPortalModels.ProductDTO loan = OptimaPortalController.getProduct(LOAN_CODE);
        Test.stopTest();

        Assert.areEqual(active.size(), products.size(), 'Only active products are returned');
        Integer previousSort = -1;
        for (OptimaPortalModels.ProductDTO product : products) {
            Assert.isNotNull(product.code);
            Assert.isNotNull(product.featuresEn);
            for (String feature : product.featuresEn) {
                Assert.isTrue(String.isNotBlank(feature), 'Blank feature lines are dropped');
            }
            if (product.sortOrder != null) {
                Assert.isTrue(product.sortOrder >= previousSort, 'Products are sorted by Sort_Order__c');
                previousSort = product.sortOrder;
            }
        }
        Optima_Product__mdt loanRecord = productRecord(LOAN_CODE);
        Assert.areEqual(LOAN_CODE, loan.code);
        Assert.areEqual('Loan', loan.productType);
        Assert.areEqual(loanRecord.Min_Amount__c, loan.minAmount);
        Assert.areEqual(loanRecord.Max_Term_Months__c.intValue(), loan.maxTerm);

        for (String badCode : new List<String>{ 'Not_A_Product', 'bad code!', null }) {
            try {
                OptimaPortalController.getProduct(badCode);
                Assert.fail('Expected INVALID_PRODUCT');
            } catch (AuraHandledException e) {
                Assert.areEqual('INVALID_PRODUCT', e.getMessage());
            }
        }
    }

    // ------------------------------------------------------------------ registration

    @IsTest
    static void registerLoanCreatesLeadApplicantFormAndChecklist() {
        OptimaTokenService.lastIssuedToken = null;

        Test.startTest();
        OptimaPortalModels.RegistrationResult result = register(payload(LOAN_CODE, EMAIL));
        Test.stopTest();

        Assert.isTrue(result.success);
        Assert.isTrue(result.applicationNumber.startsWith('AF-'), result.applicationNumber);
        Assert.areEqual('ma***@example.com', result.maskedEmail);
        Assert.isNotNull(result.emailSent);
        Assert.areEqual(OptimaTokenService.lastIssuedToken, result.accessToken, 'The verified registrant gets the link token');
        Assert.areEqual('es', result.language);

        Optima_Product__mdt loanRecord = productRecord(LOAN_CODE);
        ApplicationForm form = formByNumber(result.applicationNumber);
        Assert.areEqual('Registered', form.Status__c);
        Assert.areEqual('Website', form.Channel__c);
        Assert.areEqual(LOAN_CODE, form.Product_Code__c);
        Assert.areEqual('Loan', form.Product_Type__c);
        Assert.areEqual(loanRecord.Name_EN__c, form.Product_Name__c);
        Assert.areEqual(loanRecord.Min_Amount__c.setScale(2), form.Requested_Amount__c.setScale(2));
        Assert.areEqual(loanRecord.Min_Term_Months__c.intValue(), form.Term_Months__c.intValue());
        Assert.areEqual('Inventory for the store', form.Loan_Purpose__c);
        Assert.isNull(form.Initial_Deposit__c);
        Assert.isTrue(form.Privacy_Consent__c);
        Assert.areEqual('es', form.Preferred_Language__c);
        Assert.areEqual('personal', form.Current_Step__c);
        Assert.isNotNull(form.Registration_Date__c);
        Assert.areEqual(1, form.Link_Sent_Count__c.intValue());
        Assert.isNotNull(form.Last_Link_Sent__c);
        Assert.isTrue(form.Access_Token_Expires__c > Datetime.now());

        String token = OptimaTokenService.lastIssuedToken;
        Assert.areEqual(64, token.length());
        Assert.areEqual(OptimaTokenService.hashToken(token), form.Access_Token_Hash__c, 'Only the hash is stored');

        Lead lead = [
            SELECT FirstName, LastName, LeadSource, MobilePhone, DUI_Number__c, Product_Interest__c,
                Preferred_Language__c, Latest_Application__c
            FROM Lead
            WHERE Id = :form.Lead__c
        ];
        Assert.areEqual('Maria', lead.FirstName);
        Assert.areEqual('Lopez', lead.LastName);
        Assert.areEqual('Web', lead.LeadSource);
        Assert.areEqual('+503 7012-3456', lead.MobilePhone);
        Assert.areEqual('01234567-8', lead.DUI_Number__c);
        Assert.areEqual(loanRecord.Name_EN__c, lead.Product_Interest__c);
        Assert.areEqual('es', lead.Preferred_Language__c);
        Assert.areEqual(form.Id, lead.Latest_Application__c);

        Applicant applicant = [
            SELECT Name, FirstName, LastName, Role, Email, Lead__c, ApplicationFormId, BirthDate,
                Personal_Info_Completed__c
            FROM Applicant
            WHERE Id = :form.Primary_Applicant__c
        ];
        Assert.areEqual('Maria Lopez', applicant.FirstName + ' ' + applicant.LastName);
        Assert.areEqual('Primary Applicant', applicant.Role);
        Assert.areEqual(EMAIL, applicant.Email);
        Assert.areEqual(form.Lead__c, applicant.Lead__c);
        Assert.areEqual(form.Id, applicant.ApplicationFormId);
        Assert.areEqual(Date.newInstance(1990, 5, 15), applicant.BirthDate);
        Assert.isFalse(applicant.Personal_Info_Completed__c);

        Set<String> expectedCodes = new Set<String>();
        for (Product_Document__c pd : [
            SELECT Document_Code__c FROM Product_Document__c WHERE Product__r.ProductCode = :LOAN_CODE AND Active__c = TRUE
        ]) {
            expectedCodes.add(pd.Document_Code__c);
        }
        Set<String> actualCodes = new Set<String>();
        for (DocumentChecklistItem doc : [
            SELECT Document_Code__c, Status, Application_Applicant__c
            FROM DocumentChecklistItem
            WHERE ParentRecordId = :form.Id
        ]) {
            actualCodes.add(doc.Document_Code__c);
            Assert.areEqual('New', doc.Status);
            Assert.areEqual(form.Primary_Applicant__c, doc.Application_Applicant__c);
        }
        Assert.areEqual(expectedCodes, actualCodes, 'Checklist follows the product documents');
    }

    @IsTest
    static void registerUpdatesMatchingOpenLead() {
        Lead existing = new Lead(
            FirstName = 'Old',
            LastName = 'Name',
            Email = 'existing.lead@example.com',
            Company = 'Existing Co',
            LeadSource = 'Other'
        );
        insert existing;
        Lead leadBefore = [SELECT Status, OwnerId, LeadSource FROM Lead WHERE Id = :existing.Id];

        Map<String, Object> data = payload(SAVINGS_CODE, 'Existing.Lead@Example.com');
        data.put('language', 'en');
        Test.startTest();
        OptimaPortalModels.RegistrationResult result = register(data);
        Test.stopTest();

        ApplicationForm form = formByNumber(result.applicationNumber);
        Assert.areEqual(existing.Id, form.Lead__c, 'The existing open lead is reused');
        Assert.areEqual(1, [SELECT COUNT() FROM Lead WHERE Email = 'existing.lead@example.com']);

        Lead leadAfter = [
            SELECT FirstName, LastName, Status, OwnerId, LeadSource, Preferred_Language__c, Product_Interest__c,
                Latest_Application__c
            FROM Lead
            WHERE Id = :existing.Id
        ];
        Assert.areEqual('Maria', leadAfter.FirstName);
        Assert.areEqual('Lopez', leadAfter.LastName);
        Assert.areEqual(leadBefore.Status, leadAfter.Status, 'Status is not touched');
        Assert.areEqual(leadBefore.OwnerId, leadAfter.OwnerId, 'Owner is not touched');
        Assert.areEqual(leadBefore.LeadSource, leadAfter.LeadSource, 'LeadSource is not touched');
        Assert.areEqual('en', leadAfter.Preferred_Language__c);
        Assert.areEqual(productRecord(SAVINGS_CODE).Name_EN__c, leadAfter.Product_Interest__c);
        Assert.areEqual(form.Id, leadAfter.Latest_Application__c);
        Assert.areEqual('Savings', form.Product_Type__c);
        Assert.isNotNull(form.Initial_Deposit__c);
        Assert.isNull(form.Requested_Amount__c);
    }

    @IsTest
    static void registerNormalizesDuiAndPhone() {
        Map<String, Object> data = payload(SAVINGS_CODE, EMAIL);
        data.put('dui', '012345678');
        data.put('mobilePhone', '+503 2234 5678');
        data.put('initialDeposit', '25.50');
        data.put('firstName', '  <b>Maria</b>  ');

        Test.startTest();
        OptimaPortalModels.RegistrationResult result = register(data);
        Test.stopTest();

        ApplicationForm form = formByNumber(result.applicationNumber);
        Applicant applicant = [
            SELECT FirstName, DUI_Number__c, Phone
            FROM Applicant
            WHERE Id = :form.Primary_Applicant__c
        ];
        Assert.areEqual('01234567-8', applicant.DUI_Number__c);
        Assert.areEqual('+503 2234-5678', applicant.Phone);
        Assert.isFalse(applicant.FirstName.contains('<'), 'Angle brackets are stripped');
        Assert.areEqual(25.50, form.Initial_Deposit__c.setScale(2));
    }

    @IsTest
    static void registerRejectsInvalidInput() {
        Optima_Product__mdt loan = productRecord(LOAN_CODE);
        Optima_Product__mdt savings = productRecord(SAVINGS_CODE);
        Map<String, Object> data;

        Test.startTest();
        assertRegisterFails('', 'REQUIRED_FIELDS');
        assertRegisterFails('not json', 'REQUIRED_FIELDS');
        assertRegisterFails('[1, 2]', 'REQUIRED_FIELDS');

        data = payload(LOAN_CODE, EMAIL);
        data.remove('firstName');
        assertRegisterFails(data, 'REQUIRED_FIELDS');

        data = payload(LOAN_CODE, EMAIL);
        data.put('privacyConsent', false);
        assertRegisterFails(data, 'CONSENT_REQUIRED');

        data = payload(LOAN_CODE, EMAIL);
        data.put('productCode', 'Unknown_Product');
        assertRegisterFails(data, 'INVALID_PRODUCT');

        data = payload(LOAN_CODE, EMAIL);
        data.put('email', 'not-an-email');
        assertRegisterFails(data, 'INVALID_EMAIL');

        data = payload(LOAN_CODE, EMAIL);
        data.put('dui', '12');
        assertRegisterFails(data, 'INVALID_DUI');

        data = payload(LOAN_CODE, EMAIL);
        data.put('mobilePhone', '12-34');
        assertRegisterFails(data, 'INVALID_PHONE');

        data = payload(LOAN_CODE, EMAIL);
        data.put('dateOfBirth', String.valueOf(Date.today().addYears(-10)));
        assertRegisterFails(data, 'UNDERAGE');

        // The savings test product allows 16, but the website floor of 18 still applies.
        data = payload(SAVINGS_CODE, EMAIL);
        data.put('dateOfBirth', String.valueOf(Date.today().addYears(-17)));
        assertRegisterFails(data, 'UNDERAGE');

        data = payload(LOAN_CODE, EMAIL);
        data.put('dateOfBirth', '1990-02-30');
        assertRegisterFails(data, 'REQUIRED_FIELDS');

        data = payload(LOAN_CODE, EMAIL);
        data.put('requestedAmount', loan.Min_Amount__c != null ? loan.Min_Amount__c - 1 : -1.00);
        assertRegisterFails(data, 'AMOUNT_OUT_OF_RANGE');

        data = payload(LOAN_CODE, EMAIL);
        data.put('requestedAmount', loan.Max_Amount__c != null ? loan.Max_Amount__c + 1 : 1000000000000000.00);
        assertRegisterFails(data, 'AMOUNT_OUT_OF_RANGE');

        data = payload(LOAN_CODE, EMAIL);
        data.put('termMonths', loan.Max_Term_Months__c != null ? loan.Max_Term_Months__c.intValue() + 1 : 1000);
        assertRegisterFails(data, 'TERM_OUT_OF_RANGE');

        data = payload(LOAN_CODE, EMAIL);
        data.put('termMonths', 'twelve');
        assertRegisterFails(data, 'TERM_OUT_OF_RANGE');

        data = payload(LOAN_CODE, EMAIL);
        data.remove('requestedAmount');
        assertRegisterFails(data, 'REQUEST_INCOMPLETE');

        data = payload(SAVINGS_CODE, EMAIL);
        data.put('initialDeposit', savings.Min_Amount__c != null ? savings.Min_Amount__c - 1 : -1.00);
        assertRegisterFails(data, 'AMOUNT_OUT_OF_RANGE');
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM ApplicationForm], 'Nothing is written on validation errors');
        Assert.areEqual(0, [SELECT COUNT() FROM Lead WHERE Email = :EMAIL]);
        Assert.areEqual(0, [SELECT COUNT() FROM Optima_Email_Verification__c], 'No challenge for invalid input');
    }

    // ------------------------------------------------------------------ resume link

    @IsTest
    static void requestResumeLinkRotatesTokenWithoutRevealingMatches() {
        OptimaPortalModels.RegistrationResult result = register(payload(SAVINGS_CODE, EMAIL));
        String firstToken = OptimaTokenService.lastIssuedToken;
        String shortNumber = String.valueOf(Integer.valueOf(result.applicationNumber.substringAfter('AF-')));

        Test.startTest();
        OptimaTokenService.lastIssuedToken = null;
        Assert.isTrue(OptimaPortalController.requestResumeLink(EMAIL.toUpperCase(), 'af-' + shortNumber, 'en', null, null));
        String secondToken = OptimaTokenService.lastIssuedToken;

        OptimaTokenService.lastIssuedToken = null;
        Assert.isTrue(OptimaPortalController.requestResumeLink('nobody@example.com', result.applicationNumber, 'es', null, null));
        Assert.isNull(OptimaTokenService.lastIssuedToken, 'No link for a non-matching email');
        Assert.isTrue(OptimaPortalController.requestResumeLink(EMAIL, 'XYZ', 'es', null, null));
        Assert.isNull(OptimaTokenService.lastIssuedToken, 'No link for an unparseable application number');

        try {
            OptimaPortalController.requestResumeLink('bad-email', result.applicationNumber, 'es', null, null);
            Assert.fail('Expected INVALID_EMAIL');
        } catch (AuraHandledException e) {
            Assert.areEqual('INVALID_EMAIL', e.getMessage());
        }
        try {
            OptimaPortalController.requestResumeLink(EMAIL, ' ', 'es', null, null);
            Assert.fail('Expected REQUIRED_FIELDS');
        } catch (AuraHandledException e) {
            Assert.areEqual('REQUIRED_FIELDS', e.getMessage());
        }
        Test.stopTest();

        Assert.isNotNull(secondToken, 'A matching request issues a new link');
        Assert.areNotEqual(firstToken, secondToken);
        ApplicationForm form = formByNumber(result.applicationNumber);
        Assert.areEqual(2, form.Link_Sent_Count__c.intValue());
        Assert.areEqual(OptimaTokenService.hashToken(secondToken), form.Access_Token_Hash__c);
        assertGetApplicationFails(firstToken, 'INVALID_LINK');
        Assert.areEqual(result.applicationNumber, OptimaPortalController.getApplication(secondToken).applicationNumber);
    }

    // ------------------------------------------------------------------ getApplication

    @IsTest
    static void getApplicationValidatesToken() {
        OptimaPortalModels.RegistrationResult result = register(payload(LOAN_CODE, EMAIL));
        String token = OptimaTokenService.lastIssuedToken;
        Optima_Product__mdt loanRecord = productRecord(LOAN_CODE);

        Test.startTest();
        OptimaPortalModels.ApplicationDTO app = OptimaPortalController.getApplication(token);
        Assert.areEqual(result.applicationNumber, app.applicationNumber);
        Assert.areEqual('Registered', app.status);
        Assert.isFalse(app.isSubmitted);
        Assert.areEqual('personal', app.currentStep);
        Assert.areEqual('es', app.language);
        Assert.areEqual(LOAN_CODE, app.product.code);
        Assert.areEqual(loanRecord.Min_Term_Months__c.intValue(), app.termMonths);
        Assert.areEqual('Maria', app.applicant.firstName);
        Assert.areEqual('1990-05-15', app.applicant.dateOfBirth);
        Assert.isFalse(app.applicant.personalInfoCompleted);
        Assert.isNull(app.submittedDate);
        Assert.isFalse(app.documents.isEmpty());
        Integer previousSort = -1;
        for (OptimaPortalModels.DocumentDTO doc : app.documents) {
            Assert.isTrue(String.isNotBlank(doc.nameEn));
            Assert.isTrue(String.isNotBlank(doc.nameEs));
            Assert.areEqual('Pending', doc.status);
            Assert.isNull(doc.uploadedDate);
            Assert.isTrue(doc.sortOrder >= previousSort, 'Documents are ordered by Sort_Order__c');
            previousSort = doc.sortOrder;
        }
        Assert.areEqual(
            result.applicationNumber,
            OptimaPortalController.getApplication(token.toUpperCase()).applicationNumber,
            'Token matching is case-insensitive'
        );

        assertGetApplicationFails(null, 'INVALID_LINK');
        assertGetApplicationFails('not-a-token', 'INVALID_LINK');
        assertGetApplicationFails(OptimaTokenService.generateToken(), 'INVALID_LINK');

        // A product removed from the catalogue still renders from the form's own fields.
        ApplicationForm form = formByNumber(result.applicationNumber);
        update new ApplicationForm(Id = form.Id, Product_Code__c = 'Retired_Product');
        OptimaPortalModels.ApplicationDTO fallback = OptimaPortalController.getApplication(token);
        Assert.areEqual('Retired_Product', fallback.product.code);
        Assert.areEqual(form.Product_Name__c, fallback.product.nameEn);

        update new ApplicationForm(Id = form.Id, Access_Token_Expires__c = Datetime.now().addMinutes(-5));
        assertGetApplicationFails(token, 'LINK_EXPIRED');
        Test.stopTest();
    }

    // ------------------------------------------------------------------ personal info

    @IsTest
    static void savePersonalInfoTracksCompletion() {
        register(payload(SAVINGS_CODE, EMAIL));
        String token = OptimaTokenService.lastIssuedToken;

        Test.startTest();
        OptimaPortalModels.ApplicationDTO partial = OptimaPortalController.savePersonalInfo(
            token,
            JSON.serialize(new Map<String, Object>{ 'firstName' => 'Ana', 'gender' => 'Female', 'lastName' => '' })
        );
        Assert.isFalse(partial.applicant.personalInfoCompleted);
        Assert.areEqual('In Progress', partial.status);
        Assert.areEqual('documents', partial.currentStep);
        Assert.areEqual('Ana', partial.applicant.firstName);
        Assert.areEqual('Lopez', partial.applicant.lastName, 'Blank names do not wipe existing values');
        Assert.areEqual('Female', partial.applicant.gender);

        Map<String, Object> full = fullPersonalInfo();
        full.put('email', 'someone.else@example.com');
        OptimaPortalModels.ApplicationDTO complete = OptimaPortalController.savePersonalInfo(token, JSON.serialize(full));
        OptimaPortalModels.ApplicantDTO applicant = complete.applicant;
        Assert.isTrue(applicant.personalInfoCompleted);
        Assert.areEqual(EMAIL, applicant.email, 'Email cannot be changed through the link');
        Assert.areEqual('La_Libertad', applicant.department, 'Picklist labels map to API values');
        Assert.areEqual('01234567-8', applicant.dui);
        Assert.areEqual('+503 7012-3456', applicant.mobilePhone);
        Assert.areEqual('01234567-8', applicant.nit, 'NIT in DUI format');
        Assert.areEqual('Married', applicant.maritalStatus);
        Assert.areEqual('SME - Company', applicant.employmentType);
        Assert.areEqual('Tienda Maria', applicant.employerName);
        Assert.areEqual(1200.50, applicant.monthlyIncome.setScale(2));
        Assert.areEqual(5, applicant.yearsInBusiness);
        Assert.areEqual('1990-05-15', applicant.dateOfBirth);

        Applicant stored = [SELECT Name, FirstName, LastName, Personal_Info_Completed__c FROM Applicant WHERE Email = :EMAIL];
        Assert.areEqual('María José López', stored.FirstName + ' ' + stored.LastName);
        Assert.isTrue(stored.Personal_Info_Completed__c);

        assertSaveFails(token, new Map<String, Object>{ 'dui' => 'abc' }, 'INVALID_DUI');
        assertSaveFails(token, new Map<String, Object>{ 'mobilePhone' => '123' }, 'INVALID_PHONE');
        assertSaveFails(token, new Map<String, Object>{ 'nit' => '0614-150590-10' }, 'INVALID_NIT');

        // A number saved before the El Salvador-only rule is kept when it comes back unchanged (read-only on the form).
        Id applicantId = [SELECT Id FROM Applicant WHERE Email = :EMAIL].Id;
        Database.update(new Applicant(Id = applicantId, Phone = '9555333234'), AccessLevel.SYSTEM_MODE);
        OptimaPortalModels.ApplicationDTO legacy = OptimaPortalController.savePersonalInfo(
            token,
            JSON.serialize(new Map<String, Object>{ 'mobilePhone' => '9555333234' })
        );
        Assert.areEqual('9555333234', legacy.applicant.mobilePhone);
        assertSaveFails(token, new Map<String, Object>{ 'email' => 'bad' }, 'INVALID_EMAIL');
        assertSaveFails(
            token,
            new Map<String, Object>{ 'dateOfBirth' => String.valueOf(Date.today().addYears(-5)) },
            'UNDERAGE'
        );
        assertSaveFails('0000', new Map<String, Object>{ 'firstName' => 'X' }, 'INVALID_LINK');
        try {
            OptimaPortalController.savePersonalInfo(token, '{not json');
            Assert.fail('Expected REQUIRED_FIELDS');
        } catch (AuraHandledException e) {
            Assert.areEqual('REQUIRED_FIELDS', e.getMessage());
        }

        OptimaPortalModels.ApplicationDTO cleared = OptimaPortalController.savePersonalInfo(
            token,
            JSON.serialize(new Map<String, Object>{ 'gender' => 'Not a real value', 'monthlyIncome' => -10 })
        );
        Test.stopTest();

        Assert.isNull(cleared.applicant.gender, 'Unknown picklist values are not stored');
        Assert.isNull(cleared.applicant.monthlyIncome);
        Assert.isFalse(cleared.applicant.personalInfoCompleted);
    }

    // ------------------------------------------------------------------ uploads

    @IsTest
    static void uploadDocumentValidatesAndStoresFiles() {
        OptimaPortalModels.RegistrationResult result = register(payload(LOAN_CODE, EMAIL));
        String token = OptimaTokenService.lastIssuedToken;
        register(payload(SAVINGS_CODE, 'other.person@example.com'));
        String otherToken = OptimaTokenService.lastIssuedToken;

        Test.startTest();
        OptimaPortalModels.ApplicationDTO app = OptimaPortalController.getApplication(token);
        OptimaPortalModels.ApplicationDTO otherApp = OptimaPortalController.getApplication(otherToken);
        OptimaPortalModels.DocumentDTO firstDoc = app.documents[0];
        OptimaPortalModels.DocumentDTO secondDoc = app.documents[1];

        OptimaPortalModels.DocumentDTO pdf = OptimaPortalController.uploadDocument(
            token,
            firstDoc.id,
            'C:\\fakepath\\dui-front.pdf',
            PDF_BASE64,
            'application/pdf'
        );
        Assert.areEqual('Uploaded', pdf.status);
        Assert.areEqual('dui-front.pdf', pdf.fileName);
        Assert.areEqual(firstDoc.code, pdf.code);
        Assert.isNotNull(pdf.uploadedDate);

        // PNG with no content type (derived from the extension) sent as a data URL.
        OptimaPortalModels.DocumentDTO png = OptimaPortalController.uploadDocument(
            token,
            secondDoc.id,
            'photo.PNG',
            'data:image/png;base64,' + PNG_BASE64,
            ''
        );
        Assert.areEqual('Uploaded', png.status);

        assertUploadFails(token, firstDoc.id, 'notes.txt', PDF_BASE64, 'text/plain', 'INVALID_FILE_TYPE');
        assertUploadFails(token, firstDoc.id, 'scan.png', PDF_BASE64, 'application/pdf', 'INVALID_FILE_TYPE');
        assertUploadFails(token, firstDoc.id, 'scan.pdf', PNG_BASE64, 'application/pdf', 'INVALID_FILE_TYPE');
        assertUploadFails(token, firstDoc.id, 'tiny.pdf', 'JVB', 'application/pdf', 'INVALID_FILE_TYPE');
        assertUploadFails(token, firstDoc.id, 'scan.pdf', '', 'application/pdf', 'EMPTY_FILE');
        assertUploadFails(token, otherApp.documents[0].id, 'scan.pdf', PDF_BASE64, 'application/pdf', 'INVALID_LINK');
        assertUploadFails(token, 'not-an-id', 'scan.pdf', PDF_BASE64, 'application/pdf', 'INVALID_LINK');
        assertUploadFails(token, UserInfo.getUserId(), 'scan.pdf', PDF_BASE64, 'application/pdf', 'INVALID_LINK');

        OptimaPortalService.settingsCache = (Optima_Portal_Setting__mdt) JSON.deserialize(
            '{"Max_File_Size_MB__c": 1}',
            Optima_Portal_Setting__mdt.class
        );
        assertUploadFails(token, firstDoc.id, 'big.pdf', 'A'.repeat(1500000), 'application/pdf', 'FILE_TOO_LARGE');
        Test.stopTest();

        DocumentChecklistItem stored = [
            SELECT Status, File_Name__c, Content_Document_Id__c, Uploaded_Date__c
            FROM DocumentChecklistItem
            WHERE Id = :firstDoc.id
        ];
        Assert.areEqual('Pending', stored.Status);
        Assert.isNotNull(stored.Uploaded_Date__c);
        ContentVersion version = [
            SELECT Title, PathOnClient
            FROM ContentVersion
            WHERE ContentDocumentId = :stored.Content_Document_Id__c AND IsLatest = TRUE
        ];
        Assert.areEqual('dui-front', version.Title);
        Assert.areEqual('dui-front.pdf', version.PathOnClient);
        Assert.areEqual('In Progress', formByNumber(result.applicationNumber).Status__c);
    }

    @IsTest
    static void uploadDocumentEnforcesPerDocumentRules() {
        register(payload(LOAN_CODE, EMAIL));
        String token = OptimaTokenService.lastIssuedToken;
        OptimaPortalModels.ApplicationDTO app = OptimaPortalController.getApplication(token);
        Assert.isTrue(app.documents.size() >= 3, 'the loan product needs at least three documents for this test');
        OptimaPortalModels.DocumentDTO photoDoc = app.documents[0];
        OptimaPortalModels.DocumentDTO pdfDoc = app.documents[1];
        OptimaPortalModels.DocumentDTO otherDoc = app.documents[2];
        // Defaults: every format, no own size range, 100 MB in total.
        Assert.areEqual(new List<String>{ 'PDF', 'JPG', 'PNG' }, photoDoc.allowedFormats);
        Assert.isNull(photoDoc.minSizeKb);
        Assert.areEqual((Decimal) 100, photoDoc.totalLimitMb);

        Map<Id, DocumentChecklistItem> items = new Map<Id, DocumentChecklistItem>([
            SELECT Id, Product_Document__c FROM DocumentChecklistItem WHERE Id IN :new List<Id>{ photoDoc.id, pdfDoc.id }
        ]);
        update new List<Product_Document__c>{
            new Product_Document__c(Id = items.get(photoDoc.id).Product_Document__c, Allowed_Formats__c = 'PNG;JPG',
                Min_File_Size_KB__c = 1, Max_File_Size_MB__c = 0.1),
            new Product_Document__c(Id = items.get(pdfDoc.id).Product_Document__c, Allowed_Formats__c = 'PDF',
                Min_File_Size_KB__c = 1)
        };

        Test.startTest();
        app = OptimaPortalController.getApplication(token);
        photoDoc = app.documents[0];
        Assert.areEqual(new List<String>{ 'JPG', 'PNG' }, photoDoc.allowedFormats);
        Assert.areEqual((Decimal) 1, photoDoc.minSizeKb);
        Assert.areEqual(0.1, photoDoc.maxSizeMb);
        Assert.areEqual(0.1, photoDoc.pdfMaxSizeMb);

        assertUploadFails(token, photoDoc.id, 'scan.pdf', PDF_BASE64, 'application/pdf', 'INVALID_FILE_TYPE');
        assertUploadFails(token, pdfDoc.id, 'photo.png', PNG_BASE64, 'image/png', 'INVALID_FILE_TYPE');
        assertUploadFails(token, pdfDoc.id, 'tiny.pdf', PDF_BASE64, 'application/pdf', 'FILE_TOO_SMALL');
        assertUploadFails(token, photoDoc.id, 'big.png', 'iVBORw0K' + 'A'.repeat(200000), 'image/png', 'FILE_TOO_LARGE');

        // Photos are checked against the maximum only (the website re-encodes them).
        OptimaPortalModels.DocumentDTO png = OptimaPortalController.uploadDocument(token, photoDoc.id, 'photo.png', PNG_BASE64, 'image/png');
        Assert.areEqual('Uploaded', png.status);
        Assert.isTrue(png.fileSize > 0);

        // The application already holds 100 MB: nothing more fits.
        update new DocumentChecklistItem(Id = photoDoc.id, File_Size__c = 100 * 1024 * 1024);
        assertUploadFails(token, otherDoc.id, 'more.pdf', PDF_BASE64, 'application/pdf', 'TOTAL_SIZE_EXCEEDED');
        Test.stopTest();

        Assert.areEqual(new List<String>{ 'PDF', 'PNG' }, OptimaPortalService.parseFormats('png;pdf'));
        Assert.areEqual(3, OptimaPortalService.parseFormats(null).size());
    }

    // ------------------------------------------------------------------ submission

    @IsTest
    static void submitApplicationEnforcesChecklist() {
        OptimaPortalModels.RegistrationResult result = register(payload(SAVINGS_CODE, EMAIL));
        String token = OptimaTokenService.lastIssuedToken;

        Test.startTest();
        assertSubmitFails(token, false, 'DECLARATION_REQUIRED');
        assertSubmitFails(token, null, 'DECLARATION_REQUIRED');
        assertSubmitFails(token, true, 'PERSONAL_INFO_INCOMPLETE');

        OptimaPortalController.savePersonalInfo(token, JSON.serialize(fullPersonalInfo()));
        assertSubmitFails(token, true, 'DOCUMENTS_MISSING');

        OptimaPortalModels.ApplicationDTO app = OptimaPortalController.getApplication(token);
        String anyDocumentId;
        for (OptimaPortalModels.DocumentDTO doc : app.documents) {
            anyDocumentId = doc.id;
            if (doc.required) {
                OptimaPortalController.uploadDocument(token, doc.id, doc.code + '.pdf', PDF_BASE64, 'application/pdf');
            }
        }

        OptimaPortalModels.ApplicationDTO submitted = OptimaPortalController.submitApplication(token, true);
        Assert.areEqual('Submitted', submitted.status);
        Assert.isTrue(submitted.isSubmitted);
        Assert.areEqual('review', submitted.currentStep);
        Assert.isNotNull(submitted.submittedDate);

        assertSubmitFails(token, true, 'ALREADY_SUBMITTED');
        assertSaveFails(token, new Map<String, Object>{ 'firstName' => 'Late' }, 'ALREADY_SUBMITTED');
        assertUploadFails(token, anyDocumentId, 'late.pdf', PDF_BASE64, 'application/pdf', 'ALREADY_SUBMITTED');

        OptimaTokenService.lastIssuedToken = null;
        Assert.isTrue(OptimaPortalController.requestResumeLink(EMAIL, result.applicationNumber, 'es', null, null));
        Assert.isNull(OptimaTokenService.lastIssuedToken, 'Submitted applications do not get new links');
        Assert.isTrue(OptimaPortalController.getApplication(token).isSubmitted, 'The link still shows the submitted state');
        Test.stopTest();

        ApplicationForm form = formByNumber(result.applicationNumber);
        Assert.areEqual('Submitted', form.Status__c);
        Assert.isTrue(form.Declaration_Accepted__c);
        Assert.isNotNull(form.Submitted_Date__c);
    }

    // ------------------------------------------------------------------ error mapping

    @IsTest
    static void unexpectedErrorsBecomeGenericError() {
        AuraHandledException generic = OptimaPortalController.toAuraException(new TestException('boom'));
        Assert.areEqual('GENERIC_ERROR', generic.getMessage());
        AuraHandledException known = OptimaPortalController.toAuraException(new OptimaPortalException('INVALID_LINK'));
        Assert.areEqual('INVALID_LINK', known.getMessage());
    }
}