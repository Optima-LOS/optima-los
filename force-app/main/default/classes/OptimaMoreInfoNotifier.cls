/**
 * Emails the applicant when a reviewer asks for more information: what is needed, which documents
 * to upload again (with the reviewer's reason) and a fresh link to update the application.
 * Runs after the status change commits (Queueable), so the request never blocks the reviewer.
 * Without sharing: the reviewer may not see the applicant record or the website settings.
 */
public without sharing class OptimaMoreInfoNotifier implements Queueable {

    private final Set<Id> applicationIds;

    public OptimaMoreInfoNotifier(Set<Id> applicationIds) {
        this.applicationIds = applicationIds;
    }

    /** Trigger entry point: applications that just moved to More Information Required. */
    public static void handle(List<ApplicationForm> forms, Map<Id, ApplicationForm> oldMap) {
        if (oldMap == null) {
            return;
        }
        Set<Id> ids = new Set<Id>();
        for (ApplicationForm form : forms) {
            ApplicationForm before = oldMap.get(form.Id);
            if (form.Status__c == OptimaPortalService.STATUS_MORE_INFO && before != null && before.Status__c != form.Status__c) {
                ids.add(form.Id);
            }
        }
        if (ids.isEmpty()) {
            return;
        }
        if (Limits.getQueueableJobs() >= Limits.getLimitQueueableJobs()) {
            System.debug(LoggingLevel.ERROR, 'More-information email skipped: no queueable jobs left.');
            return;
        }
        System.enqueueJob(new OptimaMoreInfoNotifier(ids));
    }

    public void execute(QueueableContext context) {
        send(applicationIds);
    }

    /** Issues a new link and sends the email for each application. Returns how many were sent. */
    public static Integer send(Set<Id> ids) {
        Map<Id, ApplicationForm> forms = new Map<Id, ApplicationForm>([
            SELECT Id, Name, Status__c, Product_Name__c, Product__r.Name_ES__c, Preferred_Language__c, Information_Requested__c,
                Link_Sent_Count__c, Primary_Applicant__r.Email, Primary_Applicant__r.FirstName
            FROM ApplicationForm
            WHERE Id IN :ids AND Status__c = :OptimaPortalService.STATUS_MORE_INFO
            WITH SYSTEM_MODE
        ]);
        if (forms.isEmpty()) {
            return 0;
        }

        Map<Id, List<String>> docLines = new Map<Id, List<String>>();
        Map<Id, List<String>> docLinesEs = new Map<Id, List<String>>();
        for (DocumentChecklistItem doc : [
            SELECT ParentRecordId, Name, Status, IsRequired, Comments, Product_Document__r.Name_EN__c, Product_Document__r.Name_ES__c
            FROM DocumentChecklistItem
            WHERE ParentRecordId IN :forms.keySet() AND (Status = 'Rejected' OR (IsRequired = true AND Status = 'New'))
            WITH SYSTEM_MODE
            ORDER BY Sort_Order__c ASC NULLS LAST
        ]) {
            String en = String.isNotBlank(doc.Product_Document__r?.Name_EN__c) ? doc.Product_Document__r.Name_EN__c : doc.Name;
            String es = String.isNotBlank(doc.Product_Document__r?.Name_ES__c) ? doc.Product_Document__r.Name_ES__c : en;
            String reasonEn = doc.Status == 'Rejected' ? (String.isBlank(doc.Comments) ? ' (rejected)' : ': ' + doc.Comments) : ' (missing)';
            String reasonEs = doc.Status == 'Rejected' ? (String.isBlank(doc.Comments) ? ' (rechazado)' : ': ' + doc.Comments) : ' (pendiente)';
            if (!docLines.containsKey(doc.ParentRecordId)) {
                docLines.put(doc.ParentRecordId, new List<String>());
                docLinesEs.put(doc.ParentRecordId, new List<String>());
            }
            docLines.get(doc.ParentRecordId).add(en + reasonEn);
            docLinesEs.get(doc.ParentRecordId).add(es + reasonEs);
        }

        Map<Id, String> tokens = new Map<Id, String>();
        List<ApplicationForm> updates = new List<ApplicationForm>();
        for (ApplicationForm form : forms.values()) {
            if (String.isBlank(form.Primary_Applicant__r?.Email)) {
                continue;
            }
            ApplicationForm u = new ApplicationForm(Id = form.Id, Link_Sent_Count__c = form.Link_Sent_Count__c);
            tokens.put(form.Id, OptimaTokenService.applyNewToken(u));
            updates.add(u);
        }
        if (updates.isEmpty()) {
            return 0;
        }
        Database.update(updates, AccessLevel.SYSTEM_MODE);

        Integer sent = 0;
        for (ApplicationForm form : forms.values()) {
            if (!tokens.containsKey(form.Id)) {
                continue;
            }
            String language = OptimaPortalService.normalizeLanguage(form.Preferred_Language__c);
            String link = OptimaTokenService.buildApplicationUrl(tokens.get(form.Id), language, null, null);
            List<String> lines = language == 'es' ? docLinesEs.get(form.Id) : docLines.get(form.Id);
            Boolean ok = OptimaEmailService.sendMoreInformationRequest(
                form.Primary_Applicant__r.Email,
                form.Primary_Applicant__r.FirstName,
                form.Name,
                language == 'es' && String.isNotBlank(form.Product__r?.Name_ES__c) ? form.Product__r.Name_ES__c : form.Product_Name__c,
                form.Information_Requested__c,
                lines == null ? new List<String>() : lines,
                link,
                language
            );
            if (ok) {
                sent++;
            }
        }
        return sent;
    }
}