/**
 * Waits for a phone call to end, then texts the caller the one-time survey link.
 *
 * Each run asks Twilio for the call's status. While the call is still going it queues the next check
 * (1, 1, 2, 3, 5 then 10 minutes later). Once the call is over it sends the text, in the caller's language,
 * unless the call was too short or didn't connect. Works for every call, including test calls started from
 * the Twilio console, so nothing has to be set up on the Twilio number.
 */
public without sharing class OptimaPhoneSurveySender implements Queueable, Database.AllowsCallouts {
    /** Minutes to wait before each check. Six checks reach about 22 minutes after the call started. */
    @TestVisible
    private static final List<Integer> WAIT_MINUTES = new List<Integer>{ 1, 1, 2, 3, 5, 10 };
    private static final Integer DEFAULT_MIN_SECONDS = 20;

    /** Tests: checks that were "queued" from inside a running check (tests can't chain queueable jobs). */
    @TestVisible
    private static Integer chainedInTest = 0;

    private final Id callId;
    private final Integer check;

    public OptimaPhoneSurveySender(Id callId, Integer check) {
        this.callId = callId;
        this.check = check;
    }

    /** Queues check number {check}. Returns null when queued, otherwise why it could not be. */
    public static String schedule(Id callId, Integer check) {
        if (check > WAIT_MINUTES.size()) {
            return 'The call was still going at the last check';
        }
        if (Test.isRunningTest() && System.isQueueable()) {
            chainedInTest++;
            return null;
        }
        try {
            System.enqueueJob(new OptimaPhoneSurveySender(callId, check), WAIT_MINUTES[check - 1]);
            return null;
        } catch (Exception e) {
            return 'Could not queue the survey check: ' + e.getMessage();
        }
    }

    public void execute(QueueableContext context) {
        List<Optima_Phone_Call__c> found = [
            SELECT Id, Call_Sid__c, Customer_Number__c, Optima_Number__c, Language__c, Survey_Link__c, Survey_Status__c
            FROM Optima_Phone_Call__c
            WHERE Id = :callId
        ];
        if (found.isEmpty() || found[0].Survey_Status__c != OptimaPhoneCallLog.WAITING) {
            return;
        }
        Optima_Phone_Call__c call = found[0];
        Optima_Phone_Setting__c setting = Optima_Phone_Setting__c.getOrgDefaults();
        call.Survey_Checks__c = check;
        try {
            OptimaTwilioClient.CallInfo info = OptimaTwilioClient.getCall(setting.Twilio_Account_Sid__c, call.Call_Sid__c);
            call.Call_Status__c = info.status;
            call.Duration_Seconds__c = info.durationSeconds;
            if (!info.finished()) {
                String problem = schedule(callId, check + 1);
                if (problem != null) {
                    call.Survey_Status__c = OptimaPhoneCallLog.SKIPPED;
                    call.Survey_Note__c = problem.left(255);
                }
            } else {
                call.Ended_At__c = System.now();
                String reason = skipReason(call, info, setting);
                if (reason != null) {
                    call.Survey_Status__c = OptimaPhoneCallLog.SKIPPED;
                    call.Survey_Note__c = reason.left(255);
                } else {
                    String fromNumber = String.isNotBlank(setting.Sms_From_Number__c) ? setting.Sms_From_Number__c.trim() : call.Optima_Number__c;
                    // Sms_Template__c (Twilio trial): send Twilio's predefined template instead of our text with the link.
                    String smsTemplate = String.isBlank(setting.Sms_Template__c) ? null : setting.Sms_Template__c.trim();
                    call.Sms_Message_Sid__c = OptimaTwilioClient.sendSms(
                        setting.Twilio_Account_Sid__c,
                        call.Customer_Number__c,
                        fromNumber,
                        smsTemplate != null ? smsTemplate : message(call.Language__c, setting.Assistant_Name__c, call.Survey_Link__c)
                    );
                    call.Survey_Status__c = OptimaPhoneCallLog.SENT;
                    call.Survey_Sent_At__c = System.now();
                    call.Survey_Note__c = smsTemplate != null ? ('Sent Twilio template ' + smsTemplate + ' (no survey link)').left(255) : null;
                }
            }
        } catch (Exception e) {
            call.Survey_Status__c = OptimaPhoneCallLog.FAILED;
            call.Survey_Note__c = e.getMessage().left(255);
        }
        update call;
    }

    @TestVisible
    private static String skipReason(Optima_Phone_Call__c call, OptimaTwilioClient.CallInfo info, Optima_Phone_Setting__c setting) {
        Integer minSeconds = setting.Survey_Min_Seconds__c == null ? DEFAULT_MIN_SECONDS : setting.Survey_Min_Seconds__c.intValue();
        if (info.status != 'completed') {
            return 'The call ended as "' + info.status + '"';
        }
        if (info.durationSeconds < minSeconds) {
            return 'The call was shorter than ' + minSeconds + ' seconds';
        }
        if (String.isBlank(call.Customer_Number__c) || !call.Customer_Number__c.trim().startsWith('+')) {
            return 'No caller number to text';
        }
        if (String.isBlank(call.Survey_Link__c)) {
            return 'No survey link';
        }
        return null;
    }

    /** The text message, in the language of the call. */
    @TestVisible
    private static String message(String language, String assistantName, String link) {
        Boolean named = String.isNotBlank(assistantName);
        if (language == 'en') {
            String who = named ? assistantName.trim() : 'our virtual assistant';
            return 'Thanks for calling Optima! How did ' + who + ' do? Tell us in 3 quick questions: ' + link;
        }
        String quien = named ? assistantName.trim() : 'nuestra asistente virtual';
        return '¡Gracias por llamar a Optima! ¿Cómo te atendió ' + quien + '? Cuéntanos en 3 preguntas: ' + link;
    }
}