@IsTest
private class OptimaApprovalLetterTest {

    @TestSetup
    static void setup() {
        Product2 product = new Product2(Name = 'Working Capital Loan', Name_ES__c = 'Capital de trabajo',
            ProductCode = 'Loan_Working_Capital_Test', IsActive = true);
        Database.insert(product, AccessLevel.SYSTEM_MODE);
        ApplicationForm app = new ApplicationForm(Status__c = 'Pending Manager Approval', Product_Name__c = 'Working Capital Loan',
            Product__c = product.Id, Product_Code__c = 'Loan_Working_Capital', Product_Type__c = 'Loan', Preferred_Language__c = 'es',
            Requested_Amount__c = 3500, Term_Months__c = 12, Loan_Purpose__c = 'Compra de inventario',
            Submitted_Date__c = Datetime.newInstanceGmt(2026, 10, 20, 18, 0, 0));
        Database.insert(app, AccessLevel.SYSTEM_MODE);
        Applicant a = new Applicant(FirstName = 'María Elena', LastName = 'Hernández', Role = 'Primary Applicant',
            Email = 'maria@example.com', ApplicationFormId = app.Id, DUI_Number__c = '01234567-8', Gender__c = 'Female',
            Address_Line__c = 'Calle El Mirador 123', Municipality__c = 'Santa Tecla', Department__c = 'La_Libertad',
            Employer_Business_Name__c = 'Pupusería La Bendición');
        Database.insert(a, AccessLevel.SYSTEM_MODE);
        Database.update(new ApplicationForm(Id = app.Id, Primary_Applicant__c = a.Id), AccessLevel.SYSTEM_MODE);
    }

    private static ApplicationForm app() {
        return [SELECT Id, Name, Primary_Applicant__c FROM ApplicationForm LIMIT 1];
    }

    private static OptimaApprovalLetterController controllerFor(Id applicationId) {
        PageReference page = Page.OptimaApprovalLetter;
        page.getParameters().put('id', applicationId);
        Test.setCurrentPage(page);
        return new OptimaApprovalLetterController();
    }

    private static Map<String, String> rowsOf(OptimaApprovalLetterController letter) {
        Map<String, String> byLabel = new Map<String, String>();
        for (OptimaApprovalLetterController.Row row : letter.rows) {
            byLabel.put(row.label, row.value);
        }
        return byLabel;
    }

    @IsTest
    static void spanishLetterReadsLikeAFormalLetter() {
        ApplicationForm form = app();
        Database.update(new ApplicationForm(Id = form.Id, Approved_Amount__c = 3000), AccessLevel.SYSTEM_MODE);

        OptimaApprovalLetterController letter = controllerFor(form.Id);

        Assert.isTrue(letter.found);
        Assert.isTrue(letter.spanish);
        Assert.isTrue(letter.isLoan);
        Assert.areEqual('Señora', letter.recipientTitle);
        Assert.areEqual('María Elena Hernández', letter.customerName);
        Assert.areEqual(new List<String>{ 'Calle El Mirador 123', 'Santa Tecla, La Libertad' }, letter.addressLines);
        Assert.areEqual('Estimada señora Hernández:', letter.salutation);
        Assert.areEqual('Ref.: CA-' + form.Name, letter.reference);
        Assert.isTrue(letter.letterDate.startsWith('San Salvador, '), letter.letterDate);
        Assert.isTrue(letter.intro.contains(form.Name) && letter.intro.contains('20 de octubre de 2026'), letter.intro);

        Map<String, String> rows = rowsOf(letter);
        Assert.areEqual('01234567-8', rows.get('DUI'));
        Assert.areEqual('Pupusería La Bendición', rows.get('Negocio'));
        Assert.areEqual('Capital de trabajo', rows.get('Producto'), 'Spanish product name');
        Assert.areEqual('$3,500.00', rows.get('Monto solicitado'), 'Shown because it differs from the approved amount');
        Assert.areEqual('$3,000.00 (tres mil 00/100 dólares)', rows.get('Monto aprobado'));
        Assert.areEqual('12 meses', rows.get('Plazo'));
        Assert.areEqual('24.00 % nominal anual', rows.get('Tasa de interés'), 'Rate from the product policy, as in the email');
        Assert.areEqual('26.82 %', rows.get('Tasa Efectiva Anual (TEA)'));
        Assert.areEqual('Compra de inventario', rows.get('Destino del crédito'));
        List<String> order = new List<String>();
        for (OptimaApprovalLetterController.Row row : letter.rows) {
            order.add(row.label);
        }
        Assert.areEqual(order.indexOf('Plazo') + 1, order.indexOf('Tasa de interés'), 'Rates follow the term');
        Assert.areEqual(order.indexOf('Plazo') + 2, order.indexOf('Tasa Efectiva Anual (TEA)'));

        Assert.areEqual('Firma de contrato y pagaré; fiador.', letter.conditions, 'Conditions from the product policy');
        Assert.isTrue(letter.validity.contains('30 días'), letter.validity);
        Assert.areEqual(5, letter.steps.size(), 'Includes the guarantor step');
        Assert.isTrue(letter.L.get('footerSample').startsWith('Documento de muestra'), 'Sample-document footer');
        Assert.isTrue(letter.L.get('footerContact').contains('2121-0606'), 'Optima contact line');
    }

    @IsTest
    static void englishLetterWithoutGenderUsesTheFullName() {
        ApplicationForm form = app();
        Database.update(new ApplicationForm(Id = form.Id, Preferred_Language__c = 'en'), AccessLevel.SYSTEM_MODE);
        Database.update(new Applicant(Id = form.Primary_Applicant__c, Gender__c = null), AccessLevel.SYSTEM_MODE);

        OptimaApprovalLetterController letter = controllerFor(form.Id);
        Map<String, String> rows = rowsOf(letter);

        Assert.isFalse(letter.spanish);
        Assert.areEqual('', letter.recipientTitle);
        Assert.areEqual('Dear María Elena Hernández,', letter.salutation);
        Assert.areEqual('Working Capital Loan', rows.get('Product'));
        Assert.areEqual('$3,500.00 (three thousand five hundred and 00/100 US dollars)', rows.get('Approved amount'),
            'Requested amount when none was approved');
        Assert.isFalse(rows.containsKey('Requested amount'), 'Not repeated when it equals the approved amount');
        Assert.areEqual('24.00% nominal per year', rows.get('Interest rate'));
        Assert.areEqual('26.82%', rows.get('Effective annual rate (TEA)'));
        Assert.isTrue(letter.L.get('footerSample').startsWith('Sample document'));
        Assert.areEqual('Approval letter ' + form.Name + '.pdf', OptimaApprovalLetterController.fileName(form.Name, 'en'));
    }

    @IsTest
    static void savingsApprovalShowsTheDepositInsteadOfLoanTerms() {
        // A new form: an application can't switch between loan and savings usage types after it is created.
        ApplicationForm savings = new ApplicationForm(Status__c = 'Approved', Product_Name__c = 'Electronic Savings Account',
            Product_Code__c = 'Savings_Electronic', Product_Type__c = 'Savings', Preferred_Language__c = 'es', Initial_Deposit__c = 50);
        Database.insert(savings, AccessLevel.SYSTEM_MODE);

        OptimaApprovalLetterController letter = controllerFor(savings.Id);
        Map<String, String> rows = rowsOf(letter);

        Assert.isFalse(letter.isLoan);
        Assert.areEqual('$50.00', rows.get('Depósito inicial'));
        Assert.isFalse(rows.containsKey('Plazo'));
        Assert.isFalse(rows.containsKey('Tasa de interés'), 'No rates on a savings approval');
        Assert.isNull(letter.conditions);
        Assert.areEqual(3, letter.steps.size());
    }

    @IsTest
    static void loanWithoutTermHasNoRateRows() {
        // Without a term there is no schedule (an unknown product still gets the Default policy's rates).
        ApplicationForm form = app();
        Database.update(new ApplicationForm(Id = form.Id, Term_Months__c = null), AccessLevel.SYSTEM_MODE);

        Map<String, String> rows = rowsOf(controllerFor(form.Id));

        Assert.isFalse(rows.containsKey('Plazo'));
        Assert.isFalse(rows.containsKey('Tasa de interés'));
        Assert.isFalse(rows.containsKey('Tasa Efectiva Anual (TEA)'));
        Assert.isNull(OptimaApprovalLetterController.percent(null, true));
    }

    @IsTest
    static void unknownApplicationShowsNoDetails() {
        Test.setCurrentPage(Page.OptimaApprovalLetter);
        OptimaApprovalLetterController letter = new OptimaApprovalLetterController();
        Assert.isFalse(letter.found);
        Assert.isNotNull(letter.L.get('missing'));
    }

    @IsTest
    static void approvalEmailCarriesTheLetterAndKeepsACopy() {
        ApplicationForm form = app();
        OptimaEmailService.sendResultOverride = true;

        Test.startTest();
        Database.update(new ApplicationForm(Id = form.Id, Status__c = 'Approved', Approved_Amount__c = 3000), AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Assert.areEqual(1, OptimaEmailService.sendAttempts, 'One approval email');
        Assert.areEqual(1, OptimaEmailService.lastAttachments.size(), 'The letter is attached');
        Messaging.EmailFileAttachment attachment = OptimaEmailService.lastAttachments[0];
        Assert.areEqual('Carta de aprobación ' + form.Name + '.pdf', attachment.getFileName());
        Assert.areEqual('application/pdf', attachment.getContentType());

        List<ContentDocumentLink> links = [
            SELECT ContentDocument.Title FROM ContentDocumentLink WHERE LinkedEntityId = :form.Id
        ];
        Assert.areEqual(1, links.size(), 'A copy is saved on the application');
        Assert.areEqual('Carta de aprobación ' + form.Name, links[0].ContentDocument.Title);
    }

    @IsTest
    static void emailWithTheLetterIsShort() {
        ApplicationForm form = new ApplicationForm(Product_Code__c = 'Loan_Working_Capital', Requested_Amount__c = 3500,
            Approved_Amount__c = 3000, Term_Months__c = 12);
        OptimaEmailService.ApprovalTerms terms = OptimaDecisionNotifier.terms(form, 'en');

        String html = OptimaEmailService.buildApprovedWithLetterHtml('Wade', 'AF-0001', 'Working Capital Loan', terms,
            'Approval letter AF-0001.pdf', false);
        for (String expected : new List<String>{ 'Your loan has been approved!', 'Hello Wade, great news: your Working Capital Loan application AF-0001',
                '$3,000.00', '12 months', '$283.68 per month', 'Approval letter AF-0001.pdf', 'Next steps',
                'Your loan officer will contact you.', 'This offer is valid for 30 days.' }) {
            Assert.isTrue(html.contains(expected), 'Short email shows ' + expected);
        }
        for (String detail : new List<String>{ 'Nominal annual rate', 'TEA', 'Total interest', 'Origination fee', '$3,500.00' }) {
            Assert.isFalse(html.contains(detail), 'Left to the letter: ' + detail);
        }

        String text = OptimaEmailService.buildApprovedWithLetterText('Ana', 'AF-0001', 'Capital de trabajo', terms,
            'Carta de aprobación AF-0001.pdf', true);
        for (String expected : new List<String>{ '¡Tu crédito ha sido aprobado!', 'Tu solicitud AF-0001 de Capital de trabajo fue aprobada.',
                'Monto aprobado: $3,000.00', '12 meses · $283.68 al mes', '(Carta de aprobación AF-0001.pdf)',
                '1. Tu asesor de crédito te contactará.', '3. Recibe tus fondos.', 'válida por 30 días' }) {
            Assert.isTrue(text.contains(expected), 'Spanish text shows ' + expected);
        }
    }

    @IsTest
    static void emailWithoutScheduleShowsTheAmountOnly() {
        OptimaEmailService.ApprovalTerms terms = new OptimaEmailService.ApprovalTerms();
        terms.approvedAmount = 1500;
        String text = OptimaEmailService.buildApprovedWithLetterText(null, 'AF-0002', null, terms, null, false);
        Assert.isTrue(text.contains('Hello, great news: your application AF-0002 has been approved.'));
        Assert.isTrue(text.contains('Approved amount: $1,500.00\n\n'), 'No empty term line');
        Assert.isTrue(text.contains('Your approval letter is attached to this email.'));
    }

    @IsTest
    static void rejectionHasNoLetter() {
        ApplicationForm form = app();
        OptimaEmailService.sendResultOverride = true;

        Test.startTest();
        Database.update(new ApplicationForm(Id = form.Id, Status__c = 'Rejected', Rejection_Reason__c = 'Capacidad de pago insuficiente'),
            AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Assert.areEqual(1, OptimaEmailService.sendAttempts, 'One rejection email');
        Assert.isNull(OptimaEmailService.lastAttachments, 'No attachment on a rejection');
        Assert.areEqual(0, [SELECT COUNT() FROM ContentDocumentLink WHERE LinkedEntityId = :form.Id]);
    }

    @IsTest
    static void datesAndAmountsUseElSalvadorFormats() {
        // 18:00 UTC on 22 Oct is noon in San Salvador (UTC-6).
        Datetime moment = Datetime.newInstanceGmt(2026, 10, 22, 18, 0, 0);
        Assert.areEqual('22 de octubre de 2026', OptimaApprovalLetterController.formatDate(moment, true));
        Assert.areEqual('October 22, 2026', OptimaApprovalLetterController.formatDate(moment, false));
        Assert.areEqual('$1,234,567.89', OptimaApprovalLetterController.money(1234567.885));
        Assert.areEqual('$5.00', OptimaApprovalLetterController.money(5));
        Assert.areEqual('', OptimaApprovalLetterController.money(null));
    }

    @IsTest
    static void amountsAreWrittenInWords() {
        Map<Long, String> spanish = new Map<Long, String>{
            0 => 'cero', 1 => 'un', 15 => 'quince', 21 => 'veintiún', 31 => 'treinta y un', 100 => 'cien',
            101 => 'ciento un', 300 => 'trescientos', 1000 => 'mil', 1001 => 'mil un', 3000 => 'tres mil',
            3500 => 'tres mil quinientos', 16250 => 'dieciséis mil doscientos cincuenta', 21000 => 'veintiún mil',
            25000 => 'veinticinco mil', 100000 => 'cien mil', 999999 => 'novecientos noventa y nueve mil novecientos noventa y nueve',
            1250000 => 'un millón doscientos cincuenta mil', 2000000 => 'dos millones'
        };
        for (Long n : spanish.keySet()) {
            Assert.areEqual(spanish.get(n), OptimaApprovalLetterController.spanishWords(n), 'Spanish words for ' + n);
        }
        Map<Long, String> english = new Map<Long, String>{
            0 => 'zero', 15 => 'fifteen', 21 => 'twenty-one', 100 => 'one hundred', 3500 => 'three thousand five hundred',
            21045 => 'twenty-one thousand forty-five', 1250000 => 'one million two hundred fifty thousand'
        };
        for (Long n : english.keySet()) {
            Assert.areEqual(english.get(n), OptimaApprovalLetterController.englishWords(n), 'English words for ' + n);
        }
        Assert.areEqual('tres mil quinientos 50/100 dólares', OptimaApprovalLetterController.amountInWords(3500.5, true));
        Assert.areEqual('three thousand and 00/100 US dollars', OptimaApprovalLetterController.amountInWords(3000, false));
    }
}