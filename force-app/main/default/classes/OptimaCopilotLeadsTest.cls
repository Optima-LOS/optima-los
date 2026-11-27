@IsTest
private class OptimaCopilotLeadsTest {

    private static final String OFFICER_EMAIL = 'leads.officer@example.com';

    @TestSetup
    static void setup() {
        OptimaTestDataFactory.createCatalog();
        System.runAs(new User(Id = UserInfo.getUserId())) {
            User officer = new User(
                Alias = 'ldoffice', Email = OFFICER_EMAIL, EmailEncodingKey = 'UTF-8', FirstName = 'Test', LastName = 'Officer',
                LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/El_Salvador',
                ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1].Id,
                UserName = 'optima.ldoffice.' + Datetime.now().getTime() + '@example.com'
            );
            insert officer;
            OptimaTestDataFactory.grantLendingLicenses(new Set<Id>{ officer.Id });
            insert new PermissionSetAssignment(AssigneeId = officer.Id,
                PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'Optima_Loan_Officer'].Id);
        }
    }

    private static User officer() {
        return [SELECT Id FROM User WHERE Email = :OFFICER_EMAIL LIMIT 1];
    }

    private static OptimaCopilotService.Reply send(String name, Map<String, Object> lead, String language) {
        return OptimaCopilotService.decide(new Map<String, Object>{
            'kind' => 'decide', 'slackUser' => 'U1', 'userId' => officer().Id, 'channel' => 'D1', 'thread' => null,
            'intent' => new Map<String, Object>{ 'intent' => name, 'language' => language, 'lead' => lead }
        });
    }

    private static String ask(String name, Map<String, Object> lead) {
        return send(name, lead, 'en').text;
    }

    private static Integer drafts() {
        return [SELECT COUNT() FROM Optima_Copilot_Pending__c WHERE Action__c = :OptimaCopilotLeads.ACTION WITH SYSTEM_MODE];
    }

    @IsTest
    static void asksForWhatIsMissingThenCreatesTheLeadLikeTheWebsite() {
        String first = ask('create_lead', new Map<String, Object>{ 'firstName' => 'María López', 'product' => 'Working Capital Loan' });
        Assert.isTrue(first.contains('Got it: *María López, Working Capital Loan*'), first);
        Assert.isTrue(first.contains('*email* and *mobile number*'), first);
        Assert.areEqual(1, drafts(), 'Draft kept between messages');

        String second = ask('lead_update', new Map<String, Object>{ 'email' => 'Maria.Lopez@Example.com', 'mobile' => '7000 1234' });
        Assert.isTrue(second.contains('How much does María want to borrow'), second);

        String third = ask('lead_update', new Map<String, Object>{ 'amount' => '3,000', 'term' => 12 });
        Assert.isTrue(third.contains('New lead, please check'), third);
        Assert.isTrue(third.contains('maria.lopez@example.com'), third);
        Assert.isTrue(third.contains('+503 7000-1234'), third);
        Assert.isTrue(third.contains('over 12 months'), third);
        Assert.isTrue(third.contains('privacy notice'), third);
        Assert.areEqual(0, [SELECT COUNT() FROM Lead], 'Nothing is written before the officer confirms');

        Test.startTest();
        String done = ask('confirm', null);
        Test.stopTest();

        Assert.isTrue(done.contains(':white_check_mark: Lead and application *AF-'), done);
        Lead lead = [SELECT LeadSource, OwnerId, FirstName, LastName, MobilePhone FROM Lead WHERE Email = 'maria.lopez@example.com' WITH SYSTEM_MODE];
        Assert.areEqual('Slack', lead.LeadSource);
        Assert.areEqual(officer().Id, lead.OwnerId);
        Assert.areEqual('María', lead.FirstName);
        Assert.areEqual('López', lead.LastName);
        Assert.areEqual('+503 7000-1234', lead.MobilePhone);
        ApplicationForm form = [
            SELECT Channel__c, OwnerId, Status__c, Requested_Amount__c, Term_Months__c, Product_Code__c, Primary_Applicant__c
            FROM ApplicationForm WHERE Lead__c = :lead.Id WITH SYSTEM_MODE
        ];
        Assert.areEqual('Slack', form.Channel__c);
        Assert.areEqual(officer().Id, form.OwnerId);
        Assert.areEqual('Registered', form.Status__c, 'Same start as a website registration');
        Assert.areEqual(3000, form.Requested_Amount__c);
        Assert.areEqual(12, form.Term_Months__c);
        Assert.areEqual(OptimaTestDataFactory.LOAN_CODE, form.Product_Code__c);
        Assert.isNotNull(form.Primary_Applicant__c);
        Assert.isTrue([SELECT COUNT() FROM DocumentChecklistItem WHERE ParentRecordId = :form.Id WITH SYSTEM_MODE] > 0, 'Document checklist created');
        Assert.areEqual(0, drafts(), 'Draft removed once created');
    }

    @IsTest
    static void checksEachDetailAndAsksAgain() {
        String first = ask('create_lead', new Map<String, Object>{
            'firstName' => 'Juan', 'lastName' => 'Perez', 'email' => 'not-an-email', 'mobile' => '12345', 'product' => 'Pizza loan'
        });
        Assert.isTrue(first.contains('doesn\'t look like a valid email'), first);
        Assert.isTrue(first.contains('isn\'t a Salvadoran phone number'), first);
        Assert.isTrue(first.contains('I don\'t know the product *Pizza loan*'), first);
        Assert.isTrue(first.contains('Working Capital Loan'), 'Lists the products: ' + first);

        // Spanish product name; an amount under the product minimum.
        String second = ask('lead_update', new Map<String, Object>{
            'email' => 'juan@example.com', 'mobile' => '+503 7123 4567', 'product' => 'capital de trabajo', 'amount' => 100, 'term' => 12
        });
        Assert.isTrue(second.contains('Working Capital Loan lends'), second);
        Assert.isTrue(second.contains('How much does Juan want to borrow'), second);

        String third = ask('lead_update', new Map<String, Object>{ 'amount' => 5000 });
        Assert.isTrue(third.contains('Over how many months?'), third);

        String fourth = ask('lead_update', new Map<String, Object>{ 'term' => 200 });
        Assert.isTrue(fourth.contains('runs 12 to 84 months'), fourth);

        String fifth = ask('confirm', null);
        Assert.isTrue(fifth.contains('Over how many months?'), '"yes" still asks what is missing: ' + fifth);

        String sixth = ask('lead_update', new Map<String, Object>{ 'term' => 24 });
        Assert.isTrue(sixth.contains('over 24 months'), sixth);
    }

    @IsTest
    static void skipCancelAndOtherQuestionsKeepTheDraft() {
        String first = ask('create_lead', new Map<String, Object>{
            'firstName' => 'Ana', 'lastName' => 'Diaz', 'email' => 'ana@example.com', 'mobile' => '7111-2222', 'product' => 'Seasonal Loan'
        });
        Assert.isTrue(first.contains('How much does Ana want to borrow'), first);

        String help = ask('help', null);
        Assert.isTrue(help.contains('Optima Loan Agent'), help);
        Assert.isTrue(help.contains('still creating a lead for Ana Diaz'), help);
        Assert.areEqual(1, drafts());

        String skipped = ask('skip', null);
        Assert.isTrue(skipped.contains('not given yet'), skipped);

        String cancelled = ask('cancel', null);
        Assert.isTrue(cancelled.contains('No lead was created'), cancelled);
        Assert.areEqual(0, drafts());
        Assert.areEqual(0, [SELECT COUNT() FROM Lead]);
        Assert.isTrue(ask('confirm', null).contains('nothing waiting'));
    }

    @IsTest
    static void anExistingCustomerGetsANewApplicationInsteadOfALead() {
        Account customer = new Account(
            RecordTypeId = [SELECT Id FROM RecordType WHERE SobjectType = 'Account' AND IsPersonType = TRUE AND IsActive = TRUE LIMIT 1].Id,
            FirstName = 'Rosa', LastName = 'Lopez', PersonEmail = 'rosa@example.com', PersonMobilePhone = '+503 7012-3456'
        );
        insert customer;

        String summary = ask('create_lead', new Map<String, Object>{
            'firstName' => 'Rosa', 'lastName' => 'Lopez', 'email' => 'rosa@example.com', 'mobile' => '70123456',
            'product' => 'Electronic Savings Account'
        });
        Assert.isTrue(summary.contains('already belongs to an Optima customer'), summary);

        Test.startTest();
        String done = ask('confirm', null);
        Test.stopTest();

        Assert.isTrue(done.contains('New application *AF-'), done);
        ApplicationForm form = [SELECT Channel__c, OwnerId, Lead__c FROM ApplicationForm WHERE AccountId = :customer.Id WITH SYSTEM_MODE];
        Assert.areEqual('Slack', form.Channel__c);
        Assert.areEqual(officer().Id, form.OwnerId);
        Assert.isNull(form.Lead__c);
        Assert.areEqual(0, [SELECT COUNT() FROM Lead], 'No lead for an existing customer');
    }

    @IsTest
    static void keepsTheOfficersLanguage() {
        OptimaCopilotService.Reply start = send('create_lead', new Map<String, Object>{ 'firstName' => 'Luis', 'lastName' => 'Rivas' }, 'es');
        Assert.areEqual('es', start.language);
        // Only data (no sentence, so no language): the conversation stays in Spanish.
        OptimaCopilotService.Reply next = send('lead_update', new Map<String, Object>{ 'email' => 'luis@example.com' }, null);
        Assert.areEqual('es', next.language);
        // An English sentence: the replies follow the officer into English.
        OptimaCopilotService.Reply english = send('lead_update', new Map<String, Object>{ 'mobile' => '7000 1234' }, 'en');
        Assert.areEqual('en', english.language);
        // An English start with a Spanish name stays English.
        OptimaCopilotService.Reply restart = send('create_lead', new Map<String, Object>{ 'firstName' => 'María López' }, 'en');
        Assert.areEqual('en', restart.language);
    }

    @IsTest
    static void theModelSeesTheDraft() {
        String draft = '{"firstName":"Maria"}';
        Assert.isTrue(OptimaCopilotService.classifyPrompt('maria@example.com', draft).contains('middle of creating a lead'));
        Assert.isTrue(OptimaCopilotService.classifyPrompt('hi', null).contains('Working Capital Loan'), 'Products listed for the model');
        Assert.isFalse(OptimaCopilotService.classifyPrompt('hi', null).contains('middle of creating a lead'));

        OptimaCopilotService.fakeModelResponse = '{"intent":"lead_update","lead":{"email":"maria@example.com"},"language":"en"}';
        Assert.areEqual('lead_update', OptimaCopilotService.understand('maria@example.com', draft).get('intent'));
        Assert.areEqual('skip', OptimaCopilotService.understand('skip', draft).get('intent'));

        // The model says Spanish because of the name; the sentence is English.
        OptimaCopilotService.fakeModelResponse = '{"intent":"create_lead","lead":{"firstName":"Carlos Martínez"},"language":"es"}';
        Assert.areEqual('en', OptimaCopilotService.understand('Create a new lead for Carlos Martínez. His email is '
            + 'carlos.martinez@example.com and he wants a working capital loan over 24 months.', null).get('language'));
        Assert.areEqual('es', OptimaCopilotService.understand('Crea un nuevo cliente potencial para Ana Gómez, quiere un '
            + 'crédito de temporada a 6 meses', null).get('language'));
        // Only data while creating a lead: no language, so the conversation keeps its own.
        OptimaCopilotService.fakeModelResponse = '{"intent":"lead_update","lead":{"mobile":"71234567"},"language":"en"}';
        Assert.isNull(OptimaCopilotService.understand('carlos@example.com, 7123 4567', draft).get('language'));
        Assert.isNull(OptimaCopilotService.sentenceLanguage('status AF-12 es'), 'One word each way is unclear');
        Assert.areEqual('skip', OptimaCopilotService.understand('omitir', draft).get('intent'));
    }

    @IsTest
    static void explainsRegistrationErrors() {
        for (String code : new List<String>{ 'INVALID_EMAIL', 'INVALID_PHONE', 'INVALID_PRODUCT', 'AMOUNT_OUT_OF_RANGE',
                'TERM_OUT_OF_RANGE', 'REQUEST_INCOMPLETE', 'UNDERAGE', 'SOMETHING_ELSE' }) {
            Assert.isTrue(OptimaCopilotLeads.problemText(code).startsWith(':warning:'), code);
        }
        Assert.isNull(OptimaCopilotLeads.matchProduct('loan'), 'A word every product shares matches none');
        Assert.isNull(OptimaCopilotLeads.matchProduct(' '));
    }
}
