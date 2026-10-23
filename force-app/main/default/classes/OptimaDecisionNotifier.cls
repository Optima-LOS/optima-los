/**
 * Emails the applicant the outcome of a review (build guide 7.9 / Appendix C):
 * - Approved: the approval letter with amount, installment, rates, fee and conditions. Rates and fees come
 *   from the product's Product_Policy__mdt through LoanScheduleService.
 * - Rejected: a polite not-approved notice. The internal rejection reason stays internal.
 * Runs after the status change commits (Queueable), like OptimaMoreInfoNotifier, so it never blocks the decision.
 * Approval emails carry the approval letter PDF (OptimaApprovalLetterController), and a copy is saved in the
 * application's files. Rendering a page counts as a callout, hence Database.AllowsCallouts and rendering before any DML.
 * Without sharing: the reviewer may not see the applicant record or the website settings.
 */
public without sharing class OptimaDecisionNotifier implements Queueable, Database.AllowsCallouts {

    public static final String STATUS_APPROVED = 'Approved';
    public static final String STATUS_REJECTED = 'Rejected';

    private final Set<Id> applicationIds;

    public OptimaDecisionNotifier(Set<Id> applicationIds) {
        this.applicationIds = applicationIds;
    }

    /** Trigger entry point: applications that just moved to Approved or Rejected. */
    public static void handle(List<ApplicationForm> forms, Map<Id, ApplicationForm> oldMap) {
        if (oldMap == null) {
            return;
        }
        Set<Id> ids = new Set<Id>();
        for (ApplicationForm form : forms) {
            ApplicationForm before = oldMap.get(form.Id);
            if ((form.Status__c == STATUS_APPROVED || form.Status__c == STATUS_REJECTED)
                    && before != null && before.Status__c != form.Status__c) {
                ids.add(form.Id);
            }
        }
        if (ids.isEmpty()) {
            return;
        }
        if (Limits.getQueueableJobs() >= Limits.getLimitQueueableJobs()) {
            System.debug(LoggingLevel.ERROR, 'Decision email skipped: no queueable jobs left.');
            return;
        }
        System.enqueueJob(new OptimaDecisionNotifier(ids));
    }

    public void execute(QueueableContext context) {
        send(applicationIds);
    }

    /** Sends the approval or rejection email for each application. Returns how many were sent. */
    public static Integer send(Set<Id> ids) {
        Integer sent = 0;
        List<ApplicationForm> forms = [
            SELECT Id, Name, Status__c, Product_Name__c, Product__r.Name_ES__c, Product_Code__c, Preferred_Language__c,
                Requested_Amount__c, Approved_Amount__c, Term_Months__c,
                Primary_Applicant__r.Email, Primary_Applicant__r.FirstName
            FROM ApplicationForm
            WHERE Id IN :ids AND Status__c IN (:STATUS_APPROVED, :STATUS_REJECTED)
            WITH SYSTEM_MODE
        ];
        Map<Id, Blob> letters = renderLetters(forms);
        List<ContentVersion> copies = new List<ContentVersion>();
        for (ApplicationForm form : forms) {
            String language = OptimaPortalService.normalizeLanguage(form.Preferred_Language__c);
            Messaging.EmailFileAttachment letter;
            if (letters.containsKey(form.Id)) {
                String fileName = OptimaApprovalLetterController.fileName(form.Name, language);
                letter = new Messaging.EmailFileAttachment();
                letter.setFileName(fileName);
                letter.setContentType('application/pdf');
                letter.setBody(letters.get(form.Id));
                copies.add(new ContentVersion(Title = fileName.removeEnd('.pdf'), PathOnClient = fileName,
                    VersionData = letters.get(form.Id), FirstPublishLocationId = form.Id));
            }
            String email = form.Primary_Applicant__r?.Email;
            if (String.isBlank(email)) {
                continue;
            }
            String product = language == 'es' && String.isNotBlank(form.Product__r?.Name_ES__c)
                ? form.Product__r.Name_ES__c : form.Product_Name__c;
            Boolean ok = form.Status__c == STATUS_APPROVED
                ? OptimaEmailService.sendApprovalNotice(email, form.Primary_Applicant__r.FirstName, form.Name,
                    product, terms(form, language), language, letter)
                : OptimaEmailService.sendRejectionNotice(email, form.Primary_Applicant__r.FirstName, form.Name,
                    product, language);
            if (ok) {
                sent++;
            }
        }
        saveCopies(copies);
        return sent;
    }

    /** Approval letter PDFs by application. A letter that fails to render is skipped; its email still goes out. */
    private static Map<Id, Blob> renderLetters(List<ApplicationForm> forms) {
        Map<Id, Blob> letters = new Map<Id, Blob>();
        for (ApplicationForm form : forms) {
            if (form.Status__c != STATUS_APPROVED) {
                continue;
            }
            try {
                letters.put(form.Id, OptimaApprovalLetterController.render(form.Id));
            } catch (Exception e) {
                System.debug(LoggingLevel.ERROR, 'Approval letter not rendered for ' + form.Name + ': ' + e.getMessage());
            }
        }
        return letters;
    }

    /** Saves each letter in the application's files; a failed save never affects the emails already sent. */
    private static void saveCopies(List<ContentVersion> copies) {
        if (copies.isEmpty()) {
            return;
        }
        for (Database.SaveResult result : Database.insert(copies, false, AccessLevel.SYSTEM_MODE)) {
            if (!result.isSuccess()) {
                System.debug(LoggingLevel.ERROR, 'Approval letter not saved: ' + result.getErrors());
            }
        }
    }

    @TestVisible
    private static OptimaEmailService.ApprovalTerms terms(ApplicationForm form, String language) {
        OptimaEmailService.ApprovalTerms t = new OptimaEmailService.ApprovalTerms();
        t.requestedAmount = form.Requested_Amount__c;
        t.approvedAmount = form.Approved_Amount__c != null ? form.Approved_Amount__c : form.Requested_Amount__c;
        t.termMonths = form.Term_Months__c == null ? null : form.Term_Months__c.intValue();
        Product_Policy__mdt policy = LoanScheduleService.policyFor(form.Product_Code__c);
        if (policy != null) {
            t.conditions = language == 'es' ? policy.Conditions_ES__c : policy.Conditions_EN__c;
            t.validityDays = policy.Offer_Validity_Days__c == null ? null : policy.Offer_Validity_Days__c.intValue();
            try {
                t.schedule = LoanScheduleService.forProduct(form.Product_Code__c, t.approvedAmount, t.termMonths);
            } catch (LoanScheduleService.ScheduleException e) {
                // The email still goes out with the amount and term; only the schedule lines are left out.
                System.debug(LoggingLevel.WARN, 'No schedule for ' + form.Name + ': ' + e.getMessage());
            }
        }
        return t;
    }
}