/**
 * Slack Events API endpoint for Optima Copilot, public on the Optima site:
 *   https://<site>/services/apexrest/slack/events
 *
 * Runs as the site guest user, so it only checks the request and hands it on:
 * - verifies the Slack signature (Signing Secret in Optima_Copilot_Setting__c) and rejects requests older than 5 minutes
 * - answers Slack's url_verification challenge
 * - ignores Slack retries, bot messages and edits
 * - publishes Optima_Copilot_Request__e; OptimaCopilotService answers as an internal user
 * Slack needs a reply within 3 seconds, so nothing slow happens here.
 */
@RestResource(urlMapping='/slack/events/*')
global without sharing class OptimaSlackEventsResource {

    private static final Long MAX_AGE_SECONDS = 300;

    @TestVisible private static Optima_Copilot_Request__e lastPublished;

    @HttpPost
    global static void receive() {
        RestRequest req = RestContext.request;
        RestResponse res = RestContext.response;
        res.addHeader('Content-Type', 'application/json');
        String body = req.requestBody == null ? '' : req.requestBody.toString();

        if (!verified(req, body)) {
            res.statusCode = 401;
            res.responseBody = Blob.valueOf('{"ok":false}');
            return;
        }

        Map<String, Object> payload = (Map<String, Object>) JSON.deserializeUntyped(body);
        if (payload.get('type') == 'url_verification') {
            res.statusCode = 200;
            res.responseBody = Blob.valueOf(JSON.serialize(new Map<String, Object>{ 'challenge' => payload.get('challenge') }));
            return;
        }

        res.statusCode = 200;
        res.responseBody = Blob.valueOf('{"ok":true}');
        // Slack retries when we were slow; the first delivery is already being answered.
        if (header(req, 'X-Slack-Retry-Num') != null || payload.get('type') != 'event_callback' || !isUserMessage(payload)) {
            return;
        }
        lastPublished = new Optima_Copilot_Request__e(Payload__c = body);
        Database.SaveResult r = EventBus.publish(lastPublished);
        if (!r.isSuccess()) {
            System.debug(LoggingLevel.ERROR, 'Optima Copilot request not published: ' + r.getErrors());
        }
    }

    /** A person's new message or voice clip to the bot (mention in a channel or a direct message), or opening its Home tab. */
    @TestVisible
    private static Boolean isUserMessage(Map<String, Object> payload) {
        Map<String, Object> event = (Map<String, Object>) payload.get('event');
        if (event == null || event.get('bot_id') != null || event.get('user') == null) {
            return false;
        }
        Object subtype = event.get('subtype');
        if (subtype != null && !(subtype == 'file_share' && OptimaVoiceTranscriber.hasClip(event))) {
            return false;
        }
        String type = (String) event.get('type');
        return type == 'app_mention' || (type == 'message' && event.get('channel_type') == 'im')
            || (type == 'app_home_opened' && event.get('tab') == 'home');
    }

    /** Also used by OptimaSlackInteractResource. */
    public static Boolean verified(RestRequest req, String body) {
        Optima_Copilot_Setting__c setting = Optima_Copilot_Setting__c.getOrgDefaults();
        String secret = setting == null ? null : setting.Signing_Secret__c;
        String timestamp = header(req, 'X-Slack-Request-Timestamp');
        String signature = header(req, 'X-Slack-Signature');
        if (String.isBlank(secret) || String.isBlank(timestamp) || String.isBlank(signature) || !timestamp.isNumeric()) {
            return false;
        }
        Long age = Datetime.now().getTime() / 1000 - Long.valueOf(timestamp);
        if (Math.abs(age) > MAX_AGE_SECONDS) {
            return false;
        }
        // equals(), not ==: Apex == ignores case.
        return signature.equals(sign(secret, timestamp, body));
    }

    @TestVisible
    private static String sign(String secret, String timestamp, String body) {
        Blob mac = Crypto.generateMac('hmacSHA256', Blob.valueOf('v0:' + timestamp + ':' + body), Blob.valueOf(secret));
        return 'v0=' + EncodingUtil.convertToHex(mac);
    }

    private static String header(RestRequest req, String name) {
        for (String key : req.headers.keySet()) {
            if (key.equalsIgnoreCase(name)) {
                return req.headers.get(key);
            }
        }
        return null;
    }
}