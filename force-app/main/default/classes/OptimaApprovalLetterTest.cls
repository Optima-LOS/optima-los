@IsTest
private class OptimaApprovalLetterTest {

    @TestSetup
    static void setup() {
        Product2 product = new Product2(Name = 'Working Capital Loan', Name_ES__c = 'Capital de trabajo',
            ProductCode = 'Loan_Working_Capital_Test', IsActive = true);
        Database.insert(product, AccessLevel.SYSTEM_MODE);
        ApplicationForm app = new ApplicationForm(Status__c = 'Pending Manager Approval', Product_Name__c = 'Working Capital Loan',
            Product__c = product.Id, Product_Code__c = 'Loan_Working_Capital', Preferred_Language__c = 'es',
            Requested_Amount__c = 3500, Term_Months__c = 12, Submitted_Date__c = Datetime.now());
        Database.insert(app, AccessLevel.SYSTEM_MODE);
        Applicant a = new Applicant(FirstName = 'María Elena', LastName = 'Hernández', Role = 'Primary Applicant',
            Email = 'maria@example.com', ApplicationFormId = app.Id);
        Database.insert(a, AccessLevel.SYSTEM_MODE);
        Database.update(new ApplicationForm(Id = app.Id, Primary_Applicant__c = a.Id), AccessLevel.SYSTEM_MODE);
    }

    private static ApplicationForm app() {
        return [SELECT Id, Name FROM ApplicationForm LIMIT 1];
    }

    private static OptimaApprovalLetterController controllerFor(Id applicationId) {
        PageReference page = Page.OptimaApprovalLetter;
        page.getParameters().put('id', applicationId);
        Test.setCurrentPage(page);
        return new OptimaApprovalLetterController();
    }

    @IsTest
    static void spanishLetterShowsTheFourDetails() {
        ApplicationForm form = app();
        Database.update(new ApplicationForm(Id = form.Id, Approved_Amount__c = 3000), AccessLevel.SYSTEM_MODE);

        OptimaApprovalLetterController letter = controllerFor(form.Id);

        Assert.isTrue(letter.found);
        Assert.isTrue(letter.spanish);
        Assert.areEqual('María Elena Hernández', letter.customerName);
        Assert.areEqual(form.Name, letter.applicationNumber);
        Assert.areEqual('Capital de trabajo', letter.productName, 'Spanish product name');
        Assert.areEqual('$3,000.00', letter.approvedAmount, 'Approved amount, not the requested one');
        Assert.isTrue(letter.letterDate.startsWith('San Salvador, '), letter.letterDate);
        Assert.areEqual('Carta de aprobación de crédito', letter.L.get('title'));
        Assert.isTrue(letter.L.get('footer').startsWith('Documento de muestra'), 'Sample-document footer');
    }

    @IsTest
    static void englishLetterFallsBackToTheRequestedAmount() {
        ApplicationForm form = app();
        Database.update(new ApplicationForm(Id = form.Id, Preferred_Language__c = 'en'), AccessLevel.SYSTEM_MODE);

        OptimaApprovalLetterController letter = controllerFor(form.Id);

        Assert.isFalse(letter.spanish);
        Assert.areEqual('Working Capital Loan', letter.productName);
        Assert.areEqual('$3,500.00', letter.approvedAmount);
        Assert.isTrue(letter.L.get('footer').startsWith('Sample document'));
        Assert.areEqual('Approval letter ' + form.Name + '.pdf', OptimaApprovalLetterController.fileName(form.Name, 'en'));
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
        Assert.areEqual('San Salvador, 22 de octubre de 2026', OptimaApprovalLetterController.formatDate(moment, true));
        Assert.areEqual('San Salvador, October 22, 2026', OptimaApprovalLetterController.formatDate(moment, false));
        Assert.areEqual('$1,234,567.89', OptimaApprovalLetterController.money(1234567.885));
        Assert.areEqual('$5.00', OptimaApprovalLetterController.money(5));
        Assert.areEqual('$999.50', OptimaApprovalLetterController.money(999.5));
        Assert.areEqual('', OptimaApprovalLetterController.money(null));
    }
}