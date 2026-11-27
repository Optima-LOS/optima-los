@IsTest
private class OptimaLeadSyncTest {

    private static Lead lead() {
        return [SELECT Street, City, State, Country, Phone, Company, Title, Description FROM Lead LIMIT 1];
    }

    @TestSetup
    static void setup() {
        Lead l = new Lead(FirstName = 'Ana', LastName = 'Lopez', Company = 'Ana Lopez', Email = 'ana@example.com');
        Database.insert(l, AccessLevel.SYSTEM_MODE);
        ApplicationForm app = new ApplicationForm(Lead__c = l.Id, Status__c = 'In Progress', Product_Name__c = 'Working Capital Loan',
            Requested_Amount__c = 8000, Term_Months__c = 36);
        Database.insert(app, AccessLevel.SYSTEM_MODE);
        Database.insert(new Applicant(FirstName = 'Ana', LastName = 'Lopez', Role = 'Primary Applicant', Lead__c = l.Id,
            ApplicationFormId = app.Id, Email = 'ana@example.com'), AccessLevel.SYSTEM_MODE);
    }

    @IsTest
    static void copiesApplicationDetailsToLead() {
        Applicant a = [SELECT Id FROM Applicant LIMIT 1];
        a.Phone = '+503 7000 1111';
        a.Address_Line__c = 'Calle Los Pinos 128, Colonia San Benito';
        a.Municipality__c = 'San Salvador';
        a.Department__c = 'Cabanas';
        a.Employer_Business_Name__c = 'Panadería Ana';
        a.Occupation__c = 'Bakery owner';
        a.Employment_Type__c = 'Micro-business';
        a.Monthly_Income__c = 2100;
        Test.startTest();
        Database.update(a, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Lead l = lead();
        Assert.areEqual('Calle Los Pinos 128, Colonia San Benito', l.Street);
        Assert.areEqual('San Salvador', l.City);
        Assert.areEqual('Cabañas', l.State, 'Department label, with accents');
        Assert.areEqual('El Salvador', l.Country);
        Assert.areEqual('+503 7000 1111', l.Phone);
        Assert.areEqual('Panadería Ana', l.Company);
        Assert.areEqual('Bakery owner', l.Title);
        Assert.areEqual('Negocios – Micro-business · Monthly income $2,100 · Working Capital Loan: $8,000 over 36 months', l.Description);
    }

    @IsTest
    static void blankValuesKeepWhatIsOnTheLead() {
        Lead l = [SELECT Id FROM Lead LIMIT 1];
        Database.update(new Lead(Id = l.Id, Title = 'Typed by the officer', Company = 'Kept Co'), AccessLevel.SYSTEM_MODE);
        Applicant a = [SELECT Id FROM Applicant LIMIT 1];
        a.Municipality__c = 'Santa Ana';
        Database.update(a, AccessLevel.SYSTEM_MODE);

        Lead after = lead();
        Assert.areEqual('Santa Ana', after.City);
        Assert.areEqual('El Salvador', after.Country);
        Assert.areEqual('Typed by the officer', after.Title, 'No occupation given, so the lead title is kept');
        Assert.areEqual('Kept Co', after.Company);
    }

    @IsTest
    static void backfillAndUnchangedSaves() {
        Applicant a = [SELECT Id FROM Applicant LIMIT 1];
        Database.update(new Applicant(Id = a.Id, Occupation__c = 'Baker'), AccessLevel.SYSTEM_MODE);
        Assert.areEqual(1, OptimaLeadSync.sync(new Set<Id>{ a.Id }), 'Backfill updates the lead');
        Database.update(new Applicant(Id = a.Id, FirstName = 'Ana María'), AccessLevel.SYSTEM_MODE);
        Assert.areEqual('Baker', lead().Title);
    }
}