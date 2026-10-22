/**
 * Standard Digital Lending / FSC records kept alongside an Optima application:
 * - PartyIncome: the applicant's monthly income, recorded on the Applicant when the application is submitted,
 * - IdentityDocument: DUI and NIT on the customer Account, created at final approval (an identity
 *   document must belong to an Account or Contact, which exist only after the Lead is converted).
 */
public without sharing class OptimaLendingRecords {

    private static final Set<String> BUSINESS_INCOME = new Set<String>{ 'Micro-business', 'SME - Individual', 'SME - Company' };

    /** Creates or updates the applicant's monthly income for this application. */
    public static void syncIncome(Id applicantId, Id applicationId) {
        if (applicantId == null || applicationId == null) {
            return;
        }
        Applicant a = [
            SELECT Id, Monthly_Income__c, Employment_Type__c FROM Applicant WHERE Id = :applicantId WITH SYSTEM_MODE
        ];
        if (a.Monthly_Income__c == null) {
            return;
        }
        List<PartyIncome> existing = [
            SELECT Id FROM PartyIncome WHERE PartyId = :applicantId
            WITH SYSTEM_MODE LIMIT 1
        ];
        PartyIncome income = existing.isEmpty()
            ? new PartyIncome(PartyId = applicantId)
            : new PartyIncome(Id = existing[0].Id);
        income.IncomeAmount = a.Monthly_Income__c;
        income.IncomeFrequency = 'Monthly';
        income.IncomeStatus = 'Active';
        income.UsageType = 'LoanOrigination';
        // No "business income" type exists; Fees is the closest for business owners and the self-employed.
        income.IncomeType = BUSINESS_INCOME.contains(a.Employment_Type__c) ? 'Fees' : 'Salary';
        Database.upsert(income, AccessLevel.SYSTEM_MODE);
    }

    /** Links the applicant to the new customer Account and records their DUI and NIT as identity documents. */
    public static void linkCustomer(Id applicantId, Id accountId) {
        if (applicantId == null || accountId == null) {
            return;
        }
        Applicant a = [SELECT Id, DUI_Number__c, NIT_Number__c FROM Applicant WHERE Id = :applicantId WITH SYSTEM_MODE];
        Database.update(new Applicant(Id = applicantId, AccountId = accountId), AccessLevel.SYSTEM_MODE);

        Set<String> known = new Set<String>();
        for (IdentityDocument d : [SELECT Name FROM IdentityDocument WHERE RelatedLegalEntityId = :accountId WITH SYSTEM_MODE]) {
            known.add(d.Name);
        }
        List<IdentityDocument> docs = new List<IdentityDocument>();
        if (String.isNotBlank(a.DUI_Number__c) && !known.contains(a.DUI_Number__c)) {
            docs.add(new IdentityDocument(Name = a.DUI_Number__c, RelatedLegalEntityId = accountId, IdDocumentType = 'Other',
                IssuingAuthority = 'RNPN (DUI)'));
        }
        if (String.isNotBlank(a.NIT_Number__c) && !known.contains(a.NIT_Number__c)) {
            docs.add(new IdentityDocument(Name = a.NIT_Number__c, RelatedLegalEntityId = accountId, IdDocumentType = 'Other',
                IssuingAuthority = 'Ministerio de Hacienda (NIT)'));
        }
        Database.insert(docs, AccessLevel.SYSTEM_MODE);
    }
}