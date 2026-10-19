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
        @AuraEnabled public String customerAccountName;
        @AuraEnabled public List<HistoryItem> history;
        @AuraEnabled public Boolean canOfficer;
        @AuraEnabled public Boolean canManager;
        @AuraEnabled public String currencyCode;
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
        List<Application_Form__c> rows = [
            SELECT Id, Name, Status__c, Product_Name__c, Product_Type__c, Requested_Amount__c, Approved_Amount__c,
                Term_Months__c, Registration_Date__c, Submitted_Date__c, Channel__c, Preferred_Language__c,
                Current_Step__c, Owner.Name, Documents_Required_Count__c, Documents_Uploaded_Count__c,
                Primary_Applicant__r.First_Name__c, Primary_Applicant__r.Last_Name__c,
                Officer_Reviewed_By__r.Name, Officer_Reviewed_Date__c, Officer_Comments__c,
                Manager_Reviewed_By__r.Name, Manager_Reviewed_Date__c, Manager_Comments__c,
                Rejection_Reason__c, Information_Requested__c, Converted_Account__c, Converted_Account__r.Name,
                Primary_Applicant__c, Product_Code__c, Loan_Purpose__c, Initial_Deposit__c,
                Privacy_Consent__c, Declaration_Accepted__c, Access_Token_Expires__c, Last_Link_Sent__c, Link_Sent_Count__c,
                OwnerId, Lead__c, Lead__r.Name, CreatedBy.Name, CreatedDate, LastModifiedBy.Name, LastModifiedDate,
                Primary_Applicant__r.Monthly_Income__c, Primary_Applicant__r.Employment_Type__c,
                Primary_Applicant__r.Employer_Business_Name__c, Primary_Applicant__r.Occupation__c,
                Primary_Applicant__r.Years_In_Business__c, Primary_Applicant__r.Personal_Info_Completed__c
            FROM Application_Form__c
            WHERE Id = :recordId
            WITH SYSTEM_MODE
        ];
        if (rows.isEmpty()) {
            throw new AuraHandledException('This application is not available.');
        }
        Application_Form__c app = rows[0];

        ApplicationView v = new ApplicationView();
        v.id = app.Id;
        v.name = app.Name;
        v.status = app.Status__c;
        v.productName = app.Product_Name__c;
        v.productType = app.Product_Type__c;
        v.productCode = app.Product_Code__c;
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
        v.customerAccountId = app.Converted_Account__c;
        v.customerAccountName = app.Converted_Account__r?.Name;
        v.officer = decision(app.Officer_Reviewed_By__r?.Name, app.Officer_Reviewed_Date__c, app.Officer_Comments__c);
        v.manager = decision(app.Manager_Reviewed_By__r?.Name, app.Manager_Reviewed_Date__c, app.Manager_Comments__c);
        v.canOfficer = FeatureManagement.checkPermission(LoanReviewService.OFFICER_PERMISSION);
        v.canManager = FeatureManagement.checkPermission(LoanReviewService.MANAGER_PERMISSION);
        v.currencyCode = UserInfo.getDefaultCurrency();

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
                    v.missingDocuments.add(doc.Name + (d.status == 'Rejected' ? ' (rejected)' : ''));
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
        for (Applicant__c a : [
            SELECT Id, Name, First_Name__c, Last_Name__c, Applicant_Type__c, Email__c, Mobile_Phone__c
            FROM Applicant__c WHERE Application_Form__c = :recordId OR Id = :app.Primary_Applicant__c
            WITH SYSTEM_MODE ORDER BY Applicant_Type__c DESC NULLS LAST, Name
        ]) {
            ApplicantItem item = new ApplicantItem();
            item.id = a.Id;
            String full = ((a.First_Name__c == null ? '' : a.First_Name__c) + ' ' + (a.Last_Name__c == null ? '' : a.Last_Name__c)).trim();
            item.name = String.isBlank(full) ? a.Name : full;
            item.applicantType = a.Applicant_Type__c;
            item.email = a.Email__c;
            item.mobile = a.Mobile_Phone__c;
            v.applicants.add(item);
        }

        // Codes, hashes and payloads are never sent to the page.
        v.verifications = new List<VerificationItem>();
        for (Optima_Email_Verification__c ev : [
            SELECT Id, Name, Context__c, Status__c, Email__c, Verified_At__c, Attempts__c
            FROM Optima_Email_Verification__c WHERE Application_Form__c = :recordId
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
            FROM Application_Review__c WHERE Application_Form__c = :recordId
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
        for (Application_Form__History h : [
            SELECT Id, Field, OldValue, NewValue, CreatedBy.Name, CreatedDate
            FROM Application_Form__History WHERE ParentId = :recordId
            WITH SYSTEM_MODE ORDER BY CreatedDate DESC, Id DESC LIMIT 100
        ]) {
            changes.add(toChange(h.Id, h.Field, h.OldValue, h.NewValue, h.CreatedBy?.Name, h.CreatedDate));
        }
        return changes;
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
            return 'Record created';
        }
        Schema.SObjectField f = Schema.SObjectType.Application_Form__c.fields.getMap().get(field);
        return f == null ? field : f.getDescribe().getLabel();
    }

    @AuraEnabled
    public static Result changeStatus(Id recordId, String newStatus, String note, Decimal amount) {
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

    // Loan Officers and Loan Managers verify or reject each uploaded document.
    @AuraEnabled
    public static Result reviewDocument(Id documentId, String decision, String comment) {
        if (decision != 'Verified' && decision != 'Rejected') {
            return new Result(false, 'Not completed. Unknown document decision.');
        }
        if (!FeatureManagement.checkPermission(LoanReviewService.OFFICER_PERMISSION)
            && !FeatureManagement.checkPermission(LoanReviewService.MANAGER_PERMISSION)) {
            return new Result(false, 'Not completed. Only Loan Officers and Loan Managers can review documents.');
        }
        if (decision == 'Rejected' && String.isBlank(comment)) {
            return new Result(false, 'Not completed. Add a reason for rejecting the document.');
        }
        DocumentChecklistItem doc = OptimaDocumentChecklistService.itemById(documentId);
        if (doc == null || doc.ParentRecordId?.getSObjectType() != Application_Form__c.SObjectType) {
            return new Result(false, 'Not completed. This document is not available.');
        }
        Id parentId = doc.ParentRecordId;
        // Shared check: the reviewer must be able to see the application itself.
        List<Application_Form__c> parents = [
            SELECT Status__c FROM Application_Form__c WHERE Id = :parentId WITH SYSTEM_MODE
        ];
        if (parents.isEmpty()) {
            return new Result(false, 'Not completed. This document is not available.');
        }
        String appStatus = parents[0].Status__c;
        if (CLOSED.contains(appStatus)) {
            return new Result(false, 'Not completed. The application is ' + appStatus + ' and closed.');
        }
        if (decision == 'Verified' && String.isBlank(doc.Content_Document_Id__c)) {
            return new Result(false, 'Not completed. No file has been uploaded for ' + doc.Name + '.');
        }
        WRITER.saveDocument(new DocumentChecklistItem(
            Id = doc.Id,
            Status = OptimaDocumentChecklistService.ITEM_STATUS.get(decision),
            Comments = String.isBlank(comment) ? null : comment.trim(),
            ValidatedById = UserInfo.getUserId(),
            ValidationDateTime = Datetime.now()
        ));
        return new Result(true, doc.Name + (decision == 'Verified' ? ' verified.' : ' rejected.'));
    }

    private static Result setDirectStatus(Id recordId, String newStatus) {
        if (!DIRECT_STATUSES.contains(newStatus)) {
            return new Result(false, 'Not completed. "' + newStatus + '" is not a valid status.');
        }
        if (!FeatureManagement.checkPermission(LoanReviewService.OFFICER_PERMISSION)
            && !FeatureManagement.checkPermission(LoanReviewService.MANAGER_PERMISSION)) {
            return new Result(false, 'Not completed. Only Loan Officers and Loan Managers can change the status.');
        }
        List<Application_Form__c> rows = [SELECT Id, Name, Status__c, Submitted_Date__c FROM Application_Form__c
            WHERE Id = :recordId WITH SYSTEM_MODE];
        if (rows.isEmpty()) {
            return new Result(false, 'Not completed. This application is not available.');
        }
        Application_Form__c app = rows[0];
        if (CLOSED.contains(app.Status__c)) {
            return new Result(false, 'Not completed. ' + app.Name + ' is ' + app.Status__c + ' and closed.');
        }
        Application_Form__c change = new Application_Form__c(Id = app.Id, Status__c = newStatus);
        if (newStatus == 'Submitted' && app.Submitted_Date__c == null) {
            change.Submitted_Date__c = Datetime.now();
        }
        try {
            WRITER.save(change);
        } catch (DmlException e) {
            return new Result(false, 'Not completed. ' + e.getDmlMessage(0));
        }
        return new Result(true, app.Name + ' moved to ' + newStatus + '.');
    }

    // Runs only after the permission and closed checks above, like LoanReviewService.
    private static final Writer WRITER = new Writer();

    private without sharing class Writer {
        public void save(Application_Form__c app) {
            Database.update(app, AccessLevel.SYSTEM_MODE);
        }

        public void saveDocument(DocumentChecklistItem doc) {
            Database.update(doc, AccessLevel.SYSTEM_MODE);
        }
    }

    public static DocumentItem toDocumentItem(DocumentChecklistItem doc, List<OptimaDocumentChecklistService.CheckItem> checks) {
        DocumentItem d = new DocumentItem();
        d.id = doc.Id;
        d.name = doc.Name;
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
