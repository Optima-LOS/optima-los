/**
 * Backs the optimaApplicantRecord component on the Applicant record page.
 * Identity numbers are returned masked; revealIdentity returns them in full only to users
 * with read access to those fields.
 */
public with sharing class OptimaApplicantRecordController {

    public class ApplicantView {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String applicantType;
        @AuraEnabled public String email;
        @AuraEnabled public String mobile;
        @AuraEnabled public Date dateOfBirth;
        @AuraEnabled public Integer age;
        @AuraEnabled public String gender;
        @AuraEnabled public String maritalStatus;
        @AuraEnabled public String nationality;
        @AuraEnabled public String language;
        @AuraEnabled public String addressLine;
        @AuraEnabled public String municipality;
        @AuraEnabled public String department;
        @AuraEnabled public String employmentType;
        @AuraEnabled public String employer;
        @AuraEnabled public String occupation;
        @AuraEnabled public Decimal monthlyIncome;
        @AuraEnabled public Decimal yearsInBusiness;
        @AuraEnabled public Boolean personalInfoComplete;
        @AuraEnabled public String duiMasked;
        @AuraEnabled public String nitMasked;
        @AuraEnabled public String applicationId;
        @AuraEnabled public String applicationName;
        @AuraEnabled public String applicationStatus;
        @AuraEnabled public String productName;
        @AuraEnabled public String currencyCode;
        @AuraEnabled public List<OptimaApplicationRecordController.DocumentItem> documents;
    }

    public class Identity {
        @AuraEnabled public String dui;
        @AuraEnabled public String nit;
    }

    @AuraEnabled
    public static ApplicantView getApplicant(Id recordId) {
        List<Applicant> rows = [
            SELECT Id, Name, FirstName, LastName, Role, Email, Phone,
                BirthDate, Gender__c, Marital_Status__c, Nationality__c, Preferred_Language__c,
                Address_Line__c, Municipality__c, Department__c, toLabel(Employment_Type__c), Employer_Business_Name__c,
                Occupation__c, Monthly_Income__c, Years_In_Business__c, Personal_Info_Completed__c,
                DUI_Number__c, NIT_Number__c, ApplicationFormId, ApplicationForm.Name,
                ApplicationForm.Status__c, ApplicationForm.Product_Name__c, ApplicationForm.Product__r.Name_ES__c
            FROM Applicant WHERE Id = :recordId WITH SYSTEM_MODE
        ];
        if (rows.isEmpty()) {
            throw new AuraHandledException(OptimaLosI18n.t('This applicant is not available.', 'Este solicitante no está disponible.'));
        }
        Applicant a = rows[0];

        ApplicantView v = new ApplicantView();
        v.id = a.Id;
        String full = ((a.FirstName == null ? '' : a.FirstName) + ' ' + (a.LastName == null ? '' : a.LastName)).trim();
        v.name = String.isBlank(full) ? a.Name : full;
        v.applicantType = a.Role;
        v.email = a.Email;
        v.mobile = a.Phone;
        v.dateOfBirth = a.BirthDate;
        if (a.BirthDate != null) {
            Date today = Date.today();
            Integer age = today.year() - a.BirthDate.year();
            if (today.month() < a.BirthDate.month()
                || (today.month() == a.BirthDate.month() && today.day() < a.BirthDate.day())) {
                age--;
            }
            v.age = age;
        }
        v.gender = a.Gender__c;
        v.maritalStatus = a.Marital_Status__c;
        v.nationality = a.Nationality__c;
        v.language = a.Preferred_Language__c == 'es' ? OptimaLosI18n.t('Spanish', 'Español')
            : a.Preferred_Language__c == 'en' ? OptimaLosI18n.t('English', 'Inglés') : a.Preferred_Language__c;
        v.addressLine = a.Address_Line__c;
        v.municipality = a.Municipality__c;
        v.department = a.Department__c == null ? null : a.Department__c.replace('_', ' ');
        v.employmentType = a.Employment_Type__c;
        v.employer = a.Employer_Business_Name__c;
        v.occupation = a.Occupation__c;
        v.monthlyIncome = a.Monthly_Income__c;
        v.yearsInBusiness = a.Years_In_Business__c;
        v.personalInfoComplete = a.Personal_Info_Completed__c;
        v.duiMasked = mask(a.DUI_Number__c);
        v.nitMasked = mask(a.NIT_Number__c);
        v.applicationId = a.ApplicationFormId;
        v.applicationName = a.ApplicationForm?.Name;
        v.applicationStatus = a.ApplicationForm?.Status__c;
        v.productName = OptimaLosI18n.productName(a.ApplicationForm?.Product_Name__c, a.ApplicationForm?.Product__r?.Name_ES__c);
        v.currencyCode = 'USD'; // El Salvador uses US dollars

        v.documents = new List<OptimaApplicationRecordController.DocumentItem>();
        for (DocumentChecklistItem doc : OptimaDocumentChecklistService.itemsForApplicant(recordId)) {
            v.documents.add(OptimaApplicationRecordController.toDocumentItem(doc, null));
        }
        return v;
    }

    // Full identity numbers, only for users who can read those fields.
    @AuraEnabled
    public static Identity revealIdentity(Id recordId) {
        try {
            Applicant a = [SELECT DUI_Number__c, NIT_Number__c FROM Applicant WHERE Id = :recordId WITH USER_MODE];
            Identity i = new Identity();
            i.dui = a.DUI_Number__c;
            i.nit = a.NIT_Number__c;
            return i;
        } catch (Exception e) {
            throw new AuraHandledException(OptimaLosI18n.t('You do not have access to identity numbers.',
                'No tiene acceso a los números de identidad.'));
        }
    }

    @TestVisible
    private static String mask(String value) {
        if (String.isBlank(value)) {
            return null;
        }
        String clean = value.trim();
        return clean.length() <= 3 ? '•••' : '••••' + clean.right(3);
    }
}