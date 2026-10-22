/**
 * The Financial Services sales journey for Optima applications:
 *   Lead (website registration) → submitted application → Person Account (the customer) + Opportunity (the loan deal).
 *
 * - On submission the Lead converts into a Person Account named after the person (never after their business),
 *   or the existing customer is reused (same email). An Opportunity is created for the loan and linked to the application.
 * - The Opportunity follows the application: stage by status (Won on approval, Lost on rejection), amount on approval,
 *   owner = the application's owner. The customer's owner follows too while nobody has reassigned it.
 * - Before submission the Lead status follows the application (Registered → New, In Progress → Contacted).
 * Website submissions run as the site guest user, who can't convert leads: they are relayed through
 * Optima_Customer_Request__e to an internal user (OptimaCustomerRequestTriggerConfig).
 * Approval calls ensureCustomer() directly, so older applications get a customer and Opportunity too.
 */
public without sharing class OptimaCustomerService {

    public static final String STAGE_SUBMITTED = 'Application Submitted';
    public static final String STAGE_REVIEW = 'Under Review';
    public static final String STAGE_APPROVAL = 'Awaiting Approval';
    public static final String STAGE_WON = 'Closed Won';
    public static final String STAGE_LOST = 'Closed Lost';
    public static final String COUNTRY = 'El Salvador';

    private static final Map<String, String> STAGE_BY_STATUS = new Map<String, String>{
        'Submitted' => STAGE_SUBMITTED,
        'Under Review' => STAGE_REVIEW,
        'More Information Required' => STAGE_REVIEW,
        'Pending Manager Approval' => STAGE_APPROVAL,
        'Approved' => STAGE_WON,
        'Rejected' => STAGE_LOST
    };
    // Lead status while the applicant is still filling in the application.
    private static final Map<String, String> LEAD_STATUS_BY_STATUS = new Map<String, String>{
        'Registered' => 'New',
        'In Progress' => 'Contacted'
    };
    private static final Set<String> AUTO_LEAD_STATUSES = new Set<String>{ 'New', 'Contacted' };

    @TestVisible private static List<Id> lastRequested = new List<Id>();
    @TestVisible private static String lastError;

    public class CustomerException extends Exception {}

    // ---------- Trigger (ApplicationForm after insert / update) ----------

    public static void handle(List<ApplicationForm> forms, Map<Id, ApplicationForm> oldMap) {
        try {
            List<Id> toConvert = new List<Id>();
            List<ApplicationForm> withOpportunity = new List<ApplicationForm>();
            Map<Id, String> leadStatuses = new Map<Id, String>();
            for (ApplicationForm form : forms) {
                ApplicationForm before = oldMap == null ? null : oldMap.get(form.Id);
                Boolean statusChanged = before == null || form.Status__c != before.Status__c;
                Boolean ownerChanged = before != null && form.OwnerId != before.OwnerId;
                if (form.OpportunityId == null && statusChanged && form.Status__c == 'Submitted') {
                    toConvert.add(form.Id);
                } else if (form.OpportunityId != null && (statusChanged || ownerChanged)) {
                    withOpportunity.add(form);
                } else if (form.OpportunityId == null && statusChanged && form.Lead__c != null
                        && LEAD_STATUS_BY_STATUS.containsKey(form.Status__c)) {
                    leadStatuses.put(form.Lead__c, LEAD_STATUS_BY_STATUS.get(form.Status__c));
                }
            }
            syncOpportunities(withOpportunity);
            syncLeadStatuses(leadStatuses);
            requestConversion(toConvert);
        } catch (Exception e) {
            // Never block an application save because of the sales records.
            System.debug(LoggingLevel.ERROR, 'Optima customer sync: ' + e.getTypeName() + ': ' + e.getMessage() + '\n' + e.getStackTraceString());
        }
    }

    /** Conversion runs as an internal user (the website guest can't convert leads). */
    private static void requestConversion(List<Id> applicationIds) {
        if (applicationIds.isEmpty()) {
            return;
        }
        lastRequested.addAll(applicationIds);
        List<Optima_Customer_Request__e> events = new List<Optima_Customer_Request__e>();
        for (Id appId : applicationIds) {
            events.add(new Optima_Customer_Request__e(Application_Id__c = appId));
        }
        for (Database.SaveResult r : EventBus.publish(events)) {
            if (!r.isSuccess()) {
                System.debug(LoggingLevel.ERROR, 'Optima customer request not published: ' + r.getErrors());
            }
        }
    }

    /** Optima_Customer_Request__e subscriber. */
    public static void handleRequests(List<Optima_Customer_Request__e> events) {
        for (Optima_Customer_Request__e event : events) {
            try {
                ensureCustomer((Id) event.Application_Id__c);
            } catch (Exception e) {
                lastError = e.getTypeName() + ': ' + e.getMessage() + ' @ ' + e.getStackTraceString();
                System.debug(LoggingLevel.ERROR, 'Optima customer for ' + event.Application_Id__c + ': '
                    + e.getTypeName() + ': ' + e.getMessage() + '\n' + e.getStackTraceString());
            }
        }
    }

    // ---------- Customer + Opportunity ----------

    /**
     * Makes sure the application has its customer (Person Account) and Opportunity. Safe to call more than once.
     * Returns the customer's Account Id.
     */
    public static Id ensureCustomer(Id applicationId) {
        ApplicationForm app = [
            SELECT Id, Name, Status__c, OwnerId, AccountId, OpportunityId, Requested_Amount__c, Approved_Amount__c,
                Product_Name__c, Rejection_Reason__c, Lead__c, Lead__r.IsConverted, Lead__r.ConvertedAccountId, Lead__r.LeadSource,
                Lead__r.FirstName, Lead__r.LastName, Lead__r.Email,
                Primary_Applicant__c, Primary_Applicant__r.FirstName, Primary_Applicant__r.LastName, Primary_Applicant__r.Email,
                Primary_Applicant__r.Phone, Primary_Applicant__r.BirthDate, Primary_Applicant__r.Address_Line__c,
                Primary_Applicant__r.Municipality__c, Primary_Applicant__r.Department__c, Primary_Applicant__r.Occupation__c,
                Primary_Applicant__r.Employer_Business_Name__c, Primary_Applicant__r.Employment_Type__c,
                Primary_Applicant__r.Monthly_Income__c, Primary_Applicant__r.Years_In_Business__c,
                Primary_Applicant__r.Preferred_Language__c, Primary_Applicant__r.AccountId, Primary_Applicant__r.DUI_Number__c
            FROM ApplicationForm
            WHERE Id = :applicationId
            WITH SYSTEM_MODE
        ];
        Id accountId = app.AccountId != null ? app.AccountId : findOrCreateCustomer(app);
        updateCustomerDetails(accountId, app.Primary_Applicant__r);

        Id opportunityId = app.OpportunityId;
        if (opportunityId == null) {
            opportunityId = createOpportunity(app, accountId);
        }
        if (app.AccountId != accountId || app.OpportunityId != opportunityId) {
            Database.update(new ApplicationForm(Id = app.Id, AccountId = accountId, OpportunityId = opportunityId), AccessLevel.SYSTEM_MODE);
        }
        if (app.Primary_Applicant__c != null && app.Primary_Applicant__r.AccountId != accountId) {
            Database.update(new Applicant(Id = app.Primary_Applicant__c, AccountId = accountId), AccessLevel.SYSTEM_MODE);
        }
        if (app.Status__c == 'Approved') {
            OptimaLendingRecords.linkCustomer(app.Primary_Applicant__c, accountId);
        }
        return accountId;
    }

    /**
     * For approval: the customer now if possible, otherwise asks the internal user to create it (some users have no
     * Person Account record type). Never stops the approval. Returns the customer Id, or null while it is being created.
     */
    public static Id ensureCustomerOrRequest(Id applicationId) {
        Savepoint sp = Database.setSavepoint();
        try {
            return ensureCustomer(applicationId);
        } catch (Exception e) {
            Database.rollback(sp);
            lastError = e.getTypeName() + ': ' + e.getMessage() + ' @ ' + e.getStackTraceString();
            System.debug(LoggingLevel.WARN, 'Customer for ' + applicationId + ' handed to the integration user: ' + e.getMessage());
            requestConversion(new List<Id>{ applicationId });
            return null;
        }
    }

    /** Converts the Lead into a Person Account, reuses the existing customer with the same email, or creates one. */
    private static Id findOrCreateCustomer(ApplicationForm app) {
        if (app.Lead__c != null && app.Lead__r.IsConverted) {
            return app.Lead__r.ConvertedAccountId;
        }
        Applicant person = app.Primary_Applicant__r;
        String email = person?.Email == null ? null : person.Email.trim().toLowerCase();
        Account existing;
        if (email != null) {
            List<Account> matches = [
                SELECT Id, PersonContactId FROM Account
                WHERE IsPersonAccount = true AND PersonEmail = :email
                WITH SYSTEM_MODE ORDER BY CreatedDate ASC LIMIT 1
            ];
            existing = matches.isEmpty() ? null : matches[0];
        }
        if (email == null && app.Lead__r?.Email != null) {
            email = app.Lead__r.Email.trim().toLowerCase();
        }
        Id owner = ownerFor(app.OwnerId);
        // The Person Account is created here (explicit record type), then the Lead is merged into it:
        // letting the conversion create it would need a default Person Account record type for the running user.
        if (existing == null) {
            existing = newPersonAccount(
                String.isNotBlank(person?.FirstName) ? person.FirstName : app.Lead__r?.FirstName,
                String.isNotBlank(person?.LastName) ? person.LastName : (String.isNotBlank(app.Lead__r?.LastName) ? app.Lead__r.LastName : app.Name),
                email, owner);
        }
        if (app.Lead__c != null) {
            mergeLead(app.Lead__c, existing, owner);
        }
        return existing.Id;
    }

    private static Account newPersonAccount(String firstName, String lastName, String email, Id owner) {
        Account customer = new Account(
            RecordTypeId = personAccountRecordType(), FirstName = firstName, LastName = lastName, PersonEmail = email, OwnerId = owner
        );
        Database.insert(customer, AccessLevel.SYSTEM_MODE);
        return [SELECT Id, PersonContactId FROM Account WHERE Id = :customer.Id WITH SYSTEM_MODE];
    }

    /** Converts the Lead into the given customer (no new account, no opportunity: Optima creates its own). */
    private static void mergeLead(Id leadId, Account customer, Id owner) {
        // A Lead converts into a Person Account only when it has no company.
        Database.update(new Lead(Id = leadId, Company = null), AccessLevel.SYSTEM_MODE);
        Database.LeadConvert convert = new Database.LeadConvert();
        convert.setLeadId(leadId);
        convert.setConvertedStatus(convertedStatus());
        convert.setDoNotCreateOpportunity(true);
        convert.setOwnerId(owner);
        convert.setAccountId(customer.Id);
        convert.setContactId(customer.PersonContactId);
        Database.LeadConvertResult result = Database.convertLead(convert);
        if (!result.isSuccess()) {
            throw new CustomerException('Lead conversion failed: ' + result.getErrors()[0].getMessage());
        }
    }

    /** Copies what the applicant told us onto the customer; blank values never overwrite. */
    private static void updateCustomerDetails(Id accountId, Applicant a) {
        if (a == null) {
            return;
        }
        Account current = [SELECT Id, IsPersonAccount FROM Account WHERE Id = :accountId WITH SYSTEM_MODE];
        if (!current.IsPersonAccount) {
            return;
        }
        Account c = new Account(Id = accountId);
        Boolean touched = false;
        touched |= put(c, Account.PersonEmail, a.Email == null ? null : a.Email.trim().toLowerCase());
        touched |= put(c, Account.PersonMobilePhone, a.Phone);
        touched |= put(c, Account.Phone, a.Phone);
        // With the email, identifies the customer on the portal's Existing customer screen.
        touched |= put(c, Account.DUI_Number__c, a.DUI_Number__c);
        if (a.BirthDate != null) {
            c.PersonBirthdate = a.BirthDate;
            touched = true;
        }
        touched |= put(c, Account.PersonMailingStreet, a.Address_Line__c);
        touched |= put(c, Account.PersonMailingCity, a.Municipality__c);
        touched |= put(c, Account.PersonMailingState, label(Applicant.Department__c, a.Department__c));
        if (String.isNotBlank(a.Address_Line__c) || String.isNotBlank(a.Municipality__c) || String.isNotBlank(a.Department__c)) {
            touched |= put(c, Account.PersonMailingCountry, COUNTRY);
        }
        touched |= put(c, Account.PersonTitle, a.Occupation__c);
        touched |= put(c, Account.Business_Name__c, a.Employer_Business_Name__c);
        touched |= put(c, Account.Employment_Type__c, label(Applicant.Employment_Type__c, a.Employment_Type__c));
        touched |= put(c, Account.Preferred_Language__c, label(Applicant.Preferred_Language__c, a.Preferred_Language__c));
        if (a.Monthly_Income__c != null) {
            c.Monthly_Income__c = a.Monthly_Income__c;
            touched = true;
        }
        if (a.Years_In_Business__c != null) {
            c.Years_In_Business__c = a.Years_In_Business__c;
            touched = true;
        }
        if (touched) {
            Database.update(c, AccessLevel.SYSTEM_MODE);
        }
    }

    private static Id createOpportunity(ApplicationForm app, Id accountId) {
        String person = app.Primary_Applicant__r == null ? null
            : ((app.Primary_Applicant__r.FirstName == null ? '' : app.Primary_Applicant__r.FirstName + ' ')
                + (app.Primary_Applicant__r.LastName == null ? '' : app.Primary_Applicant__r.LastName)).trim();
        String stage = STAGE_BY_STATUS.containsKey(app.Status__c) ? STAGE_BY_STATUS.get(app.Status__c) : STAGE_SUBMITTED;
        Boolean closed = stage == STAGE_WON || stage == STAGE_LOST;
        Opportunity opp = new Opportunity(
            Name = ((String.isBlank(person) ? app.Name : person) + ' – ' + (String.isBlank(app.Product_Name__c) ? 'Loan' : app.Product_Name__c)).left(120),
            AccountId = accountId,
            Amount = stage == STAGE_WON && app.Approved_Amount__c != null ? app.Approved_Amount__c : app.Requested_Amount__c,
            StageName = stage,
            CloseDate = closed ? Date.today() : Date.today().addDays(30),
            OwnerId = ownerFor(app.OwnerId),
            LeadSource = String.isBlank(app.Lead__r?.LeadSource) ? 'Web' : app.Lead__r.LeadSource,
            Description = 'Loan application ' + app.Name
                + (stage == STAGE_LOST && String.isNotBlank(app.Rejection_Reason__c) ? '\nRejected: ' + app.Rejection_Reason__c : '')
        );
        Database.insert(opp, AccessLevel.SYSTEM_MODE);
        return opp.Id;
    }

    // ---------- Keeping the Opportunity and Lead in step ----------

    private static void syncOpportunities(List<ApplicationForm> forms) {
        if (forms.isEmpty()) {
            return;
        }
        Set<Id> oppIds = new Set<Id>();
        for (ApplicationForm f : forms) {
            oppIds.add(f.OpportunityId);
        }
        Map<Id, Opportunity> opps = new Map<Id, Opportunity>([
            SELECT Id, StageName, OwnerId, Description, AccountId, Account.OwnerId, Account.CreatedById
            FROM Opportunity WHERE Id IN :oppIds WITH SYSTEM_MODE
        ]);
        Map<Id, Opportunity> oppUpdates = new Map<Id, Opportunity>();
        Map<Id, Account> accountUpdates = new Map<Id, Account>();
        for (ApplicationForm f : forms) {
            Opportunity current = opps.get(f.OpportunityId);
            if (current == null) {
                continue;
            }
            Opportunity o = new Opportunity(Id = current.Id);
            Boolean touched = false;
            String stage = STAGE_BY_STATUS.get(f.Status__c);
            if (stage != null && stage != current.StageName) {
                o.StageName = stage;
                touched = true;
                if (stage == STAGE_WON) {
                    o.Amount = f.Approved_Amount__c != null ? f.Approved_Amount__c : f.Requested_Amount__c;
                    o.CloseDate = Date.today();
                } else if (stage == STAGE_LOST) {
                    o.CloseDate = Date.today();
                    if (String.isNotBlank(f.Rejection_Reason__c)) {
                        o.Description = ((current.Description == null ? '' : current.Description + '\n')
                            + 'Rejected: ' + f.Rejection_Reason__c).left(32000);
                    }
                }
            }
            if (f.OwnerId != null && f.OwnerId.getSObjectType() == User.SObjectType) {
                if (current.OwnerId != f.OwnerId) {
                    o.OwnerId = f.OwnerId;
                    touched = true;
                }
                // The customer follows its advisor until someone assigns it by hand.
                if (current.AccountId != null && current.Account.OwnerId == current.Account.CreatedById
                        && current.Account.OwnerId != f.OwnerId) {
                    accountUpdates.put(current.AccountId, new Account(Id = current.AccountId, OwnerId = f.OwnerId));
                }
            }
            if (touched) {
                oppUpdates.put(o.Id, o);
            }
        }
        Database.update(oppUpdates.values(), AccessLevel.SYSTEM_MODE);
        Database.update(accountUpdates.values(), AccessLevel.SYSTEM_MODE);
    }

    private static void syncLeadStatuses(Map<Id, String> statusByLead) {
        if (statusByLead.isEmpty()) {
            return;
        }
        List<Lead> updates = new List<Lead>();
        for (Lead l : [SELECT Id, Status FROM Lead WHERE Id IN :statusByLead.keySet() AND IsConverted = false WITH SYSTEM_MODE]) {
            String target = statusByLead.get(l.Id);
            // Only the automatic statuses move; a status a person set by hand (Nurturing, Unqualified) stays.
            if (l.Status != target && (l.Status == null || AUTO_LEAD_STATUSES.contains(l.Status))) {
                updates.add(new Lead(Id = l.Id, Status = target));
            }
        }
        Database.update(updates, AccessLevel.SYSTEM_MODE);
    }

    // ---------- Lead page ----------

    /** "Convert" on the Optima Lead page: customer + Opportunity for its latest application, or just the customer. */
    public static Id convertLead(Id leadId) {
        Lead l = [SELECT Id, IsConverted, ConvertedAccountId, Latest_Application__c, OwnerId, FirstName, LastName, Email
                  FROM Lead WHERE Id = :leadId WITH SYSTEM_MODE];
        if (l.IsConverted) {
            return l.ConvertedAccountId;
        }
        List<ApplicationForm> apps = [
            SELECT Id FROM ApplicationForm WHERE Lead__c = :leadId WITH SYSTEM_MODE ORDER BY CreatedDate DESC LIMIT 1
        ];
        if (!apps.isEmpty()) {
            return ensureCustomer(apps[0].Id);
        }
        String email = l.Email == null ? null : l.Email.trim().toLowerCase();
        List<Account> matches = email == null ? new List<Account>() : [
            SELECT Id, PersonContactId FROM Account WHERE IsPersonAccount = true AND PersonEmail = :email
            WITH SYSTEM_MODE ORDER BY CreatedDate ASC LIMIT 1
        ];
        Id owner = ownerFor(l.OwnerId);
        Account customer = matches.isEmpty() ? newPersonAccount(l.FirstName, l.LastName, email, owner) : matches[0];
        mergeLead(leadId, customer, owner);
        return customer.Id;
    }

    // ---------- helpers ----------

    /** Records must be owned by a person: the application's user owner, otherwise whoever runs this. */
    private static Id ownerFor(Id ownerId) {
        if (ownerId != null && ownerId.getSObjectType() == User.SObjectType) {
            List<User> u = [SELECT Id FROM User WHERE Id = :ownerId AND IsActive = true WITH SYSTEM_MODE];
            if (!u.isEmpty()) {
                return ownerId;
            }
        }
        return UserInfo.getUserId();
    }

    private static String convertedStatus() {
        return [SELECT ApiName FROM LeadStatus WHERE IsConverted = true ORDER BY SortOrder LIMIT 1].ApiName;
    }

    private static Id personAccountRecordType() {
        return [SELECT Id FROM RecordType WHERE SobjectType = 'Account' AND IsPersonType = true AND IsActive = true LIMIT 1].Id;
    }

    private static String label(Schema.SObjectField field, String value) {
        if (String.isBlank(value)) {
            return null;
        }
        for (Schema.PicklistEntry e : field.getDescribe().getPicklistValues()) {
            if (e.getValue() == value) {
                return e.getLabel();
            }
        }
        return value.replace('_', ' ');
    }

    private static Boolean put(SObject record, Schema.SObjectField field, String value) {
        if (String.isBlank(value)) {
            return false;
        }
        record.put(field, value.trim());
        return true;
    }
}