@IsTest
private class OptimaDecisionNotifierTest {

    @TestSetup
    static void setup() {
        ApplicationForm app = new ApplicationForm(Status__c = 'Pending Manager Approval', Product_Name__c = 'Capital de Trabajo',
            Product_Code__c = 'Loan_Working_Capital', Preferred_Language__c = 'es', Requested_Amount__c = 3500,
            Term_Months__c = 12, Submitted_Date__c = Datetime.now());
        Database.insert(app, AccessLevel.SYSTEM_MODE);
        Applicant a = new Applicant(FirstName = 'María Elena', LastName = 'Hernández', Role = 'Primary Applicant',
            Email = 'maria@example.com', ApplicationFormId = app.Id);
        Database.insert(a, AccessLevel.SYSTEM_MODE);
        Database.update(new ApplicationForm(Id = app.Id, Primary_Applicant__c = a.Id), AccessLevel.SYSTEM_MODE);
    }

    private static ApplicationForm app() {
        return [SELECT Id, Name FROM ApplicationForm LIMIT 1];
    }

    @IsTest
    static void approvalEmailsTheApplicant() {
        OptimaEmailService.sendResultOverride = true;
        Test.startTest();
        Database.update(new ApplicationForm(Id = app().Id, Status__c = 'Approved', Approved_Amount__c = 3000), AccessLevel.SYSTEM_MODE);
        Test.stopTest();
        Assert.areEqual(1, OptimaEmailService.sendAttempts, 'One approval email');
        Assert.areEqual(1, [SELECT COUNT() FROM EmailMessage WHERE RelatedToId = :app().Id AND Status = '3'],
            'The approval email is on the application timeline');
    }

    @IsTest
    static void rejectionEmailsTheApplicant() {
        OptimaEmailService.sendResultOverride = true;
        Test.startTest();
        Database.update(new ApplicationForm(Id = app().Id, Status__c = 'Rejected', Rejection_Reason__c = 'Capacidad de pago insuficiente'),
            AccessLevel.SYSTEM_MODE);
        Test.stopTest();
        Assert.areEqual(1, OptimaEmailService.sendAttempts, 'One rejection email');
        Assert.areEqual(1, [SELECT COUNT() FROM EmailMessage WHERE RelatedToId = :app().Id AND Status = '3'],
            'The rejection email is on the application timeline');
    }

    @IsTest
    static void nothingIsSentForOtherStatuses() {
        OptimaEmailService.sendResultOverride = true;
        Assert.areEqual(0, OptimaDecisionNotifier.send(new Set<Id>{ app().Id }), 'Still pending');
    }

    @IsTest
    static void approvalTermsMatchMariasLetter() {
        ApplicationForm form = new ApplicationForm(Product_Code__c = 'Loan_Working_Capital', Requested_Amount__c = 3500,
            Approved_Amount__c = 3000, Term_Months__c = 12);
        OptimaEmailService.ApprovalTerms terms = OptimaDecisionNotifier.terms(form, 'es');
        Assert.areEqual(283.68, terms.schedule.installment);
        Assert.areEqual(30, terms.validityDays);

        String html = OptimaEmailService.buildApprovalHtml('María Elena', 'AF-0001', 'Capital de Trabajo', terms, true);
        for (String expected : new List<String>{ '$3,500.00', '$3,000.00', '$283.68', '$283.66', '24.00%', '26.82%',
                '$404.14', '$3,404.14', '$60.00', '$2,940.00', '30 d', 'PoC' }) {
            Assert.isTrue(html.contains(expected), 'Approval letter shows ' + expected);
        }
    }

    @IsTest
    static void approvalWithoutPolicyRateStillListsAmountAndTerm() {
        OptimaEmailService.ApprovalTerms terms = new OptimaEmailService.ApprovalTerms();
        terms.approvedAmount = 1500;
        terms.termMonths = 6;
        String html = OptimaEmailService.buildApprovalHtml(null, 'AF-0002', null, terms, false);
        Assert.isTrue(html.contains('$1,500.00'));
        Assert.isTrue(html.contains('6 months'));
        Assert.isTrue(html.contains('30 days'), 'Default validity');
    }

    @IsTest
    static void rejectionKeepsTheReasonInternal() {
        String html = OptimaEmailService.buildRejectionHtml('Roberto', 'AF-0003', 'Capital de Trabajo', true);
        Assert.isTrue(html.contains('no podemos aprobarla'));
        Assert.isFalse(html.contains('Capacidad'), 'No internal reason in the email');
    }

    @IsTest
    static void moneyIsFormattedInUsd() {
        Assert.areEqual('$1,234,567.89', OptimaEmailService.money(1234567.885));
        Assert.areEqual('$0.50', OptimaEmailService.money(0.5));
        Assert.areEqual('', OptimaEmailService.money(null));
    }
}