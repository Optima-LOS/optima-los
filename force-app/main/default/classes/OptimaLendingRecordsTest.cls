@IsTest
private class OptimaLendingRecordsTest {

    @IsTest
    static void recordsIncomeAndIdentityDocuments() {
        ApplicationForm form = new ApplicationForm(Status__c = 'Submitted', Product_Type__c = 'Loan');
        Database.insert(form, AccessLevel.SYSTEM_MODE);
        Applicant a = new Applicant(ApplicationFormId = form.Id, FirstName = 'Ana', LastName = 'Perez',
            Role = 'Primary Applicant', Monthly_Income__c = 1800, Employment_Type__c = 'Micro-business',
            DUI_Number__c = '01234567-8', NIT_Number__c = '0614-150390-102-3');
        Database.insert(a, AccessLevel.SYSTEM_MODE);

        OptimaLendingRecords.syncIncome(a.Id, form.Id);
        OptimaLendingRecords.syncIncome(a.Id, form.Id);
        PartyIncome income = [SELECT IncomeAmount, IncomeType, IncomeFrequency FROM PartyIncome WHERE PartyId = :a.Id];
        Assert.areEqual(1800, income.IncomeAmount);
        Assert.areEqual('Fees', income.IncomeType);
        Assert.areEqual('Monthly', income.IncomeFrequency);

        Account customer = new Account(Name = 'Ana Perez');
        Database.insert(customer, AccessLevel.SYSTEM_MODE);
        OptimaLendingRecords.linkCustomer(a.Id, customer.Id);
        OptimaLendingRecords.linkCustomer(a.Id, customer.Id);
        Assert.areEqual(customer.Id, [SELECT AccountId FROM Applicant WHERE Id = :a.Id].AccountId);
        Assert.areEqual(2, [SELECT COUNT() FROM IdentityDocument WHERE RelatedLegalEntityId = :customer.Id], 'DUI and NIT, once each');

        OptimaLendingRecords.syncIncome(null, form.Id);
        OptimaLendingRecords.linkCustomer(a.Id, null);
    }
}