/**
 * Backs the optimaLeadRecord component on the Lead record page: the prospect's profile,
 * lead status path, their applications and their journey from registration to customer.
 * The DUI is returned masked.
 */
public with sharing class OptimaLeadRecordController {

    public class LeadView {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String firstName;
        @AuraEnabled public String email;
        @AuraEnabled public String mobile;
        @AuraEnabled public String phone;
        @AuraEnabled public String company;
        @AuraEnabled public String title;
        @AuraEnabled public String address;
        @AuraEnabled public String description;
        @AuraEnabled public String status;
        @AuraEnabled public String source;
        @AuraEnabled public String language;
        @AuraEnabled public String productInterest;
        @AuraEnabled public String duiMasked;
        @AuraEnabled public Boolean isConverted;
        @AuraEnabled public Id accountId;
        @AuraEnabled public String accountName;
        @AuraEnabled public Date convertedDate;
        @AuraEnabled public Id ownerId;
        @AuraEnabled public String ownerName;
        @AuraEnabled public Datetime createdDate;
        @AuraEnabled public Datetime lastModifiedDate;
        @AuraEnabled public Boolean canEdit;
        @AuraEnabled public String currencyCode;
        @AuraEnabled public List<StatusStep> statuses;
        @AuraEnabled public List<ApplicationRow> applications;
        @AuraEnabled public List<JourneyStep> journey;
    }

    public class StatusStep {
        @AuraEnabled public String value;
        @AuraEnabled public String label;
        @AuraEnabled public Boolean converted;
    }

    public class ApplicationRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String product;
        @AuraEnabled public String status;
        @AuraEnabled public Decimal amount;
        @AuraEnabled public Decimal termMonths;
        @AuraEnabled public Datetime createdDate;
        @AuraEnabled public Datetime submittedDate;
        @AuraEnabled public Boolean latest;
    }

    public class JourneyStep {
        @AuraEnabled public String key;
        @AuraEnabled public String title;
        @AuraEnabled public String detail;
        @AuraEnabled public Datetime at;
        @AuraEnabled public Boolean done;
        @AuraEnabled public String tone;
    }

    @AuraEnabled
    public static LeadView getLead(Id recordId) {
        List<Lead> rows = [
            SELECT Id, Name, FirstName, LastName, Email, MobilePhone, Phone, Company, Title, Description, Status, LeadSource,
                Street, City, State, PostalCode, Country,
                Preferred_Language__c, Product_Interest__c, DUI_Number__c, Latest_Application__c,
                IsConverted, ConvertedAccountId, ConvertedAccount.Name, ConvertedDate,
                OwnerId, Owner.Name, CreatedDate, LastModifiedDate
            FROM Lead WHERE Id = :recordId WITH SYSTEM_MODE
        ];
        if (rows.isEmpty()) {
            throw new AuraHandledException('This lead is not available.');
        }
        Lead l = rows[0];

        LeadView v = new LeadView();
        v.id = l.Id;
        v.name = l.Name;
        v.firstName = l.FirstName;
        v.email = l.Email;
        v.mobile = l.MobilePhone;
        v.phone = l.Phone;
        v.company = l.Company;
        v.title = l.Title;
        v.description = l.Description;
        List<String> address = new List<String>();
        for (String part : new List<String>{ l.Street, l.City, l.State, l.PostalCode, l.Country }) {
            if (String.isNotBlank(part)) {
                address.add(part.trim());
            }
        }
        v.address = address.isEmpty() ? null : String.join(address, ', ');
        v.status = l.Status;
        v.source = l.LeadSource;
        v.language = l.Preferred_Language__c == 'es' ? 'Spanish' : l.Preferred_Language__c == 'en' ? 'English' : l.Preferred_Language__c;
        v.productInterest = l.Product_Interest__c;
        v.duiMasked = mask(l.DUI_Number__c);
        v.isConverted = l.IsConverted;
        v.accountId = l.ConvertedAccountId;
        v.accountName = l.ConvertedAccount?.Name;
        v.convertedDate = l.ConvertedDate;
        v.ownerId = l.OwnerId;
        v.ownerName = l.Owner?.Name;
        v.createdDate = l.CreatedDate;
        v.lastModifiedDate = l.LastModifiedDate;
        v.canEdit = Schema.SObjectType.Lead.isUpdateable() && !l.IsConverted;
        v.currencyCode = 'USD'; // El Salvador uses US dollars

        v.statuses = new List<StatusStep>();
        for (LeadStatus s : [SELECT ApiName, MasterLabel, IsConverted FROM LeadStatus ORDER BY SortOrder]) {
            StatusStep step = new StatusStep();
            step.value = s.ApiName;
            step.label = s.MasterLabel;
            step.converted = s.IsConverted;
            v.statuses.add(step);
        }

        v.applications = new List<ApplicationRow>();
        for (ApplicationForm app : [
            SELECT Id, Name, Status__c, Product_Name__c, Requested_Amount__c, Term_Months__c, CreatedDate, Submitted_Date__c
            FROM ApplicationForm WHERE Lead__c = :l.Id
            WITH USER_MODE
            ORDER BY CreatedDate DESC
            LIMIT 20
        ]) {
            ApplicationRow row = new ApplicationRow();
            row.id = app.Id;
            row.name = app.Name;
            row.product = app.Product_Name__c;
            row.status = app.Status__c;
            row.amount = app.Requested_Amount__c;
            row.termMonths = app.Term_Months__c;
            row.createdDate = app.CreatedDate;
            row.submittedDate = app.Submitted_Date__c;
            row.latest = app.Id == l.Latest_Application__c;
            v.applications.add(row);
        }

        v.journey = journey(l, v.applications);
        return v;
    }

    /** Registration → email verified → application started → submitted → decision → customer. */
    private static List<JourneyStep> journey(Lead l, List<ApplicationRow> applications) {
        ApplicationRow latest = applications.isEmpty() ? null : applications[0];
        for (ApplicationRow a : applications) {
            if (a.latest == true) {
                latest = a;
            }
        }

        Datetime verifiedAt;
        if (String.isNotBlank(l.Email)) {
            for (Optima_Email_Verification__c ev : [
                SELECT Verified_At__c FROM Optima_Email_Verification__c
                WHERE Email__c = :l.Email AND Verified_At__c != NULL
                WITH SYSTEM_MODE
                ORDER BY Verified_At__c ASC
                LIMIT 1
            ]) {
                verifiedAt = ev.Verified_At__c;
            }
        }

        List<JourneyStep> steps = new List<JourneyStep>();
        steps.add(step('registered', 'Registered', l.LeadSource == null ? 'Lead created' : 'From ' + l.LeadSource,
            l.CreatedDate, true, 'navy'));
        steps.add(step('verified', 'Email verified', verifiedAt == null ? 'Not verified yet' : l.Email,
            verifiedAt, verifiedAt != null, 'navy'));
        steps.add(step('started', 'Application started',
            latest == null ? 'No application yet' : latest.name + (latest.product == null ? '' : ' · ' + latest.product),
            latest?.createdDate, latest != null, 'navy'));

        Boolean submitted = latest != null && latest.submittedDate != null;
        steps.add(step('submitted', 'Submitted for review',
            submitted ? 'Waiting for a loan officer' : 'Not submitted yet', latest?.submittedDate, submitted, 'navy'));

        String status = latest?.status;
        Boolean decided = status == 'Approved' || status == 'Rejected';
        steps.add(step('decision', decided ? status : 'Decision',
            decided ? 'Final decision on ' + latest.name : (status == null ? 'Pending' : 'Now: ' + status),
            null, decided, status == 'Rejected' ? 'red' : 'green'));

        steps.add(step('customer', 'Customer',
            l.IsConverted ? 'Converted to ' + (l.ConvertedAccount?.Name == null ? 'an account' : l.ConvertedAccount.Name) : 'Becomes a customer on approval',
            l.ConvertedDate == null ? null : Datetime.newInstance(l.ConvertedDate, Time.newInstance(12, 0, 0, 0)),
            l.IsConverted, 'green'));
        return steps;
    }

    private static JourneyStep step(String key, String title, String detail, Datetime at, Boolean done, String tone) {
        JourneyStep s = new JourneyStep();
        s.key = key;
        s.title = title;
        s.detail = detail;
        s.at = at;
        s.done = done;
        s.tone = tone;
        return s;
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
