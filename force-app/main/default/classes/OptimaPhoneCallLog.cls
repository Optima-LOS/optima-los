/**
 * Keeps one Optima_Phone_Call__c record per phone call and starts the post-call feedback survey.
 *
 * The phone webhook runs as the site guest user, so it only publishes an Optima_Phone_Call_Event__e per call step
 * (publish). OptimaPhoneCallEventTrigger runs as the user in OptimaPhoneCallEventTriggerConfig and calls handle(),
 * which creates or updates the call record, creates the Salesforce survey invitation (the one-time survey link)
 * and queues OptimaPhoneSurveySender. The sender waits for the call to end and texts the link to the caller.
 * Nothing happens unless Optima_Phone_Setting__c.Survey_Enabled__c is on.
 *
 * Callback requests (Callback_Request__c on) use the same route: publishCallback() sends a "callback" step, and
 * handle() notes it on the call record and emails Callback_Email__c with the caller's number, so an advisor can
 * call them back. These are sent whether or not the survey is on.
 */
public without sharing class OptimaPhoneCallLog {
    public static final String STEP_STARTED = 'started';
    public static final String STEP_LANGUAGE = 'language';
    public static final String STEP_CALLBACK = 'callback';

    public static final String WAITING = 'Waiting for call to end';
    public static final String SENT = 'Sent';
    public static final String COMPLETED = 'Completed';
    public static final String SKIPPED = 'Skipped';
    public static final String FAILED = 'Failed';

    public static final String DEFAULT_SURVEY = 'optima_call_feedback';
    public static final String DEFAULT_SITE = 'Optima Poc';
    public static final Integer DEFAULT_LINK_DAYS = 7;

    /** Tests: pretend the survey invitation was created with this link (surveys can't be created in a test). */
    @TestVisible
    private static String testInvitationLink;

    /** Phone webhook (guest user): records one call step. Never throws, so the call always carries on. */
    public static void publish(String step, Map<String, String> params, String languageKey) {
        try {
            Optima_Phone_Setting__c setting = Optima_Phone_Setting__c.getOrgDefaults();
            if (setting.Survey_Enabled__c != true || params == null || String.isBlank(params.get('CallSid'))) {
                return;
            }
            Database.SaveResult result = EventBus.publish(
                new Optima_Phone_Call_Event__e(
                    Step__c = step,
                    Call_Sid__c = params.get('CallSid'),
                    From__c = params.get('From'),
                    To__c = params.get('To'),
                    Direction__c = params.get('Direction'),
                    Language__c = languageKey
                )
            );
            if (!result.isSuccess()) {
                System.debug(LoggingLevel.ERROR, 'Optima phone call log: event not published: ' + result.getErrors());
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Optima phone call log: ' + e.getTypeName() + ': ' + e.getMessage());
        }
    }

    /**
     * Phone webhook (guest user): the caller asked for a person and is being promised a callback. Sent whether or
     * not the survey is on. Returns false when it could not be recorded, so Olivia doesn't promise a callback.
     */
    public static Boolean publishCallback(Map<String, String> params, String languageKey, String said) {
        try {
            if (params == null || String.isBlank(params.get('CallSid'))) {
                return false;
            }
            Database.SaveResult result = EventBus.publish(
                new Optima_Phone_Call_Event__e(
                    Step__c = STEP_CALLBACK,
                    Call_Sid__c = params.get('CallSid'),
                    From__c = params.get('From'),
                    To__c = params.get('To'),
                    Direction__c = params.get('Direction'),
                    Language__c = languageKey,
                    Said__c = String.isBlank(said) ? null : said.trim().left(255)
                )
            );
            if (!result.isSuccess()) {
                System.debug(LoggingLevel.ERROR, 'Optima phone callback: event not published: ' + result.getErrors());
            }
            return result.isSuccess();
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Optima phone callback: ' + e.getTypeName() + ': ' + e.getMessage());
            return false;
        }
    }

    /**
     * Event trigger: create or update the call records, start the survey for calls seen for the first time (when the
     * survey is on), then send the callback emails.
     */
    public static void handle(List<Optima_Phone_Call_Event__e> events) {
        Set<String> sids = new Set<String>();
        List<Optima_Phone_Call_Event__e> callbacks = new List<Optima_Phone_Call_Event__e>();
        for (Optima_Phone_Call_Event__e e : events) {
            if (String.isNotBlank(e.Call_Sid__c)) {
                sids.add(e.Call_Sid__c);
                if (e.Step__c == STEP_CALLBACK) {
                    callbacks.add(e);
                }
            }
        }
        if (sids.isEmpty()) {
            return;
        }
        Map<String, Optima_Phone_Call__c> calls = new Map<String, Optima_Phone_Call__c>();
        for (Optima_Phone_Call__c call : [
            SELECT Id, Call_Sid__c, Language__c, Survey_Status__c
            FROM Optima_Phone_Call__c
            WHERE Call_Sid__c IN :sids
        ]) {
            calls.put(call.Call_Sid__c, call);
        }
        for (Optima_Phone_Call_Event__e e : events) {
            if (String.isBlank(e.Call_Sid__c)) {
                continue;
            }
            Optima_Phone_Call__c call = calls.get(e.Call_Sid__c);
            if (call == null) {
                call = new Optima_Phone_Call__c(Call_Sid__c = e.Call_Sid__c, Started_At__c = e.CreatedDate != null ? e.CreatedDate : System.now());
                calls.put(e.Call_Sid__c, call);
            }
            if (String.isNotBlank(e.Direction__c)) {
                // A test call started from the Twilio console is "outbound": Twilio calls the customer.
                Boolean outbound = e.Direction__c.startsWithIgnoreCase('outbound');
                call.Direction__c = e.Direction__c;
                call.Customer_Number__c = outbound ? e.To__c : e.From__c;
                call.Optima_Number__c = outbound ? e.From__c : e.To__c;
            }
            if (String.isNotBlank(e.Language__c) && (e.Step__c == STEP_LANGUAGE || String.isBlank(call.Language__c))) {
                call.Language__c = e.Language__c;
            }
        }
        upsert calls.values() Call_Sid__c;

        List<Optima_Phone_Call__c> fresh = new List<Optima_Phone_Call__c>();
        for (Optima_Phone_Call__c call : calls.values()) {
            if (call.Survey_Status__c == null) {
                fresh.add(call);
            }
        }
        if (!fresh.isEmpty() && Optima_Phone_Setting__c.getOrgDefaults().Survey_Enabled__c == true) {
            startSurveys(fresh);
        }
        if (!callbacks.isEmpty()) {
            sendCallbacks(callbacks);
        }
    }

    /**
     * Notes each callback request on its call record and emails Callback_Email__c. When that address belongs to an
     * active Salesforce user the email goes to the user, which doesn't count toward the daily limit for outside
     * addresses. One email per call, even if the step arrives twice.
     */
    private static void sendCallbacks(List<Optima_Phone_Call_Event__e> requests) {
        Optima_Phone_Setting__c setting = Optima_Phone_Setting__c.getOrgDefaults();
        String address = String.isBlank(setting.Callback_Email__c) ? null : setting.Callback_Email__c.trim();
        User advisor = advisorUser(address);
        Set<String> sids = new Set<String>();
        for (Optima_Phone_Call_Event__e e : requests) {
            sids.add(e.Call_Sid__c);
        }
        Map<String, Optima_Phone_Call__c> bySid = new Map<String, Optima_Phone_Call__c>();
        for (Optima_Phone_Call__c call : [
            SELECT Id, Name, Call_Sid__c, Customer_Number__c, Language__c, Callback_Requested_At__c
            FROM Optima_Phone_Call__c
            WHERE Call_Sid__c IN :sids
        ]) {
            bySid.put(call.Call_Sid__c, call);
        }
        List<Optima_Phone_Call__c> updates = new List<Optima_Phone_Call__c>();
        List<Optima_Phone_Call__c> emailed = new List<Optima_Phone_Call__c>();
        List<Messaging.SingleEmailMessage> emails = new List<Messaging.SingleEmailMessage>();
        Set<String> done = new Set<String>();
        for (Optima_Phone_Call_Event__e e : requests) {
            Optima_Phone_Call__c call = bySid.get(e.Call_Sid__c);
            if (call == null || call.Callback_Requested_At__c != null || done.contains(e.Call_Sid__c)) {
                continue;
            }
            done.add(e.Call_Sid__c);
            Datetime askedAt = e.CreatedDate != null ? e.CreatedDate : System.now();
            Optima_Phone_Call__c row = new Optima_Phone_Call__c(
                Id = call.Id,
                Callback_Requested_At__c = askedAt,
                Callback_Caller_Said__c = String.isBlank(e.Said__c) ? null : e.Said__c.left(255)
            );
            if (address == null) {
                row.Callback_Email_Note__c = 'Not sent: the Callback Email setting is blank';
            } else {
                emails.add(callbackEmail(call, askedAt, e.Said__c, address, advisor));
                emailed.add(row);
            }
            updates.add(row);
        }
        if (!emails.isEmpty()) {
            String who = advisor != null ? advisor.Name + ' (' + address + ')' : address;
            try {
                List<Messaging.SendEmailResult> results = Messaging.sendEmail(emails, false);
                for (Integer i = 0; i < results.size(); i++) {
                    emailed[i].Callback_Email_Note__c = results[i].isSuccess()
                        ? ('Email sent to ' + who).left(255)
                        : ('Email failed: ' + results[i].getErrors()[0].getMessage()).left(255);
                }
            } catch (Exception ex) {
                for (Optima_Phone_Call__c row : emailed) {
                    row.Callback_Email_Note__c = ('Email failed: ' + ex.getMessage()).left(255);
                }
            }
        }
        update updates;
    }

    /** The active Salesforce user with this email address, or null. */
    private static User advisorUser(String address) {
        if (address == null) {
            return null;
        }
        List<User> users = [
            SELECT Id, Name, TimeZoneSidKey
            FROM User
            WHERE Email = :address AND IsActive = TRUE AND UserType = 'Standard'
            ORDER BY CreatedDate
            LIMIT 1
        ];
        return users.isEmpty() ? null : users[0];
    }

    /** The email to the advisor: who to call back, in which language, when they asked and what they said. */
    @TestVisible
    private static Messaging.SingleEmailMessage callbackEmail(
        Optima_Phone_Call__c call, Datetime askedAt, String said, String address, User advisor
    ) {
        String callBackOn = String.isBlank(call.Customer_Number__c) ? 'not available' : call.Customer_Number__c;
        String timeZone = advisor != null ? advisor.TimeZoneSidKey : UserInfo.getTimeZone().getID();
        String language = call.Language__c == 'es' ? 'Spanish' : call.Language__c == 'en' ? 'English' : 'Not known';
        String body =
            'A caller on the Optima phone line asked to speak to a person. Olivia told them an advisor will call them back.\n\n' +
            'Please call them back on: ' + callBackOn + '\n' +
            'Language: ' + language + '\n' +
            'Asked at: ' + askedAt.format('d MMM yyyy, HH:mm z', timeZone) + '\n' +
            'They said: ' + (String.isBlank(said) ? '(nothing recorded)' : '"' + said.trim() + '"') + '\n\n' +
            'Call record: ' + call.Name + '\n' +
            URL.getOrgDomainUrl().toExternalForm() + '/' + call.Id + '\n\n' +
            'Sent automatically by the Optima phone line.';
        Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
        if (advisor != null) {
            mail.setTargetObjectId(advisor.Id);
        } else {
            mail.setToAddresses(new List<String>{ address });
        }
        mail.setSaveAsActivity(false);
        mail.setSenderDisplayName('Optima Phone Line');
        mail.setSubject('Callback request: please call ' + callBackOn);
        mail.setPlainTextBody(body);
        return mail;
    }

    /** Creates one survey invitation (unique link) per call and queues the first "has the call ended?" check. */
    private static void startSurveys(List<Optima_Phone_Call__c> calls) {
        Optima_Phone_Setting__c setting = Optima_Phone_Setting__c.getOrgDefaults();
        String problem;
        Map<Id, SurveyInvitation> invitations = new Map<Id, SurveyInvitation>();
        if (testInvitationLink == null) {
            try {
                invitations = createInvitations(calls, setting);
            } catch (Exception e) {
                problem = e.getMessage();
            }
        }
        List<Optima_Phone_Call__c> updates = new List<Optima_Phone_Call__c>();
        for (Optima_Phone_Call__c call : calls) {
            Optima_Phone_Call__c row = new Optima_Phone_Call__c(Id = call.Id);
            SurveyInvitation invitation = invitations.get(call.Id);
            if (testInvitationLink != null) {
                row.Survey_Link__c = testInvitationLink;
            } else if (invitation != null) {
                row.Survey_Invitation_Id__c = invitation.Id;
                row.Survey_Link__c = invitation.InvitationLink;
            }
            String reason = problem;
            if (reason == null && String.isBlank(row.Survey_Link__c)) {
                reason = 'The survey invitation has no link';
            }
            if (reason == null) {
                reason = OptimaPhoneSurveySender.schedule(call.Id, 1);
            }
            row.Survey_Status__c = reason == null ? WAITING : SKIPPED;
            row.Survey_Note__c = reason == null ? null : reason.left(255);
            updates.add(row);
        }
        update updates;
    }

    private static Map<Id, SurveyInvitation> createInvitations(List<Optima_Phone_Call__c> calls, Optima_Phone_Setting__c setting) {
        String surveyName = String.isBlank(setting.Survey_Name__c) ? DEFAULT_SURVEY : setting.Survey_Name__c.trim();
        String siteName = String.isBlank(setting.Survey_Site__c) ? DEFAULT_SITE : setting.Survey_Site__c.trim();
        Integer days = setting.Survey_Link_Days__c == null ? DEFAULT_LINK_DAYS : setting.Survey_Link_Days__c.intValue();
        List<Survey> surveys = [SELECT Id FROM Survey WHERE DeveloperName = :surveyName LIMIT 1];
        if (surveys.isEmpty()) {
            throw new CallLogException('Survey "' + surveyName + '" was not found');
        }
        List<Network> sites = [SELECT Id FROM Network WHERE Name = :siteName LIMIT 1];
        if (sites.isEmpty()) {
            throw new CallLogException('Site "' + siteName + '" was not found');
        }
        Map<Id, SurveyInvitation> byCall = new Map<Id, SurveyInvitation>();
        for (Optima_Phone_Call__c call : calls) {
            byCall.put(
                call.Id,
                new SurveyInvitation(
                    Name = ('Phone call ' + call.Call_Sid__c).left(80),
                    SurveyId = surveys[0].Id,
                    CommunityId = sites[0].Id,
                    OptionsAllowGuestUserResponse = true,
                    InviteExpiryDateTime = System.now().addDays(days)
                )
            );
        }
        insert byCall.values();
        Map<Id, SurveyInvitation> withLinks = new Map<Id, SurveyInvitation>(
            [SELECT Id, InvitationLink FROM SurveyInvitation WHERE Id IN :byCall.values()]
        );
        for (Id callId : byCall.keySet()) {
            byCall.put(callId, withLinks.get(byCall.get(callId).Id));
        }
        return byCall;
    }

    public class CallLogException extends Exception {
    }
}