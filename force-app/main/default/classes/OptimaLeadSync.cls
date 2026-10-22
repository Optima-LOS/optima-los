/**
 * Keeps the standard Lead fields in line with what the applicant tells us in the application:
 * address (street, city, state, country), phone, company, title and a short description.
 * Runs after the primary applicant is saved (from the website, so in system mode) and never
 * blocks that save. Only non-blank values are copied, so details typed on the Lead are kept
 * when the applicant has not given them. Converted leads are left alone.
 */
public without sharing class OptimaLeadSync {

    public static final String COUNTRY = 'El Salvador';
    private static final String PRIMARY = 'Primary Applicant';

    private static final List<Schema.SObjectField> WATCHED = new List<Schema.SObjectField>{
        Applicant.Lead__c, Applicant.Role, Applicant.Phone, Applicant.Address_Line__c, Applicant.Municipality__c,
        Applicant.Department__c, Applicant.Employer_Business_Name__c, Applicant.Occupation__c,
        Applicant.Employment_Type__c, Applicant.Monthly_Income__c
    };

    /** Trigger entry point: only primary applicants with a lead whose details changed. */
    public static void fromApplicants(List<Applicant> rows, Map<Id, Applicant> oldMap) {
        Set<Id> changed = new Set<Id>();
        for (Applicant a : rows) {
            if (a.Lead__c == null || a.Role != PRIMARY) {
                continue;
            }
            Applicant before = oldMap == null ? null : oldMap.get(a.Id);
            if (before == null || hasChanges(a, before)) {
                changed.add(a.Id);
            }
        }
        if (!changed.isEmpty()) {
            sync(changed);
        }
    }

    /** Copies the applicants' details to their open leads. Also used to backfill existing records. */
    public static Integer sync(Set<Id> applicantIds) {
        Map<String, String> departmentLabels = new Map<String, String>();
        for (Schema.PicklistEntry e : Applicant.Department__c.getDescribe().getPicklistValues()) {
            departmentLabels.put(e.getValue(), e.getLabel());
        }

        Map<Id, Lead> updates = new Map<Id, Lead>();
        for (Applicant a : [
            SELECT Id, Lead__c, Lead__r.IsConverted, Phone, Address_Line__c, Municipality__c, Department__c,
                Employer_Business_Name__c, Occupation__c, toLabel(Employment_Type__c), Monthly_Income__c,
                ApplicationForm.Product_Name__c, ApplicationForm.Requested_Amount__c, ApplicationForm.Term_Months__c
            FROM Applicant
            WHERE Id IN :applicantIds AND Lead__c != NULL AND Role = :PRIMARY
            WITH SYSTEM_MODE
            ORDER BY LastModifiedDate ASC
        ]) {
            if (a.Lead__r.IsConverted) {
                continue;
            }
            // One lead can have several applications: oldest first, so newer non-blank values win.
            Lead l = updates.containsKey(a.Lead__c) ? updates.get(a.Lead__c) : new Lead(Id = a.Lead__c);
            Boolean touched = false;
            touched |= put(l, Lead.Street, a.Address_Line__c);
            touched |= put(l, Lead.City, a.Municipality__c);
            touched |= put(l, Lead.State, a.Department__c == null ? null
                : (departmentLabels.containsKey(a.Department__c) ? departmentLabels.get(a.Department__c) : a.Department__c.replace('_', ' ')));
            if (String.isNotBlank(a.Address_Line__c) || String.isNotBlank(a.Municipality__c) || String.isNotBlank(a.Department__c)) {
                touched |= put(l, Lead.Country, COUNTRY);
            }
            touched |= put(l, Lead.Phone, a.Phone);
            touched |= put(l, Lead.Company, a.Employer_Business_Name__c);
            touched |= put(l, Lead.Title, a.Occupation__c);
            touched |= put(l, Lead.Description, description(a));
            if (touched) {
                updates.put(l.Id, l);
            }
        }
        if (updates.isEmpty()) {
            return 0;
        }

        Database.DMLOptions options = new Database.DMLOptions();
        options.optAllOrNone = false;
        options.DuplicateRuleHeader.allowSave = true;
        Integer saved = 0;
        for (Database.SaveResult r : Database.update(updates.values(), options, AccessLevel.SYSTEM_MODE)) {
            if (r.isSuccess()) {
                saved++;
            } else {
                System.debug(LoggingLevel.WARN, 'Lead sync skipped ' + r.getId() + ': ' + r.getErrors()[0].getMessage());
            }
        }
        return saved;
    }

    /** e.g. "Negocios – Micro-business · Monthly income $2,100 · Asset Acquisition Loan: $8,000 over 36 months" */
    @TestVisible
    private static String description(Applicant a) {
        List<String> parts = new List<String>();
        if (String.isNotBlank(a.Employment_Type__c)) {
            parts.add(a.Employment_Type__c);
        }
        if (a.Monthly_Income__c != null) {
            parts.add('Monthly income ' + money(a.Monthly_Income__c));
        }
        String product = a.ApplicationForm?.Product_Name__c;
        if (String.isNotBlank(product)) {
            Decimal amount = a.ApplicationForm.Requested_Amount__c;
            Decimal term = a.ApplicationForm.Term_Months__c;
            parts.add(product + (amount == null ? '' : ': ' + money(amount) + (term == null ? '' : ' over ' + term.intValue() + ' months')));
        }
        return parts.isEmpty() ? null : String.join(parts, ' · ').left(32000);
    }

    private static String money(Decimal value) {
        // Fixed US format (2,100), whatever the running user's locale.
        return '$' + String.valueOf(value.setScale(0)).reverse().replaceAll('(\\d{3})(?=\\d)', '$1,').reverse();
    }

    private static Boolean put(Lead l, Schema.SObjectField field, String value) {
        if (String.isBlank(value)) {
            return false;
        }
        Integer max = field.getDescribe().getLength();
        l.put(field, max > 0 ? value.trim().left(max) : value.trim());
        return true;
    }

    private static Boolean hasChanges(Applicant a, Applicant before) {
        for (Schema.SObjectField f : WATCHED) {
            if (a.get(f) != before.get(f)) {
                return true;
            }
        }
        return false;
    }
}