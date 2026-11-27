/**
 * Backs the optimaLeadRecord component on the Lead record page: the prospect's profile,
 * lead status path, their applications and their journey from registration to customer.
 * The DUI is returned masked.
 */
public with sharing class OptimaLeadRecordController {

    /** Optima "Convert": the Lead becomes a customer (Person Account), with an Opportunity for its latest application. */
    @AuraEnabled
    public static Id convertToCustomer(Id leadId) {
        if (!Schema.sObjectType.Lead.isUpdateable()) {
            throw new AuraHandledException(OptimaLosI18n.t('You do not have permission to convert leads.',
                'No tiene permiso para convertir prospectos.'));
        }
        // User mode read: the person must be able to see the lead.
        if ([SELECT COUNT() FROM Lead WHERE Id = :leadId WITH USER_MODE] == 0) {
            throw new AuraHandledException(OptimaLosI18n.t('Lead not found, or you do not have access to it.',
                'No se encontró el prospecto o no tiene acceso a él.'));
        }
        try {
            return OptimaCustomerService.convertLead(leadId);
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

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
        @AuraEnabled public Id campaignId;
        @AuraEnabled public String campaignName;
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
                Campaign__c, Campaign__r.Name, Street, City, State, PostalCode, Country,
                Preferred_Language__c, Product_Interest__c, DUI_Number__c, Latest_Application__c,
                IsConverted, ConvertedAccountId, ConvertedAccount.Name, ConvertedDate,
                OwnerId, Owner.Name, CreatedDate, LastModifiedDate
            FROM Lead WHERE Id = :recordId WITH SYSTEM_MODE
        ];
        if (rows.isEmpty()) {
            throw new AuraHandledException(OptimaLosI18n.t('This lead is not available.', 'Este prospecto no está disponible.'));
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
        v.campaignId = l.Campaign__c;
        v.campaignName = l.Campaign__r?.Name;
        v.language = l.Preferred_Language__c == 'es' ? OptimaLosI18n.t('Spanish', 'Español')
            : l.Preferred_Language__c == 'en' ? OptimaLosI18n.t('English', 'Inglés') : l.Preferred_Language__c;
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
        Id leadId = l.Id;
        for (ApplicationForm app : [
            SELECT Id, Name, Status__c, Product_Name__c, Product__r.Name_ES__c, Requested_Amount__c, Term_Months__c, CreatedDate, Submitted_Date__c
            FROM ApplicationForm WHERE Lead__c = :leadId
            WITH USER_MODE
            ORDER BY CreatedDate DESC
            LIMIT 20
        ]) {
            ApplicationRow row = new ApplicationRow();
            row.id = app.Id;
            row.name = app.Name;
            row.product = OptimaLosI18n.productName(app.Product_Name__c, app.Product__r?.Name_ES__c);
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

    /** Registration → email verified → application started → submitted → customer + opportunity → decision. */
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
        steps.add(step('registered', OptimaLosI18n.t('Registered', 'Registrado'),
            l.LeadSource == null ? OptimaLosI18n.t('Lead created', 'Prospecto creado')
                : OptimaLosI18n.t('From {0}', 'Desde {0}', new List<Object>{ OptimaLosI18n.valueLabel(l.LeadSource) }),
            l.CreatedDate, true, 'navy'));
        steps.add(step('verified', OptimaLosI18n.t('Email verified', 'Correo verificado'),
            verifiedAt == null ? OptimaLosI18n.t('Not verified yet', 'Aún no verificado') : l.Email,
            verifiedAt, verifiedAt != null, 'navy'));
        steps.add(step('started', OptimaLosI18n.t('Application started', 'Solicitud iniciada'),
            latest == null ? OptimaLosI18n.t('No application yet', 'Aún no hay solicitud')
                : latest.name + (latest.product == null ? '' : ' · ' + latest.product),
            latest?.createdDate, latest != null, 'navy'));

        Boolean submitted = latest != null && latest.submittedDate != null;
        steps.add(step('submitted', OptimaLosI18n.t('Submitted for review', 'Enviada a revisión'),
            submitted ? OptimaLosI18n.t('Waiting for a loan officer', 'En espera de un oficial de crédito')
                : OptimaLosI18n.t('Not submitted yet', 'Aún no enviada'),
            latest?.submittedDate, submitted, 'navy'));

        // The Lead becomes a customer (Person Account) with an Opportunity as soon as the application is submitted.
        steps.add(step('customer', OptimaLosI18n.t('Customer and opportunity', 'Cliente y oportunidad'),
            l.IsConverted
                ? (l.ConvertedAccount?.Name == null ? OptimaLosI18n.t('Converted to a customer', 'Convertido en cliente')
                    : OptimaLosI18n.t('Converted to {0}', 'Convertido en {0}', new List<Object>{ l.ConvertedAccount.Name }))
                : OptimaLosI18n.t('Created when the application is submitted', 'Se crea cuando se envía la solicitud'),
            l.ConvertedDate == null ? null : Datetime.newInstance(l.ConvertedDate, Time.newInstance(12, 0, 0, 0)),
            l.IsConverted, 'green'));

        String status = latest?.status;
        Boolean decided = status == 'Approved' || status == 'Rejected';
        String decisionTitle = !decided ? OptimaLosI18n.t('Decision', 'Decisión')
            : status == 'Approved' ? OptimaLosI18n.t('Approved · opportunity won', 'Aprobada · oportunidad ganada')
            : OptimaLosI18n.t('Rejected · opportunity lost', 'Rechazada · oportunidad perdida');
        String decisionDetail = decided
            ? OptimaLosI18n.t('Final decision on {0}', 'Decisión final sobre {0}', new List<Object>{ latest.name })
            : (status == null ? OptimaLosI18n.t('Pending', 'Pendiente')
                : OptimaLosI18n.t('Now: {0}', 'Ahora: {0}', new List<Object>{ OptimaLosI18n.valueLabel(status) }));
        steps.add(step('decision', decisionTitle, decisionDetail, null, decided, status == 'Rejected' ? 'red' : 'green'));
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