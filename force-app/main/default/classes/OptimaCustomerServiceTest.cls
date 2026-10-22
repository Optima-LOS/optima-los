@IsTest
private class OptimaCustomerServiceTest {

    private static final String EMAIL = 'rosa.lopez@example.com';

    @TestSetup
    static void setup() {
        Lead lead = new Lead(FirstName = 'Rosa', LastName = 'Lopez', Email = EMAIL, Company = 'Pupuseria Rosa',
            Status = 'New', LeadSource = 'Web');
        Database.insert(lead, AccessLevel.SYSTEM_MODE);
        ApplicationForm form = new ApplicationForm(Status__c = 'Registered', Product_Name__c = 'Working Capital Loan',
            Requested_Amount__c = 3000, Lead__c = lead.Id);
        Database.insert(form, AccessLevel.SYSTEM_MODE);
        OptimaTestDataFactory.addPrimaryApplicants(new List<ApplicationForm>{ form }, new Applicant(
            FirstName = 'Rosa', LastName = 'Lopez', Email = EMAIL, Phone = '+50370000000',
            BirthDate = Date.newInstance(1990, 5, 1), Address_Line__c = 'Calle 1', Municipality__c = 'Santa Tecla',
            Employer_Business_Name__c = 'Pupuseria Rosa', Occupation__c = 'Cook', Monthly_Income__c = 900, Years_In_Business__c = 4,
            DUI_Number__c = '01234567-8'));
    }

    private static ApplicationForm app() {
        return [SELECT Id, Name, Status__c, AccountId, OpportunityId, Lead__c, Lead__r.Status, Lead__r.IsConverted
                FROM ApplicationForm WHERE Product_Name__c = 'Working Capital Loan' WITH SYSTEM_MODE LIMIT 1];
    }

    private static void setStatus(Id appId, String status) {
        Database.update(new ApplicationForm(Id = appId, Status__c = status), AccessLevel.SYSTEM_MODE);
    }

    private static Opportunity opp(Id oppId) {
        return [SELECT Name, StageName, Amount, OwnerId, AccountId, Description, IsWon, IsClosed FROM Opportunity WHERE Id = :oppId];
    }

    @IsTest
    static void leadStatusFollowsTheApplicationUntilSubmission() {
        Id appId = app().Id;
        setStatus(appId, 'In Progress');
        Assert.areEqual('Contacted', app().Lead__r.Status);
        Database.update(new Lead(Id = app().Lead__c, Status = 'Nurturing'), AccessLevel.SYSTEM_MODE);
        setStatus(appId, 'Registered');
        Assert.areEqual('Nurturing', app().Lead__r.Status, 'a status set by hand is kept');
    }

    @IsTest
    static void submissionCreatesAPersonAccountAndOpportunity() {
        Id appId = app().Id;
        setStatus(appId, 'Submitted');
        Assert.areEqual(new List<Id>{ appId }, OptimaCustomerService.lastRequested, 'relayed to an internal user');
        // What the subscriber (integration user) does with the event.
        OptimaCustomerService.handleRequests(new List<Optima_Customer_Request__e>{ new Optima_Customer_Request__e(Application_Id__c = appId) });

        ApplicationForm a = app();
        Assert.isTrue(a.Lead__r.IsConverted, 'lead converted on submission: ' + OptimaCustomerService.lastError);
        Account customer = [SELECT Name, IsPersonAccount, PersonEmail, PersonMailingCity, PersonMailingCountry, Business_Name__c,
                Monthly_Income__c, Years_In_Business__c, PersonTitle, DUI_Number__c FROM Account WHERE Id = :a.AccountId];
        Assert.areEqual('01234567-8', customer.DUI_Number__c, 'the ID number identifies the customer next time');
        Assert.isTrue(customer.IsPersonAccount, 'a person, not a business');
        Assert.areEqual('Rosa Lopez', customer.Name, 'named after the person, not the company');
        Assert.areEqual('Pupuseria Rosa', customer.Business_Name__c);
        Assert.areEqual('Santa Tecla', customer.PersonMailingCity);
        Assert.areEqual('El Salvador', customer.PersonMailingCountry);
        Assert.areEqual(900, customer.Monthly_Income__c);
        Assert.areEqual('Cook', customer.PersonTitle);

        Opportunity o = opp(a.OpportunityId);
        Assert.areEqual(OptimaCustomerService.STAGE_SUBMITTED, o.StageName);
        Assert.areEqual(3000, o.Amount);
        Assert.areEqual(a.AccountId, o.AccountId);
        Assert.isTrue(o.Name.startsWith('Rosa Lopez – Working Capital Loan'), o.Name);
        Assert.areEqual(a.AccountId, [SELECT AccountId FROM Applicant WHERE ApplicationFormId = :appId].AccountId);
    }

    @IsTest
    static void opportunityFollowsStatusOwnerAndDecision() {
        Id appId = app().Id;
        OptimaCustomerService.ensureCustomer(appId);
        ApplicationForm a = app();

        setStatus(appId, 'Under Review');
        Assert.areEqual(OptimaCustomerService.STAGE_REVIEW, opp(a.OpportunityId).StageName);
        setStatus(appId, 'Pending Manager Approval');
        Assert.areEqual(OptimaCustomerService.STAGE_APPROVAL, opp(a.OpportunityId).StageName);

        Database.update(new ApplicationForm(Id = appId, Status__c = 'Approved', Approved_Amount__c = 2500), AccessLevel.SYSTEM_MODE);
        Opportunity won = opp(a.OpportunityId);
        Assert.isTrue(won.IsWon);
        Assert.areEqual(2500, won.Amount, 'approved amount');
        Assert.areEqual(a.AccountId, OptimaCustomerService.ensureCustomer(appId), 'idempotent');
        Assert.areEqual(1, [SELECT COUNT() FROM Opportunity WHERE AccountId = :a.AccountId], 'no duplicate opportunity');
    }

    @IsTest
    static void rejectionLosesTheOpportunity() {
        Id appId = app().Id;
        OptimaCustomerService.ensureCustomer(appId);
        Database.update(new ApplicationForm(Id = appId, Status__c = 'Rejected', Rejection_Reason__c = 'Income not verified'),
            AccessLevel.SYSTEM_MODE);
        Opportunity lost = opp(app().OpportunityId);
        Assert.isTrue(lost.IsClosed && !lost.IsWon);
        Assert.isTrue(lost.Description.contains('Income not verified'), lost.Description);
    }

    @IsTest
    static void returningCustomerIsReused() {
        Id first = OptimaCustomerService.ensureCustomer(app().Id);
        Lead again = new Lead(FirstName = 'Rosa', LastName = 'Lopez', Email = EMAIL, Status = 'New', LeadSource = 'Web');
        Database.insert(again, AccessLevel.SYSTEM_MODE);
        ApplicationForm second = new ApplicationForm(Status__c = 'In Progress', Product_Name__c = 'Second Loan',
            Requested_Amount__c = 1000, Lead__c = again.Id);
        Database.insert(second, AccessLevel.SYSTEM_MODE);
        OptimaTestDataFactory.addPrimaryApplicants(new List<ApplicationForm>{ second },
            new Applicant(FirstName = 'Rosa', LastName = 'Lopez', Email = EMAIL));
        Assert.areEqual(first, OptimaCustomerService.ensureCustomer(second.Id), 'same email → same customer');
        Assert.areEqual(2, [SELECT COUNT() FROM Opportunity WHERE AccountId = :first], 'one opportunity per application');
    }

    @IsTest
    static void applicationWithoutLeadGetsACustomer() {
        ApplicationForm form = new ApplicationForm(Status__c = 'In Progress', Product_Name__c = 'Branch Loan', Requested_Amount__c = 500);
        Database.insert(form, AccessLevel.SYSTEM_MODE);
        OptimaTestDataFactory.addPrimaryApplicants(new List<ApplicationForm>{ form },
            new Applicant(FirstName = 'Juan', LastName = 'Perez', Email = 'juan.perez@example.com'));
        Id accountId = OptimaCustomerService.ensureCustomer(form.Id);
        Account customer = [SELECT Name, IsPersonAccount FROM Account WHERE Id = :accountId];
        Assert.isTrue(customer.IsPersonAccount);
        Assert.areEqual('Juan Perez', customer.Name);
    }

    @IsTest
    static void leadPageConvert() {
        Id leadId = app().Lead__c;
        Id accountId = OptimaLeadRecordController.convertToCustomer(leadId);
        Assert.isTrue([SELECT IsPersonAccount FROM Account WHERE Id = :accountId].IsPersonAccount);
        Assert.isNotNull(app().OpportunityId, 'the latest application got its opportunity');

        Lead loose = new Lead(FirstName = 'Ana', LastName = 'Diaz', Company = 'Tienda Ana', Status = 'New');
        Database.insert(loose, AccessLevel.SYSTEM_MODE);
        Id other = OptimaLeadRecordController.convertToCustomer(loose.Id);
        Assert.areEqual('Ana Diaz', [SELECT Name FROM Account WHERE Id = :other].Name);
    }
}