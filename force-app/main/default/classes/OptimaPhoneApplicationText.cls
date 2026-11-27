/**
 * Texts a phone caller the link to continue the application Opti just created for them on the call.
 *
 * The register/verify actions know the call only by the Twilio Call ID that the phone line gave Opti at the start of
 * the call. The number to text is read back from Twilio for that call, never taken from the conversation, so a chat
 * user cannot make Optima text an arbitrary number. Runs as a queueable because the application is inserted in the
 * same transaction and a callout cannot follow uncommitted work.
 */
public with sharing class OptimaPhoneApplicationText implements Queueable, Database.AllowsCallouts {
    private static final Pattern CALL_SID = Pattern.compile('CA[0-9a-fA-F]{32}');

    private final String callSid;
    private final String applicationNumber;
    private final String link;
    private final String language;

    public OptimaPhoneApplicationText(String callSid, String applicationNumber, String link, String language) {
        this.callSid = callSid;
        this.applicationNumber = applicationNumber;
        this.link = link;
        this.language = language;
    }

    /** The Call ID cleaned up, or null when it doesn't look like a Twilio call (so the request isn't from the phone line). */
    public static String cleanCallSid(String value) {
        String trimmed = value == null ? '' : value.trim();
        return CALL_SID.matcher(trimmed).matches() ? trimmed : null;
    }

    /** Queues the text. Never throws: the application already exists and the email carries the same link. */
    public static void enqueue(String callSid, String applicationNumber, String link, String language) {
        String sid = cleanCallSid(callSid);
        if (sid == null) {
            return;
        }
        try {
            System.enqueueJob(new OptimaPhoneApplicationText(sid, applicationNumber, link, language));
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Optima phone application text not queued: ' + e.getMessage());
        }
    }

    public void execute(QueueableContext context) {
        try {
            send();
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Optima phone application text for ' + callSid + ' failed: ' + e.getMessage());
        }
    }

    @TestVisible
    private String send() {
        Optima_Phone_Setting__c setting = Optima_Phone_Setting__c.getOrgDefaults();
        OptimaTwilioClient.CallInfo call = OptimaTwilioClient.getCall(setting.Twilio_Account_Sid__c, callSid);
        String toNumber = call.customerNumber();
        String fromNumber = String.isNotBlank(setting.Sms_From_Number__c) ? setting.Sms_From_Number__c.trim() : call.optimaNumber();
        return OptimaTwilioClient.sendSms(setting.Twilio_Account_Sid__c, toNumber, fromNumber, text(applicationNumber, link, language));
    }

    @TestVisible
    private static String text(String applicationNumber, String link, String language) {
        if (language == 'es') {
            return 'Optima: tu solicitud ' + applicationNumber + ' está creada. Complétala aquí: ' + link;
        }
        return 'Optima: your application ' + applicationNumber + ' is started. Finish it here: ' + link;
    }
}
