/**
 * Posts to #loan-review when an ApplicationForm status changes, whoever makes the change
 * (agent, review screen or a manual edit). Called from ApplicationFormTrigger.
 *
 * - Messages are queued and only sent if the save commits.
 * - A notification problem is logged and never blocks or rolls back the save.
 * - Only the applicant's name is shared; no identity or contact data.
 * - Without sharing: website submissions run as the site guest user, who can't see applicant records.
 */
public without sharing class ApplicationFormSlackNotifier {

    private static final String CHANNEL = 'LOAN_REVIEW';

    // Record Id + status already notified in this transaction, so a re-fired trigger doesn't post twice.
    private static final Set<String> SENT = new Set<String>();

    @TestVisible private static Boolean forceFailure = false;

    public static void handle(List<ApplicationForm> records, Map<Id, ApplicationForm> oldMap) {
        try {
            List<ApplicationForm> changed = new List<ApplicationForm>();
            Set<Id> applicantIds = new Set<Id>();
            for (ApplicationForm app : records) {
                String previous = oldMap == null ? null : oldMap.get(app.Id).Status__c;
                if (app.Status__c == previous || messageFor(app, previous) == null) {
                    continue;
                }
                if (!SENT.add(app.Id + ':' + app.Status__c)) {
                    continue;
                }
                changed.add(app);
                if (app.Primary_Applicant__c != null) {
                    applicantIds.add(app.Primary_Applicant__c);
                }
            }
            if (changed.isEmpty()) {
                return;
            }
            if (forceFailure) {
                throw new SlackNotificationService.SlackNotificationException('Forced failure for test');
            }
            if (Limits.getQueueableJobs() >= Limits.getLimitQueueableJobs()) {
                System.debug(LoggingLevel.ERROR, 'Slack notifications skipped: no queueable jobs left in this transaction.');
                return;
            }

            Map<Id, Applicant> applicants = new Map<Id, Applicant>([
                SELECT Id, FirstName, LastName FROM Applicant WHERE Id IN :applicantIds WITH SYSTEM_MODE
            ]);

            List<SlackNotificationService.Notification> notifications = new List<SlackNotificationService.Notification>();
            for (ApplicationForm app : changed) {
                String previous = oldMap == null ? null : oldMap.get(app.Id).Status__c;
                notifications.add(build(app, messageFor(app, previous), applicants.get(app.Primary_Applicant__c)));
            }
            SlackNotificationService.notify(notifications);
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Slack notification not sent: ' + e.getMessage());
        }
    }

    private class Message {
        SlackNotificationService.Status style;
        String title;
        String detailLabel;
        String detail;

        Message(SlackNotificationService.Status style, String title, String detailLabel, String detail) {
            this.style = style;
            this.title = title;
            this.detailLabel = detailLabel;
            this.detail = detail;
        }
    }

    // Statuses not listed here (Registered, In Progress, Under Review) send nothing.
    private static Message messageFor(ApplicationForm app, String previousStatus) {
        switch on app.Status__c {
            when 'Submitted' {
                return previousStatus == 'More Information Required'
                    ? new Message(SlackNotificationService.Status.INFO, 'Loan Application Resubmitted',
                        'Requested items', app.Information_Requested__c)
                    : new Message(SlackNotificationService.Status.INFO, 'New Loan Application Submitted',
                        'Requested amount', requestText(app));
            }
            when 'Pending Manager Approval' {
                return new Message(SlackNotificationService.Status.INFO, 'Loan Application Ready for Manager Approval',
                    'Loan Officer comments', app.Officer_Comments__c);
            }
            when 'Approved' {
                return new Message(SlackNotificationService.Status.SUCCESS, 'Loan Application Approved',
                    'Approved amount', LoanAgentService.amount(app.Approved_Amount__c));
            }
            when 'Rejected' {
                return new Message(SlackNotificationService.Status.ERROR, 'Loan Application Rejected',
                    'Rejection reason', app.Rejection_Reason__c);
            }
            when 'More Information Required' {
                return new Message(SlackNotificationService.Status.WARNING, 'Additional Information Required',
                    'Requested', app.Information_Requested__c);
            }
            when else {
                return null;
            }
        }
    }

    // "8,000 · 36 months"
    private static String requestText(ApplicationForm app) {
        String text = LoanAgentService.amount(app.Requested_Amount__c);
        if (app.Term_Months__c != null) {
            text += ' · ' + app.Term_Months__c.intValue() + ' months';
        }
        return text;
    }

    private static SlackNotificationService.Notification build(ApplicationForm app, Message m, Applicant applicant) {
        String applicantName = applicant == null ? null : String.join(new List<String>{
            applicant.FirstName == null ? '' : applicant.FirstName,
            applicant.LastName == null ? '' : applicant.LastName
        }, ' ').trim();

        SlackNotificationService.Notification n = new SlackNotificationService.Notification(CHANNEL, m.style, m.title)
            .addField('Application', app.Name)
            .addField('Applicant', applicantName)
            .addField('Product', app.Product_Name__c)
            .addField('Status', app.Status__c);
        // Submissions come from the applicant, so there is no reviewer yet.
        if (app.Status__c != 'Submitted') {
            n.addField('Reviewed by', UserInfo.getName());
        }
        if (String.isNotBlank(m.detail) && m.detail != '-') {
            n.addField(m.detailLabel, m.detail);
        }
        return addButtons(n, app);
    }

    /** Link buttons that open the application, and the right decision dialog, in Salesforce. */
    @TestVisible
    private static SlackNotificationService.Notification addButtons(SlackNotificationService.Notification n, ApplicationForm app) {
        n.addButton('Open application', actionUrl(app.Id, null), app.Status__c == 'Submitted' ? 'primary' : null);
        switch on app.Status__c {
            when 'Submitted' {
                n.addButton('Request info', actionUrl(app.Id, 'requestInfo'), null);
            }
            when 'Pending Manager Approval' {
                n.addButton('Approve', actionUrl(app.Id, 'approve'), 'primary');
                n.addButton('Reject', actionUrl(app.Id, 'reject'), 'danger');
                n.addButton('Request info', actionUrl(app.Id, 'requestInfo'), null);
            }
        }
        return n;
    }

    /** Lightning record URL; c__action opens that dialog on the Optima application page. */
    @TestVisible
    private static String actionUrl(Id appId, String action) {
        String url = URL.getOrgDomainUrl().toExternalForm() + '/lightning/r/ApplicationForm/' + appId + '/view';
        return action == null ? url : url + '?c__action=' + action;
    }
}