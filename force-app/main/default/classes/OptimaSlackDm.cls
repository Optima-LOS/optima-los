/**
 * Personal Slack messages (DMs) for the loan team. The person is found in Slack by the email on
 * their Salesforce user; when there is no match, no DM is sent (the channel post still goes out).
 *
 * - Assigned to you: someone else gives you an application.
 * - Documents uploaded / application resubmitted: the applicant acted on your application.
 * - Decision: the manager approved or rejected an application you sent for approval.
 *
 * Messages are queued (sent after the save commits) and never block or roll back the save.
 * Without sharing: website uploads run as the site guest user.
 */
public without sharing class OptimaSlackDm {

    private static final Set<String> IN_REVIEW = new Set<String>{
        'Submitted', 'Under Review', 'More Information Required', 'Pending Manager Approval'
    };
    // Application + event already messaged in this transaction (triggers can fire twice).
    private static final Set<String> SENT = new Set<String>();
    @TestVisible private static List<SlackNotificationService.Notification> lastQueued = new List<SlackNotificationService.Notification>();

    // ---------------------------------------------------------------- applications

    public static void handleApplications(List<ApplicationForm> forms, Map<Id, ApplicationForm> oldMap) {
        try {
            if (oldMap == null) {
                return;
            }
            Id me = UserInfo.getUserId();
            List<Pending> pending = new List<Pending>();
            for (ApplicationForm form : forms) {
                ApplicationForm before = oldMap.get(form.Id);
                if (before == null) {
                    continue;
                }
                Boolean ownerIsUser = form.OwnerId != null && form.OwnerId.getSObjectType() == User.SObjectType;

                Boolean resubmitted = before.Status__c == 'More Information Required' && form.Status__c == 'Submitted';
                // Someone else assigned it to this person (Omni-Channel accepts are made by the person themselves).
                if (ownerIsUser && form.OwnerId != before.OwnerId && form.OwnerId != me && IN_REVIEW.contains(form.Status__c)
                        && !resubmitted) {
                    pending.add(new Pending(form.Id, form.OwnerId, 'assigned'));
                }
                // Applicant sent the requested information back.
                if (ownerIsUser && resubmitted) {
                    pending.add(new Pending(form.Id, form.OwnerId, 'resubmitted'));
                }
                // Manager decided on an application this officer sent for approval.
                if ((form.Status__c == 'Approved' || form.Status__c == 'Rejected') && form.Status__c != before.Status__c
                        && before.Status__c == 'Pending Manager Approval'
                        && form.Officer_Reviewed_By__c != null && form.Officer_Reviewed_By__c != me) {
                    pending.add(new Pending(form.Id, form.Officer_Reviewed_By__c, form.Status__c == 'Approved' ? 'approved' : 'rejected'));
                }
            }
            send(pending, new Map<Id, List<String>>());
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Slack DM not sent: ' + e.getMessage());
        }
    }

    // ---------------------------------------------------------------- documents

    /** Applicant uploaded documents to an application someone is already working on. */
    public static void handleDocuments(List<DocumentChecklistItem> docs, Map<Id, DocumentChecklistItem> oldMap) {
        try {
            if (oldMap == null) {
                return;
            }
            Map<Id, List<String>> uploadsByApp = new Map<Id, List<String>>();
            for (DocumentChecklistItem doc : docs) {
                DocumentChecklistItem before = oldMap.get(doc.Id);
                if (before == null || doc.Status != 'Pending' || before.Status == 'Pending' || doc.ParentRecordId == null
                        || doc.ParentRecordId.getSObjectType() != ApplicationForm.SObjectType) {
                    continue;
                }
                if (!uploadsByApp.containsKey(doc.ParentRecordId)) {
                    uploadsByApp.put(doc.ParentRecordId, new List<String>());
                }
                uploadsByApp.get(doc.ParentRecordId).add(doc.Name);
            }
            if (uploadsByApp.isEmpty()) {
                return;
            }
            List<Pending> pending = new List<Pending>();
            for (ApplicationForm app : [
                SELECT Id, OwnerId, Status__c FROM ApplicationForm
                WHERE Id IN :uploadsByApp.keySet() AND Status__c IN :IN_REVIEW
                WITH SYSTEM_MODE
            ]) {
                if (app.OwnerId.getSObjectType() == User.SObjectType) {
                    pending.add(new Pending(app.Id, app.OwnerId, 'uploaded'));
                }
            }
            send(pending, uploadsByApp);
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Slack DM not sent: ' + e.getMessage());
        }
    }

    // ---------------------------------------------------------------- building

    private class Pending {
        Id appId;
        Id userId;
        String event;
        Pending(Id appId, Id userId, String event) {
            this.appId = appId;
            this.userId = userId;
            this.event = event;
        }
    }

    private static void send(List<Pending> pending, Map<Id, List<String>> uploads) {
        List<Pending> fresh = new List<Pending>();
        for (Pending p : pending) {
            if (SENT.add(p.appId + ':' + p.event + ':' + p.userId)) {
                fresh.add(p);
            }
        }
        if (fresh.isEmpty()) {
            return;
        }
        Set<Id> appIds = new Set<Id>();
        Set<Id> userIds = new Set<Id>();
        for (Pending p : fresh) {
            appIds.add(p.appId);
            userIds.add(p.userId);
        }
        Map<Id, ApplicationForm> apps = new Map<Id, ApplicationForm>([
            SELECT Id, Name, Status__c, Product_Name__c, Requested_Amount__c, Term_Months__c, Approved_Amount__c,
                Rejection_Reason__c, Manager_Reviewed_By__r.Name,
                Primary_Applicant__r.FirstName, Primary_Applicant__r.LastName
            FROM ApplicationForm WHERE Id IN :appIds WITH SYSTEM_MODE
        ]);
        Map<Id, User> users = new Map<Id, User>([SELECT Id, Email, IsActive FROM User WHERE Id IN :userIds WITH SYSTEM_MODE]);

        List<SlackNotificationService.Notification> messages = new List<SlackNotificationService.Notification>();
        for (Pending p : fresh) {
            ApplicationForm app = apps.get(p.appId);
            User u = users.get(p.userId);
            if (app == null || u == null || !u.IsActive || String.isBlank(u.Email)) {
                continue;
            }
            messages.add(build(p.event, app, uploads.get(p.appId)).toUser(u.Email));
        }
        lastQueued = messages;
        if (!messages.isEmpty() && Limits.getQueueableJobs() < Limits.getLimitQueueableJobs()) {
            SlackNotificationService.notify(messages);
        }
    }

    @TestVisible
    private static SlackNotificationService.Notification build(String event, ApplicationForm app, List<String> uploaded) {
        SlackNotificationService.Status style = SlackNotificationService.Status.INFO;
        String title;
        switch on event {
            when 'assigned' { title = 'Assigned to you: ' + app.Name; }
            when 'resubmitted' { title = 'Applicant sent the requested information: ' + app.Name; }
            when 'uploaded' { title = 'New document uploaded: ' + app.Name; }
            when 'approved' { title = 'Manager approved ' + app.Name; style = SlackNotificationService.Status.SUCCESS; }
            when else { title = 'Manager rejected ' + app.Name; style = SlackNotificationService.Status.ERROR; }
        }
        String applicant = ((app.Primary_Applicant__r?.FirstName == null ? '' : app.Primary_Applicant__r.FirstName) + ' '
            + (app.Primary_Applicant__r?.LastName == null ? '' : app.Primary_Applicant__r.LastName)).trim();
        SlackNotificationService.Notification n = new SlackNotificationService.Notification('LOAN_REVIEW', style, title)
            .addField('Applicant', applicant)
            .addField('Product', app.Product_Name__c)
            .addField('Request', amount(app.Requested_Amount__c) + (app.Term_Months__c == null ? '' : ' · ' + app.Term_Months__c.intValue() + ' months'))
            .addField('Status', app.Status__c);
        if (event == 'uploaded' && uploaded != null && !uploaded.isEmpty()) {
            n.addField('Documents', String.join(uploaded, ', '));
        }
        if (event == 'approved') {
            n.addField('Approved amount', amount(app.Approved_Amount__c));
            n.addField('Decided by', app.Manager_Reviewed_By__r?.Name);
        }
        if (event == 'rejected') {
            n.addField('Reason', app.Rejection_Reason__c);
            n.addField('Decided by', app.Manager_Reviewed_By__r?.Name);
        }
        return n.addButton('Open application', URL.getOrgDomainUrl().toExternalForm() + '/lightning/r/ApplicationForm/' + app.Id + '/view',
            event == 'approved' || event == 'rejected' ? null : 'primary');
    }

    private static String amount(Decimal value) {
        return value == null ? '-' : '$' + String.valueOf(value.setScale(0)).reverse().replaceAll('(\\d{3})(?=\\d)', '$1,').reverse();
    }
}
