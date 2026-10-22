/**
 * Records a sent applicant email in the Activity timeline of its ApplicationForm, as a sent EmailMessage
 * (Salesforce adds the completed Email task that the timeline shows). Runs in system mode because many
 * emails go out from the website guest user. Logging never throws: a failure is debugged and the email
 * and the user's action carry on.
 */
public without sharing class OptimaEmailActivity {
    private static final String STATUS_SENT = '3';
    private static final Integer MAX_BODY = 131072;
    private static final Integer MAX_SUBJECT = 3000;

    /** Logs one sent email against the application with this number (ApplicationForm.Name). */
    public static Id logSent(String applicationNumber, String toAddress, String subject, String htmlBody, String textBody) {
        return logSent(findApplicationId(applicationNumber), toAddress, subject, htmlBody, textBody);
    }

    /** Logs one sent email against this application. Returns the EmailMessage Id, or null when nothing was logged. */
    public static Id logSent(Id applicationId, String toAddress, String subject, String htmlBody, String textBody) {
        if (applicationId == null) {
            return null;
        }
        try {
            Optima_Portal_Setting__mdt settings = OptimaPortalService.getSettings();
            EmailMessage message = new EmailMessage(
                RelatedToId = applicationId,
                Status = STATUS_SENT,
                Incoming = false,
                MessageDate = Datetime.now(),
                ToAddress = toAddress,
                FromName = String.isBlank(settings?.Sender_Name__c) ? 'Optima' : settings.Sender_Name__c,
                Subject = subject?.abbreviate(MAX_SUBJECT),
                TextBody = textBody?.abbreviate(MAX_BODY),
                HtmlBody = htmlBody?.abbreviate(MAX_BODY)
            );
            String fromAddress = settings?.Org_Wide_Email_Address__c;
            if (String.isNotBlank(fromAddress)) {
                message.FromAddress = fromAddress.trim();
            }
            Database.SaveResult result = Database.insert(message, false, AccessLevel.SYSTEM_MODE);
            if (result.isSuccess()) {
                return result.getId();
            }
            System.debug(LoggingLevel.ERROR, 'Optima email activity not logged: ' + result.getErrors());
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Optima email activity failed: ' + e.getMessage());
        }
        return null;
    }

    @TestVisible
    private static Id findApplicationId(String applicationNumber) {
        if (String.isBlank(applicationNumber)) {
            return null;
        }
        try {
            String name = applicationNumber.trim();
            List<ApplicationForm> forms = [SELECT Id FROM ApplicationForm WHERE Name = :name WITH SYSTEM_MODE LIMIT 1];
            return forms.isEmpty() ? null : forms[0].Id;
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Optima email activity failed: ' + e.getMessage());
            return null;
        }
    }
}
