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
        List<Applicant__c> rows = [
            SELECT Id, Name, First_Name__c, Last_Name__c, Applicant_Type__c, Email__c, Mobile_Phone__c,
                Date_of_Birth__c, Gender__c, Marital_Status__c, Nationality__c, Preferred_Language__c,
                Address_Line__c, Municipality__c, Department__c, Employment_Type__c, Employer_Business_Name__c,
                Occupation__c, Monthly_Income__c, Years_In_Business__c, Personal_Info_Completed__c,
                DUI_Number__c, NIT_Number__c, Application_Form__c, Application_Form__r.Name,
                Application_Form__r.Status__c, Application_Form__r.Product_Name__c
            FROM Applicant__c WHERE Id = :recordId WITH SYSTEM_MODE
        ];
        if (rows.isEmpty()) {
            throw new AuraHandledException('This applicant is not available.');
        }
        Applicant__c a = rows[0];

        ApplicantView v = new ApplicantView();
        v.id = a.Id;
        String full = ((a.First_Name__c == null ? '' : a.First_Name__c) + ' ' + (a.Last_Name__c == null ? '' : a.Last_Name__c)).trim();
        v.name = String.isBlank(full) ? a.Name : full;
        v.applicantType = a.Applicant_Type__c;
        v.email = a.Email__c;
        v.mobile = a.Mobile_Phone__c;
        v.dateOfBirth = a.Date_of_Birth__c;
        if (a.Date_of_Birth__c != null) {
            Date today = Date.today();
            Integer age = today.year() - a.Date_of_Birth__c.year();
            if (today.month() < a.Date_of_Birth__c.month()
                || (today.month() == a.Date_of_Birth__c.month() && today.day() < a.Date_of_Birth__c.day())) {
                age--;
            }
            v.age = age;
        }
        v.gender = a.Gender__c;
        v.maritalStatus = a.Marital_Status__c;
        v.nationality = a.Nationality__c;
        v.language = a.Preferred_Language__c == 'es' ? 'Spanish' : a.Preferred_Language__c == 'en' ? 'English' : a.Preferred_Language__c;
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
        v.applicationId = a.Application_Form__c;
        v.applicationName = a.Application_Form__r?.Name;
        v.applicationStatus = a.Application_Form__r?.Status__c;
        v.productName = a.Application_Form__r?.Product_Name__c;
        v.currencyCode = UserInfo.getDefaultCurrency();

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
            Applicant__c a = [SELECT DUI_Number__c, NIT_Number__c FROM Applicant__c WHERE Id = :recordId WITH USER_MODE];
            Identity i = new Identity();
            i.dui = a.DUI_Number__c;
            i.nit = a.NIT_Number__c;
            return i;
        } catch (Exception e) {
            throw new AuraHandledException('You do not have access to identity numbers.');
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
