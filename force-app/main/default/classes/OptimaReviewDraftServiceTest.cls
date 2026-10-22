@IsTest
private class OptimaReviewDraftServiceTest {

    @TestSetup
    static void setup() {
        ApplicationForm app = new ApplicationForm(Status__c = 'Under Review', Product_Name__c = 'Capital de Trabajo',
            Requested_Amount__c = 3500, Term_Months__c = 12, Credit_Grade__c = 'B', Credit_Category__c = 'A1',
            Repayment_Capacity__c = 48.9, Credit_Grade_Outcome__c = 'Eligible', Submitted_Date__c = Datetime.now());
        Database.insert(app, AccessLevel.SYSTEM_MODE);
        Applicant a = new Applicant(FirstName = 'María', LastName = 'Hernández', Role = 'Primary Applicant',
            Email = 'maria@example.com', DUI_Number__c = '00000001-1', Monthly_Income__c = 2800, ApplicationFormId = app.Id);
        Database.insert(a, AccessLevel.SYSTEM_MODE);
        Database.update(new ApplicationForm(Id = app.Id, Primary_Applicant__c = a.Id), AccessLevel.SYSTEM_MODE);
        Database.insert(new List<DocumentChecklistItem>{
            new DocumentChecklistItem(Name = 'ID front', ParentRecordId = app.Id, IsRequired = true, Status = 'Accepted'),
            new DocumentChecklistItem(Name = 'Proof of income', ParentRecordId = app.Id, IsRequired = true, Status = 'Rejected')
        }, AccessLevel.SYSTEM_MODE);
    }

    private static Id appId() {
        return [SELECT Id FROM ApplicationForm LIMIT 1].Id;
    }

    @IsTest
    static void usesTheModelDraftWhenAvailable() {
        OptimaCopilotService.fakeModelResponse = '"Recommend approval. Grade B, capacity 48.9%."';
        OptimaReviewDraftService.Draft d = OptimaReviewDraftService.draftComment(appId(), OptimaReviewDraftService.SUBMIT, null);
        Assert.isTrue(d.aiGenerated);
        Assert.areEqual('Recommend approval. Grade B, capacity 48.9%.', d.text, 'Surrounding quotes removed');
    }

    @IsTest
    static void fallsBackToTheTemplateWithoutTheModel() {
        OptimaCopilotService.fakeModelResponse = null;
        OptimaReviewDraftService.Draft d = OptimaReviewDraftService.draftComment(appId(), OptimaReviewDraftService.APPROVE, 3000);
        Assert.isFalse(d.aiGenerated);
        Assert.isTrue(String.isNotBlank(d.text));
    }

    @IsTest
    static void templateStatesTheFacts() {
        String submit = OptimaReviewDraftService.template(
            OptimaReviewDraftService.facts(appId(), null), OptimaReviewDraftService.SUBMIT, false);
        Assert.isTrue(submit.startsWith('Recommend approval'), submit);
        Assert.isTrue(submit.contains('Grade B (A1)'), submit);
        Assert.isTrue(submit.contains('1 of 2'), 'One of two required documents verified: ' + submit);

        String approve = OptimaReviewDraftService.template(
            OptimaReviewDraftService.facts(appId(), 3000), OptimaReviewDraftService.APPROVE, true);
        Assert.isTrue(approve.startsWith('Aprobado por'), approve);
    }

    @IsTest
    static void promptCarriesFactsButNoPersonalData() {
        String prompt = OptimaReviewDraftService.prompt(
            OptimaReviewDraftService.facts(appId(), null), OptimaReviewDraftService.SUBMIT, false);
        Assert.isTrue(prompt.contains('Credit grade: B'));
        Assert.isTrue(prompt.contains('1 of 2'));
        Assert.isTrue(prompt.contains('(1 rejected)'));
        for (String secret : new List<String>{ '00000001-1', 'maria@example.com', 'Hernández' }) {
            Assert.isFalse(prompt.contains(secret), 'No personal data sent to the model: ' + secret);
        }
    }

    @IsTest
    static void officerDraftIgnoresAnEarlierInformationRequest() {
        Id id = appId();
        Database.update(new ApplicationForm(Id = id, Officer_Comments__c = 'Please send us proof of your address'), AccessLevel.SYSTEM_MODE);
        String officer = OptimaReviewDraftService.prompt(OptimaReviewDraftService.facts(id, null), OptimaReviewDraftService.SUBMIT, false);
        Assert.isFalse(officer.contains('proof of your address'), 'Old request is not sent with the officer draft');
        String manager = OptimaReviewDraftService.prompt(OptimaReviewDraftService.facts(id, 3000), OptimaReviewDraftService.APPROVE, false);
        Assert.isTrue(manager.contains('Loan Officer comment'), 'The manager still sees the officer comment');
    }

    @IsTest
    static void informationRequestUsesTheModelDraft() {
        OptimaCopilotService.fakeModelResponse = 'Necesitamos algunos documentos:\n• Comprobante de domicilio';
        OptimaReviewDraftService.Draft d = OptimaReviewDraftService.draftInformationRequest(
            appId(), new List<String>{ 'Proof of address (not uploaded yet)' });
        Assert.isTrue(d.aiGenerated);
        Assert.isTrue(d.text.contains('Comprobante de domicilio'));
    }

    @IsTest
    static void informationRequestFallsBackToTheList() {
        OptimaCopilotService.fakeModelResponse = null;
        OptimaReviewDraftService.Draft d = OptimaReviewDraftService.draftInformationRequest(
            appId(), new List<String>{ 'Proof of income: Blurry (please upload again)', 'Proof of address (not uploaded yet)' });
        Assert.isFalse(d.aiGenerated);
        Assert.isTrue(d.text.contains('• Proof of income: Blurry (please upload again)'), d.text);
        Assert.isTrue(d.text.contains('• Proof of address (not uploaded yet)'), d.text);

        Assert.areEqual('', OptimaReviewDraftService.draftInformationRequest(appId(), new List<String>()).text, 'Nothing to ask');
    }

    @IsTest
    static void rejectionReasonComesFromTheFacts() {
        OptimaCopilotService.fakeModelResponse = null;
        Id id = appId();
        // Setup: grade B, capacity 48.9%, one rejected document.
        OptimaReviewDraftService.Draft d = OptimaReviewDraftService.draftComment(id, OptimaReviewDraftService.REJECT, null);
        Assert.isFalse(d.aiGenerated);
        Assert.isTrue(d.text.contains('1 rejected document') || d.text.contains('1 documento'), d.text);

        Database.update(new ApplicationForm(Id = id, Credit_Grade__c = 'D', Repayment_Capacity__c = 66.1), AccessLevel.SYSTEM_MODE);
        String reason = OptimaReviewDraftService.template(
            OptimaReviewDraftService.facts(id, null), OptimaReviewDraftService.REJECT, false);
        Assert.isTrue(reason.startsWith('Rejected:'), reason);
        Assert.isTrue(reason.contains('66.1% above the 50% limit'), reason);
        Assert.isTrue(reason.contains('credit grade D'), reason);
    }

    @IsTest
    static void rejectionIncludesDocumentsRejectedButNotSaved() {
        OptimaCopilotService.fakeModelResponse = null;
        OptimaReviewDraftService.Draft d = OptimaReviewDraftService.draftRejectionReason(
            appId(), new List<String>{ 'Business evidence: Wrong document uploaded' });
        Assert.isTrue(d.text.contains('Business evidence: Wrong document uploaded'), d.text);
    }

    @IsTest
    static void rejectionPromptNeverInventsAReason() {
        String prompt = OptimaReviewDraftService.prompt(
            OptimaReviewDraftService.facts(appId(), null), OptimaReviewDraftService.REJECT, false);
        Assert.isTrue(prompt.contains('The application facts show no risk'), 'Model told what to write when nothing is wrong');
    }

    @IsTest
    static void moreInformationListsWhatIsOutstanding() {
        OptimaCopilotService.fakeModelResponse = null;
        OptimaReviewDraftService.Draft d = OptimaReviewDraftService.draftComment(appId(), OptimaReviewDraftService.MORE_INFO, null);
        Assert.isFalse(d.aiGenerated);
        Assert.isTrue(d.text.contains('Proof of income') && d.text.contains('please upload again'), d.text);
        Assert.isFalse(d.text.contains('ID front'), 'Verified documents are not asked for again');
    }

    @IsTest
    static void onlySubmitAndApproveAreDrafted() {
        try {
            OptimaReviewDraftService.draftComment(appId(), 'Submitted', null);
            Assert.fail('Expected an error');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e);
        }
    }
}
