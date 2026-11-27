/**
 * Backs the optimaApplicationRecord component on the Application Form record page.
 *
 * Status changes from the path:
 * - Review decisions (Pending Manager Approval, Approved, Rejected, More Information Required)
 *   go through LoanReviewService, so role checks, history and Slack messages always apply.
 * - Other statuses are set directly, but only by a Loan Officer or Loan Manager, and never on
 *   a closed (Approved or Rejected) application.
 */
public with sharing class OptimaApplicationRecordController {

    private static final List<String> DIRECT_STATUSES = new List<String>{
        'Registered', 'In Progress', 'Submitted', 'Under Review'
    };
    private static final Set<String> CLOSED = new Set<String>{ 'Approved', 'Rejected' };

    public class ApplicationView {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String status;
        @AuraEnabled public String productName;
        @AuraEnabled public String productType;
        @AuraEnabled public String productCode;
        @AuraEnabled public Id productId;
        @AuraEnabled public String loanPurpose;
        @AuraEnabled public Decimal initialDeposit;
        @AuraEnabled public Boolean privacyConsent;
        @AuraEnabled public Boolean declarationAccepted;
        @AuraEnabled public Datetime linkExpires;
        @AuraEnabled public Datetime lastLinkSent;
        @AuraEnabled public Decimal linkSentCount;
        @AuraEnabled public String ownerId;
        @AuraEnabled public String leadId;
        @AuraEnabled public String leadName;
        @AuraEnabled public String primaryApplicantId;
        @AuraEnabled public String createdByName;
        @AuraEnabled public Datetime createdDate;
        @AuraEnabled public String lastModifiedByName;
        @AuraEnabled public Datetime lastModifiedDate;
        @AuraEnabled public Decimal borrowerIncome;
        @AuraEnabled public String borrowerEmploymentType;
        @AuraEnabled public String borrowerEmployer;
        @AuraEnabled public String borrowerOccupation;
        @AuraEnabled public Decimal borrowerYearsInBusiness;
        @AuraEnabled public Boolean borrowerProfileComplete;
        @AuraEnabled public Boolean emailVerified;
        @AuraEnabled public String applicantName;
        @AuraEnabled public Decimal requestedAmount;
        @AuraEnabled public Decimal approvedAmount;
        @AuraEnabled public Decimal termMonths;
        @AuraEnabled public Datetime registeredDate;
        @AuraEnabled public Datetime submittedDate;
        @AuraEnabled public String channel;
        @AuraEnabled public String language;
        @AuraEnabled public String currentStep;
        @AuraEnabled public String ownerName;
        @AuraEnabled public Integer documentsRequired;
        @AuraEnabled public Integer documentsUploaded;
        @AuraEnabled public List<String> missingDocuments;
        @AuraEnabled public List<DocumentItem> documents;
        @AuraEnabled public List<ApplicantItem> applicants;
        @AuraEnabled public List<VerificationItem> verifications;
        @AuraEnabled public Decision officer;
        @AuraEnabled public Decision manager;
        @AuraEnabled public String rejectionReason;
        @AuraEnabled public String informationRequested;
        @AuraEnabled public String customerAccountId;
        @AuraEnabled public String customerName;
        @AuraEnabled public Id opportunityId;
        @AuraEnabled public String opportunityName;
        @AuraEnabled public String opportunityStage;
        @AuraEnabled public Decimal opportunityAmount;
        @AuraEnabled public Boolean opportunityWon;
        @AuraEnabled public Boolean opportunityClosed;
        @AuraEnabled public String customerAccountName;
        @AuraEnabled public List<HistoryItem> history;
        @AuraEnabled public Boolean canOfficer;
        @AuraEnabled public Boolean canManager;
        @AuraEnabled public String currencyCode;
        @AuraEnabled public String creditGrade;
        @AuraEnabled public String creditCategory;
        @AuraEnabled public Decimal repaymentCapacity;
        @AuraEnabled public String creditOutcome;
        @AuraEnabled public String creditFetchedBy;
        @AuraEnabled public Datetime creditFetchedDate;
    }

    public class Decision {
        @AuraEnabled public String reviewer;
        @AuraEnabled public Datetime reviewedDate;
        @AuraEnabled public String comments;
    }

    public class VerificationItem {
        @AuraEnabled public String id;
        @AuraEnabled public String name;
        @AuraEnabled public String context;
        @AuraEnabled public String status;
        @AuraEnabled public String email;
        @AuraEnabled public Datetime verifiedAt;
        @AuraEnabled public Decimal attempts;
    }

    public class ApplicantItem {
        @AuraEnabled public String id;
        @AuraEnabled public String name;
        @AuraEnabled public String applicantType;
        @AuraEnabled public String email;
        @AuraEnabled public String mobile;
    }

    public class DocumentItem {
        @AuraEnabled public String id;
        @AuraEnabled public String name;
        @AuraEnabled public String status;
        @AuraEnabled public Boolean required;
        @AuraEnabled public String fileName;
        @AuraEnabled public String contentDocumentId;
        @AuraEnabled public Datetime uploadedDate;
        @AuraEnabled public String reviewerComments;
        @AuraEnabled public String fileType;
        @AuraEnabled public String latestVersionId;
        @AuraEnabled public String code;
        @AuraEnabled public String validatedBy;
        @AuraEnabled public Datetime validatedDate;
        @AuraEnabled public List<OptimaDocumentChecklistService.CheckItem> checks;
    }

    public class HistoryItem {
        @AuraEnabled public String id;
        @AuraEnabled public String action;
        @AuraEnabled public String stage;
        @AuraEnabled public String newStatus;
        @AuraEnabled public String reviewer;
        @AuraEnabled public Datetime reviewedDate;
        @AuraEnabled public String comments;
    }

    public class Result {
        @AuraEnabled public Boolean success;
        @AuraEnabled public String message;

        Result(Boolean success, String message) {
            this.success = success;
            this.message = message;
        }
    }

    @AuraEnabled
    public static ApplicationView getApplication(Id recordId) {
        List<ApplicationForm> rows = [
            SELECT Id, Name, Status__c, Product_Name__c, Product__r.Name_ES__c, Product_Type__c, Requested_Amount__c, Approved_Amount__c,
                Term_Months__c, Registration_Date__c, Submitted_Date__c, Channel__c, Preferred_Language__c,
                Current_Step__c, Owner.Name,
                Primary_Applicant__r.FirstName, Primary_Applicant__r.LastName,
                Officer_Reviewed_By__r.Name, Officer_Reviewed_Date__c, Officer_Comments__c,
                Manager_Reviewed_By__r.Name, Manager_Reviewed_Date__c, Manager_Comments__c,
                Rejection_Reason__c, Information_Requested__c, AccountId, Account.Name,
                OpportunityId, Opportunity.Name, Opportunity.StageName, Opportunity.Amount, Opportunity.IsWon, Opportunity.IsClosed,
                Primary_Applicant__c, Product_Code__c, Product__c, Loan_Purpose__c, Initial_Deposit__c,
                Privacy_Consent__c, Declaration_Accepted__c, Access_Token_Expires__c, Last_Link_Sent__c, Link_Sent_Count__c,
                OwnerId, Lead__c, Lead__r.Name, CreatedBy.Name, CreatedDate, LastModifiedBy.Name, LastModifiedDate,
                Primary_Applicant__r.Monthly_Income__c, toLabel(Primary_Applicant__r.Employment_Type__c),
                Primary_Applicant__r.Employer_Business_Name__c, Primary_Applicant__r.Occupation__c,
                Primary_Applicant__r.Years_In_Business__c, Primary_Applicant__r.Personal_Info_Completed__c,
                Credit_Grade__c, Credit_Category__c, Repayment_Capacity__c, Credit_Grade_Outcome__c,
                Credit_Grade_Fetched_By__r.Name, Credit_Grade_Fetched_Date__c
            FROM ApplicationForm
            WHERE Id = :recordId
            WITH SYSTEM_MODE
        ];
        if (rows.isEmpty()) {
            throw new AuraHandledException(OptimaLosI18n.t('This application is not available.', 'Esta solicitud no está disponible.'));
        }
        ApplicationForm app = rows[0];

        ApplicationView v = new ApplicationView();
        v.id = app.Id;
        v.name = app.Name;
        v.status = app.Status__c;
        v.productName = OptimaLosI18n.productName(app.Product_Name__c, app.Product__r?.Name_ES__c);
        v.productType = app.Product_Type__c;
        v.productCode = app.Product_Code__c;
        v.productId = productFor(app.Product__c, app.Product_Code__c);
        v.loanPurpose = app.Loan_Purpose__c;
        v.initialDeposit = app.Initial_Deposit__c;
        v.privacyConsent = app.Privacy_Consent__c;
        v.declarationAccepted = app.Declaration_Accepted__c;
        v.linkExpires = app.Access_Token_Expires__c;
        v.lastLinkSent = app.Last_Link_Sent__c;
        v.linkSentCount = app.Link_Sent_Count__c;
        v.ownerId = app.OwnerId;
        v.leadId = app.Lead__c;
        v.leadName = app.Lead__r?.Name;
        v.primaryApplicantId = app.Primary_Applicant__c;
        v.createdByName = app.CreatedBy?.Name;
        v.createdDate = app.CreatedDate;
        v.lastModifiedByName = app.LastModifiedBy?.Name;
        v.lastModifiedDate = app.LastModifiedDate;
        v.borrowerIncome = app.Primary_Applicant__r?.Monthly_Income__c;
        v.borrowerEmploymentType = app.Primary_Applicant__r?.Employment_Type__c;
        v.borrowerEmployer = app.Primary_Applicant__r?.Employer_Business_Name__c;
        v.borrowerOccupation = app.Primary_Applicant__r?.Occupation__c;
        v.borrowerYearsInBusiness = app.Primary_Applicant__r?.Years_In_Business__c;
        v.borrowerProfileComplete = app.Primary_Applicant__r?.Personal_Info_Completed__c == true;
        v.applicantName = LoanAgentService.applicantName(app);
        v.requestedAmount = app.Requested_Amount__c;
        v.approvedAmount = app.Approved_Amount__c;
        v.termMonths = app.Term_Months__c;
        v.registeredDate = app.Registration_Date__c;
        v.submittedDate = app.Submitted_Date__c;
        v.channel = app.Channel__c;
        v.language = app.Preferred_Language__c == 'es' ? 'Spanish' : app.Preferred_Language__c == 'en' ? 'English' : app.Preferred_Language__c;
        v.currentStep = app.Current_Step__c;
        v.ownerName = app.Owner?.Name;
        v.rejectionReason = app.Rejection_Reason__c;
        v.informationRequested = app.Information_Requested__c;
        v.customerAccountId = app.AccountId;
        v.customerName = app.Account?.Name;
        v.opportunityId = app.OpportunityId;
        v.opportunityName = app.Opportunity?.Name;
        v.opportunityStage = app.Opportunity?.StageName;
        v.opportunityAmount = app.Opportunity?.Amount;
        v.opportunityWon = app.Opportunity?.IsWon == true;
        v.opportunityClosed = app.Opportunity?.IsClosed == true;
        v.customerAccountName = app.Account?.Name;
        v.officer = decision(app.Officer_Reviewed_By__r?.Name, app.Officer_Reviewed_Date__c, app.Officer_Comments__c);
        v.manager = decision(app.Manager_Reviewed_By__r?.Name, app.Manager_Reviewed_Date__c, app.Manager_Comments__c);
        v.canOfficer = FeatureManagement.checkPermission(LoanReviewService.OFFICER_PERMISSION);
        v.canManager = FeatureManagement.checkPermission(LoanReviewService.MANAGER_PERMISSION);
        v.currencyCode = 'USD'; // El Salvador uses US dollars
        v.creditGrade = app.Credit_Grade__c;
        v.creditCategory = app.Credit_Category__c;
        v.repaymentCapacity = app.Repayment_Capacity__c;
        v.creditOutcome = app.Credit_Grade_Outcome__c;
        v.creditFetchedBy = app.Credit_Grade_Fetched_By__r?.Name;
        v.creditFetchedDate = app.Credit_Grade_Fetched_Date__c;

        v.missingDocuments = new List<String>();
        v.documents = new List<DocumentItem>();
        v.documentsRequired = 0;
        v.documentsUploaded = 0;
        List<DocumentChecklistItem> items = OptimaDocumentChecklistService.itemsForApplication(recordId);
        Map<Id, List<OptimaDocumentChecklistService.CheckItem>> checks =
            OptimaDocumentChecklistService.checksFor(items, app.Primary_Applicant__c);
        for (DocumentChecklistItem doc : items) {
            DocumentItem d = toDocumentItem(doc, checks.get(doc.Id));
            v.documents.add(d);
            if (doc.IsRequired) {
                v.documentsRequired++;
                if (d.status == 'Uploaded' || d.status == 'Verified') {
                    v.documentsUploaded++;
                }
                if (d.status == 'Pending' || d.status == 'Rejected') {
                    v.missingDocuments.add(d.name + (d.status == 'Rejected' ? OptimaLosI18n.t(' (rejected)', ' (rechazado)') : ''));
                }
            }
        }

        // File type and latest version for previews in the verification workspace.
        Set<Id> fileIds = new Set<Id>();
        for (DocumentItem d : v.documents) {
            Id fileId = toId(d.contentDocumentId);
            if (fileId != null) {
                fileIds.add(fileId);
            }
        }
        if (!fileIds.isEmpty()) {
            Map<Id, ContentDocument> files = new Map<Id, ContentDocument>([
                SELECT Id, FileType, LatestPublishedVersionId FROM ContentDocument WHERE Id IN :fileIds WITH SYSTEM_MODE
            ]);
            for (DocumentItem d : v.documents) {
                ContentDocument file = files.get(toId(d.contentDocumentId));
                if (file != null) {
                    d.fileType = file.FileType;
                    d.latestVersionId = file.LatestPublishedVersionId;
                }
            }
        }

        v.applicants = new List<ApplicantItem>();
        for (Applicant a : [
            SELECT Id, Name, FirstName, LastName, Role, Email, Phone
            FROM Applicant WHERE ApplicationFormId = :recordId OR Id = :app.Primary_Applicant__c
            WITH SYSTEM_MODE ORDER BY Role DESC NULLS LAST, Name
        ]) {
            ApplicantItem item = new ApplicantItem();
            item.id = a.Id;
            String full = ((a.FirstName == null ? '' : a.FirstName) + ' ' + (a.LastName == null ? '' : a.LastName)).trim();
            item.name = String.isBlank(full) ? a.Name : full;
            item.applicantType = a.Role;
            item.email = a.Email;
            item.mobile = a.Phone;
            v.applicants.add(item);
        }

        // Codes, hashes and payloads are never sent to the page.
        v.verifications = new List<VerificationItem>();
        for (Optima_Email_Verification__c ev : [
            SELECT Id, Name, Context__c, Status__c, Email__c, Verified_At__c, Attempts__c
            FROM Optima_Email_Verification__c WHERE Application__c = :recordId
            WITH SYSTEM_MODE ORDER BY CreatedDate DESC LIMIT 10
        ]) {
            VerificationItem item = new VerificationItem();
            item.id = ev.Id;
            item.name = ev.Name;
            item.context = ev.Context__c;
            item.status = ev.Status__c;
            item.email = ev.Email__c;
            item.verifiedAt = ev.Verified_At__c;
            item.attempts = ev.Attempts__c;
            v.verifications.add(item);
        }
        v.emailVerified = false;
        for (VerificationItem item : v.verifications) {
            if (item.status == 'Verified') {
                v.emailVerified = true;
            }
        }

        v.history = new List<HistoryItem>();
        for (Application_Review__c r : [
            SELECT Id, Action__c, Review_Stage__c, New_Status__c, Reviewed_By__r.Name, Reviewed_Date__c, Comments__c
            FROM Application_Review__c WHERE Application__c = :recordId
            WITH SYSTEM_MODE ORDER BY Reviewed_Date__c DESC NULLS LAST LIMIT 5
        ]) {
            HistoryItem h = new HistoryItem();
            h.id = r.Id;
            h.action = r.Action__c;
            h.stage = r.Review_Stage__c;
            h.newStatus = r.New_Status__c;
            h.reviewer = r.Reviewed_By__r?.Name;
            h.reviewedDate = r.Reviewed_Date__c;
            h.comments = r.Comments__c;
            v.history.add(h);
        }
        return v;
    }

    public class FieldChange {
        @AuraEnabled public String id;
        @AuraEnabled public String field;
        @AuraEnabled public String fieldLabel;
        @AuraEnabled public String oldValue;
        @AuraEnabled public String newValue;
        @AuraEnabled public String userName;
        @AuraEnabled public Datetime changedDate;
    }

    // Field history for the Related tab, newest first. Identity-related fields are never tracked here.
    @AuraEnabled
    public static List<FieldChange> getHistory(Id recordId) {
        List<FieldChange> changes = new List<FieldChange>();
        for (ApplicationFormHistory h : [
            SELECT Id, Field, OldValue, NewValue, CreatedBy.Name, CreatedDate
            FROM ApplicationFormHistory WHERE ApplicationFormId = :recordId
            WITH SYSTEM_MODE ORDER BY CreatedDate DESC, Id DESC LIMIT 100
        ]) {
            changes.add(toChange(h.Id, h.Field, h.OldValue, h.NewValue, h.CreatedBy?.Name, h.CreatedDate));
        }
        return changes;
    }

    public class EmailItem {
        @AuraEnabled public Id id;
        @AuraEnabled public String subject;
        @AuraEnabled public String fromAddress;
        @AuraEnabled public String toAddress;
        @AuraEnabled public Datetime messageDate;
        @AuraEnabled public Boolean incoming;
        @AuraEnabled public Boolean hasHtml;
    }

    // Emails logged against the application, newest first, for the Emails card. Bodies load one at a time with getEmailBody.
    @AuraEnabled
    public static List<EmailItem> getEmails(Id recordId) {
        List<EmailItem> items = new List<EmailItem>();
        if (!canRead(recordId)) {
            return items;
        }
        for (EmailMessage m : [
            SELECT Id, Subject, FromAddress, FromName, ToAddress, MessageDate, Incoming, HtmlBody
            FROM EmailMessage WHERE RelatedToId = :recordId
            WITH SYSTEM_MODE ORDER BY MessageDate DESC, Id DESC LIMIT 50
        ]) {
            EmailItem e = new EmailItem();
            e.id = m.Id;
            e.subject = m.Subject;
            e.fromAddress = String.isBlank(m.FromAddress) ? m.FromName : m.FromAddress;
            e.toAddress = m.ToAddress;
            e.messageDate = m.MessageDate;
            e.incoming = m.Incoming;
            e.hasHtml = String.isNotBlank(m.HtmlBody);
            items.add(e);
        }
        return items;
    }

    // HTML body of one email (plain text wrapped in <pre> when there is no HTML), for the preview frame.
    @AuraEnabled
    public static String getEmailBody(Id emailId) {
        List<EmailMessage> messages = [
            SELECT RelatedToId, HtmlBody, TextBody FROM EmailMessage WHERE Id = :emailId WITH SYSTEM_MODE LIMIT 1
        ];
        if (messages.isEmpty() || !canRead(messages[0].RelatedToId)) {
            return null;
        }
        EmailMessage m = messages[0];
        if (String.isNotBlank(m.HtmlBody)) {
            return m.HtmlBody;
        }
        return '<pre style="margin:0;padding:16px;font-family:Arial,sans-serif;font-size:14px;line-height:22px;white-space:pre-wrap;">' +
            (m.TextBody == null ? '' : m.TextBody.escapeHtml4()) + '</pre>';
    }

    // Emails are read in system mode (many are logged by the guest user), so the user must be able to see the application.
    private static Boolean canRead(Id recordId) {
        return recordId != null &&
            ![SELECT Id FROM ApplicationForm WHERE Id = :recordId WITH USER_MODE LIMIT 1].isEmpty();
    }

    @TestVisible
    private static FieldChange toChange(String id, String field, Object oldValue, Object newValue, String userName, Datetime changedDate) {
        FieldChange c = new FieldChange();
        c.id = id;
        c.field = field;
        c.fieldLabel = labelFor(field);
        c.oldValue = oldValue == null ? null : String.valueOf(oldValue);
        c.newValue = newValue == null ? null : String.valueOf(newValue);
        c.userName = userName;
        c.changedDate = changedDate;
        return c;
    }

    @TestVisible
    private static String labelFor(String field) {
        if (field == 'created') {
            return OptimaLosI18n.t('Record created', 'Registro creado');
        }
        Schema.SObjectField f = Schema.SObjectType.ApplicationForm.fields.getMap().get(field);
        return f == null ? field : f.getDescribe().getLabel();
    }

    @AuraEnabled
    public static Result changeStatus(Id recordId, String newStatus, String note, Decimal amount) {
        // The record page shows these messages, so they follow the user's language (agent and Slack keep English).
        LoanReviewService.localizeMessages = true;
        LoanReviewService.Outcome outcome;
        switch on newStatus {
            when 'Pending Manager Approval' {
                outcome = LoanReviewService.approveForManagerReview(recordId, note);
            }
            when 'Approved' {
                outcome = LoanReviewService.finalApprove(recordId, amount, note);
            }
            when 'Rejected' {
                outcome = LoanReviewService.reject(recordId, note);
            }
            when 'More Information Required' {
                outcome = LoanReviewService.requestMoreInformation(recordId, note);
            }
            when else {
                return setDirectStatus(recordId, newStatus);
            }
        }
        return new Result(outcome.success, outcome.message);
    }

    // ---------- Credit grade ----------

    public static final String CREDIT_GRADE_STATUS = 'Under Review';

    /** Fetch Credit Grade button: grades the application (CreditGradeService) and saves the result. Under Review only. */
    @AuraEnabled
    public static Result fetchCreditGrade(Id recordId) {
        List<ApplicationForm> rows = [
            SELECT Id, Status__c, Requested_Amount__c, Term_Months__c, Primary_Applicant__r.Monthly_Income__c
            FROM ApplicationForm WHERE Id = :recordId WITH SYSTEM_MODE
        ];
        if (rows.isEmpty()) {
            return new Result(false, notAvailable());
        }
        ApplicationForm app = rows[0];
        if (app.Status__c != CREDIT_GRADE_STATUS) {
            return new Result(false, OptimaLosI18n.t(
                'Not completed. A credit grade can only be fetched while the application is {0}.',
                'No completado. La calificación crediticia solo se puede consultar mientras la solicitud está {0}.',
                new List<Object>{ OptimaLosI18n.valueLabel(CREDIT_GRADE_STATUS) }));
        }
        CreditGradeService.Evaluation ev;
        try {
            ev = CreditGradeService.evaluate(app.Requested_Amount__c, app.Term_Months__c,
                app.Primary_Applicant__r?.Monthly_Income__c);
        } catch (CreditGradeService.CreditGradeException e) {
            return new Result(false, notCompleted(e.getMessage()));
        }
        Database.update(new ApplicationForm(
            Id = app.Id,
            Credit_Grade__c = ev.grade,
            Credit_Category__c = ev.category,
            Repayment_Capacity__c = ev.capacity,
            Credit_Grade_Outcome__c = ev.outcome,
            Credit_Grade_Fetched_By__c = UserInfo.getUserId(),
            Credit_Grade_Fetched_Date__c = Datetime.now()
        ), AccessLevel.SYSTEM_MODE);
        return new Result(true, OptimaLosI18n.t(
            'Credit grade {0} ({1}): category {2}, repayment capacity {3}%.',
            'Calificación crediticia {0} ({1}): categoría {2}, capacidad de pago {3}%.',
            new List<Object>{ ev.grade, gradeOutcomeLabel(ev.outcome), ev.category, String.valueOf(ev.capacity) }));
    }

    /** Display label for Credit_Grade_Outcome__c (the stored value stays English). */
    @TestVisible
    private static String gradeOutcomeLabel(String outcome) {
        if (!OptimaLosI18n.isSpanish()) {
            return outcome;
        }
        switch on outcome {
            when 'Eligible' { return 'Elegible'; }
            when 'Refer' { return 'Referir'; }
            when 'Decline' { return 'No elegible'; }
            when else { return outcome; }
        }
    }

    private static String notCompleted(String reason) {
        return OptimaLosI18n.t('Not completed. {0}', 'No completado. {0}', new List<Object>{ reason });
    }

    private static String notAvailable() {
        return OptimaLosI18n.t('Not completed. This application is not available.',
            'No completado. Esta solicitud no está disponible.');
    }

    /** The Product2 record behind the application: the lookup, or the product with the same code (older applications). */
    private static Id productFor(Id productId, String productCode) {
        if (productId != null || String.isBlank(productCode)) {
            return productId;
        }
        List<Product2> products = [SELECT Id FROM Product2 WHERE ProductCode = :productCode WITH USER_MODE ORDER BY IsActive DESC LIMIT 1];
        return products.isEmpty() ? null : products[0].Id;
    }

    // ---------- Change owner ----------

    public class OwnerOption {
        @AuraEnabled public Id id;
        @AuraEnabled public String label;
        @AuraEnabled public String detail;
        @AuraEnabled public Boolean isQueue;
    }

    private static final List<String> OWNER_QUEUES = new List<String>{ 'Optima_Loan_Review', 'Optima_Manager_Approval' };

    /** Who can own an application: the two review queues, then every active loan officer and loan manager. */
    @AuraEnabled
    public static List<OwnerOption> getOwnerOptions() {
        List<OwnerOption> options = new List<OwnerOption>();
        for (Group q : [
            SELECT Id, Name, DeveloperName FROM Group
            WHERE Type = 'Queue' AND DeveloperName IN :OWNER_QUEUES
            WITH SYSTEM_MODE ORDER BY DeveloperName DESC
        ]) {
            OwnerOption o = new OwnerOption();
            o.id = q.Id;
            o.label = q.Name;
            o.detail = q.DeveloperName == 'Optima_Loan_Review'
                ? OptimaLosI18n.t('Queue · waiting for a loan officer', 'Cola · en espera de un oficial de crédito')
                : OptimaLosI18n.t('Queue · waiting for a loan manager', 'Cola · en espera de un gerente de crédito');
            o.isQueue = true;
            options.add(o);
        }
        Map<Id, Set<String>> roles = new Map<Id, Set<String>>();
        for (PermissionSetAssignment psa : [
            SELECT AssigneeId, PermissionSet.Name FROM PermissionSetAssignment
            WHERE PermissionSet.Name IN ('Optima_Loan_Officer', 'Optima_Loan_Manager') AND Assignee.IsActive = true
            WITH SYSTEM_MODE
        ]) {
            if (!roles.containsKey(psa.AssigneeId)) {
                roles.put(psa.AssigneeId, new Set<String>());
            }
            roles.get(psa.AssigneeId).add(psa.PermissionSet.Name == 'Optima_Loan_Manager'
                ? OptimaLosI18n.t('Loan manager', 'Gerente de crédito')
                : OptimaLosI18n.t('Loan officer', 'Oficial de crédito'));
        }
        for (User u : [SELECT Id, Name FROM User WHERE Id IN :roles.keySet() WITH SYSTEM_MODE ORDER BY Name]) {
            OwnerOption o = new OwnerOption();
            o.id = u.Id;
            o.label = u.Name;
            List<String> r = new List<String>(roles.get(u.Id));
            r.sort();
            o.detail = String.join(r, ' · ');
            o.isQueue = false;
            options.add(o);
        }
        return options;
    }

    /** Hands the application to another officer, manager or queue. Recorded in the review history. */
    @AuraEnabled
    public static Result changeOwner(Id recordId, Id ownerId, String note) {
        Boolean officer = FeatureManagement.checkPermission(LoanReviewService.OFFICER_PERMISSION);
        Boolean manager = FeatureManagement.checkPermission(LoanReviewService.MANAGER_PERMISSION);
        if (!officer && !manager) {
            return new Result(false, OptimaLosI18n.t('Only loan officers and loan managers can change the owner.',
                'Solo los oficiales de crédito y los gerentes de crédito pueden cambiar el responsable.'));
        }
        String newOwnerName;
        for (OwnerOption o : getOwnerOptions()) {
            if (o.id == ownerId) {
                newOwnerName = o.label;
            }
        }
        if (newOwnerName == null) {
            return new Result(false, OptimaLosI18n.t('Choose a loan officer, loan manager or review queue.',
                'Elija un oficial de crédito, un gerente de crédito o una cola de revisión.'));
        }
        // User mode read: the person must be able to see the application.
        List<ApplicationForm> rows = [SELECT Id, Name, Status__c, OwnerId, Owner.Name FROM ApplicationForm WHERE Id = :recordId WITH USER_MODE];
        if (rows.isEmpty()) {
            return new Result(false, OptimaLosI18n.t('Application not found, or you do not have access to it.',
                'No se encontró la solicitud o no tiene acceso a ella.'));
        }
        ApplicationForm app = rows[0];
        if (app.OwnerId == ownerId) {
            return new Result(false, OptimaLosI18n.t('{0} is already owned by {1}.', '{1} ya es responsable de {0}.',
                new List<Object>{ app.Name, newOwnerName }));
        }
        Savepoint sp = Database.setSavepoint();
        try {
            Database.update(new ApplicationForm(Id = app.Id, OwnerId = ownerId), AccessLevel.SYSTEM_MODE);
            String change = 'Owner: ' + app.Owner.Name + ' → ' + newOwnerName;
            Database.insert(new Application_Review__c(
                Application__c = app.Id,
                Review_Stage__c = manager && !officer ? 'Loan Manager' : 'Loan Officer',
                Action__c = 'Owner Changed',
                Previous_Status__c = app.Status__c,
                New_Status__c = app.Status__c,
                Comments__c = String.isBlank(note) ? change : change + '\n' + note.trim(),
                Reviewed_By__c = UserInfo.getUserId(),
                Reviewed_Date__c = Datetime.now()
            ), AccessLevel.SYSTEM_MODE);
            return new Result(true, OptimaLosI18n.t('{0} now belongs to {1}.', '{0} ahora está asignada a {1}.',
                new List<Object>{ app.Name, newOwnerName }));
        } catch (Exception e) {
            Database.rollback(sp);
            return new Result(false, e instanceof DmlException ? ((DmlException) e).getDmlMessage(0) : e.getMessage());
        }
    }

    // Loan Officers and Loan Managers verify or reject each uploaded document.
    @AuraEnabled
    public static Result reviewDocument(Id documentId, String decision, String comment) {
        if (decision != 'Verified' && decision != 'Rejected') {
            return new Result(false, OptimaLosI18n.t('Not completed. Unknown document decision.',
                'No completado. Decisión de documento desconocida.'));
        }
        if (!FeatureManagement.checkPermission(LoanReviewService.OFFICER_PERMISSION)
            && !FeatureManagement.checkPermission(LoanReviewService.MANAGER_PERMISSION)) {
            return new Result(false, OptimaLosI18n.t('Not completed. Only Loan Officers and Loan Managers can review documents.',
                'No completado. Solo los oficiales de crédito y los gerentes de crédito pueden revisar documentos.'));
        }
        if (decision == 'Rejected' && String.isBlank(comment)) {
            return new Result(false, OptimaLosI18n.t('Not completed. Add a reason for rejecting the document.',
                'No completado. Indique un motivo para rechazar el documento.'));
        }
        DocumentChecklistItem doc = OptimaDocumentChecklistService.itemById(documentId);
        if (doc == null || doc.ParentRecordId?.getSObjectType() != ApplicationForm.SObjectType) {
            return new Result(false, documentNotAvailable());
        }
        Id parentId = doc.ParentRecordId;
        // Shared check: the reviewer must be able to see the application itself.
        List<ApplicationForm> parents = [
            SELECT Status__c FROM ApplicationForm WHERE Id = :parentId WITH SYSTEM_MODE
        ];
        if (parents.isEmpty()) {
            return new Result(false, documentNotAvailable());
        }
        String appStatus = parents[0].Status__c;
        if (CLOSED.contains(appStatus)) {
            return new Result(false, OptimaLosI18n.t('Not completed. The application is {0} and closed.',
                'No completado. La solicitud está {0} y cerrada.', new List<Object>{ OptimaLosI18n.valueLabel(appStatus) }));
        }
        if (decision == 'Verified' && String.isBlank(doc.Content_Document_Id__c)) {
            return new Result(false, OptimaLosI18n.t('Not completed. No file has been uploaded for {0}.',
                'No completado. No se ha cargado ningún archivo para {0}.', new List<Object>{ doc.Name }));
        }
        WRITER.saveDocument(new DocumentChecklistItem(
            Id = doc.Id,
            Status = OptimaDocumentChecklistService.ITEM_STATUS.get(decision),
            Comments = String.isBlank(comment) ? null : comment.trim(),
            ValidatedById = UserInfo.getUserId(),
            ValidationDateTime = Datetime.now()
        ));
        return new Result(true, decision == 'Verified'
            ? OptimaLosI18n.t('{0} verified.', '{0}: verificado.', new List<Object>{ doc.Name })
            : OptimaLosI18n.t('{0} rejected.', '{0}: rechazado.', new List<Object>{ doc.Name }));
    }

    private static String documentNotAvailable() {
        return OptimaLosI18n.t('Not completed. This document is not available.',
            'No completado. Este documento no está disponible.');
    }

    private static Result setDirectStatus(Id recordId, String newStatus) {
        if (!DIRECT_STATUSES.contains(newStatus)) {
            return new Result(false, OptimaLosI18n.t('Not completed. "{0}" is not a valid status.',
                'No completado. "{0}" no es un estado válido.', new List<Object>{ newStatus }));
        }
        if (!FeatureManagement.checkPermission(LoanReviewService.OFFICER_PERMISSION)
            && !FeatureManagement.checkPermission(LoanReviewService.MANAGER_PERMISSION)) {
            return new Result(false, OptimaLosI18n.t('Not completed. Only Loan Officers and Loan Managers can change the status.',
                'No completado. Solo los oficiales de crédito y los gerentes de crédito pueden cambiar el estado.'));
        }
        List<ApplicationForm> rows = [SELECT Id, Name, Status__c, Submitted_Date__c FROM ApplicationForm
            WHERE Id = :recordId WITH SYSTEM_MODE];
        if (rows.isEmpty()) {
            return new Result(false, notAvailable());
        }
        ApplicationForm app = rows[0];
        if (CLOSED.contains(app.Status__c)) {
            return new Result(false, OptimaLosI18n.t('Not completed. {0} is {1} and closed.',
                'No completado. {0} está {1} y cerrada.',
                new List<Object>{ app.Name, OptimaLosI18n.valueLabel(app.Status__c) }));
        }
        ApplicationForm change = new ApplicationForm(Id = app.Id, Status__c = newStatus);
        if (newStatus == 'Submitted' && app.Submitted_Date__c == null) {
            change.Submitted_Date__c = Datetime.now();
        }
        try {
            WRITER.save(change);
        } catch (DmlException e) {
            return new Result(false, notCompleted(e.getDmlMessage(0)));
        }
        return new Result(true, OptimaLosI18n.t('{0} moved to {1}.', '{0} pasó a {1}.',
            new List<Object>{ app.Name, OptimaLosI18n.valueLabel(newStatus) }));
    }

    // Runs only after the permission and closed checks above, like LoanReviewService.
    private static final Writer WRITER = new Writer();

    private without sharing class Writer {
        public void save(ApplicationForm app) {
            Database.update(app, AccessLevel.SYSTEM_MODE);
        }

        public void saveDocument(DocumentChecklistItem doc) {
            Database.update(doc, AccessLevel.SYSTEM_MODE);
        }
    }

    public static DocumentItem toDocumentItem(DocumentChecklistItem doc, List<OptimaDocumentChecklistService.CheckItem> checks) {
        DocumentItem d = new DocumentItem();
        d.id = doc.Id;
        d.name = OptimaLosI18n.t(doc.Name, doc.Product_Document__r?.Name_ES__c); // Spanish name from the product document, when set
        d.code = doc.Document_Code__c;
        d.status = OptimaDocumentChecklistService.uiStatus(doc.Status);
        d.required = doc.IsRequired;
        d.fileName = doc.File_Name__c;
        d.contentDocumentId = doc.Content_Document_Id__c;
        d.uploadedDate = doc.Uploaded_Date__c;
        d.reviewerComments = doc.Comments;
        d.validatedBy = doc.ValidatedBy?.Name;
        d.validatedDate = doc.ValidationDateTime;
        d.checks = checks == null ? new List<OptimaDocumentChecklistService.CheckItem>() : checks;
        return d;
    }

    private static Id toId(String value) {
        try {
            return String.isBlank(value) ? null : Id.valueOf(value);
        } catch (Exception e) {
            return null;
        }
    }

    private static Decision decision(String reviewer, Datetime reviewedDate, String comments) {
        if (reviewedDate == null) {
            return null;
        }
        Decision d = new Decision();
        d.reviewer = reviewer;
        d.reviewedDate = reviewedDate;
        d.comments = comments;
        return d;
    }
}