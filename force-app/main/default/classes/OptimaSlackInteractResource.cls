/**
 * Slack Interactivity endpoint (button clicks and pop-up submissions), public on the Optima site:
 *   https://<site>/services/apexrest/slack/interact
 *
 * Runs as the site guest user: verifies the Slack signature, checks the pop-up input, and relays the click
 * as Optima_Copilot_Request__e. OptimaSlackActions does the work as an internal user.
 * Slack needs an answer within 3 seconds; an empty 200 closes a submitted pop-up.
 */
@RestResource(urlMapping='/slack/interact/*')
global without sharing class OptimaSlackInteractResource {

    @TestVisible private static Optima_Copilot_Request__e lastPublished;

    @HttpPost
    global static void receive() {
        RestRequest req = RestContext.request;
        RestResponse res = RestContext.response;
        String body = rawBody(req);
        if (!verifiedAny(req)) {
            res.statusCode = 401;
            return;
        }
        res.statusCode = 200;
        String json = req.params.get('payload');
        if (String.isBlank(json)) {
            json = EncodingUtil.urlDecode(body.substringAfter('payload='), 'UTF-8');
        }
        Map<String, Object> payload = (Map<String, Object>) System.JSON.deserializeUntyped(json);

        if (payload.get('type') == 'block_actions') {
            Map<String, Object> action = (Map<String, Object>) ((List<Object>) payload.get('actions'))[0];
            String actionId = (String) action.get('action_id');
            // Link buttons (Open application) need nothing from us.
            if (actionId == OptimaSlackActions.ASSIGN || actionId == OptimaSlackActions.APPROVE
                    || actionId == OptimaSlackActions.REJECT || actionId == OptimaSlackHome.REFRESH) {
                relay(json);
            }
            return;
        }
        if (payload.get('type') == 'view_submission') {
            Map<String, Object> view = (Map<String, Object>) payload.get('view');
            if (view.get('callback_id') == OptimaSlackActions.APPROVE) {
                String amount = amountInput(view);
                if (String.isNotBlank(amount) && OptimaSlackActions.parseAmount(amount) == null) {
                    res.addHeader('Content-Type', 'application/json');
                    res.responseBody = Blob.valueOf(System.JSON.serialize(new Map<String, Object>{
                        'response_action' => 'errors',
                        'errors' => new Map<String, Object>{ 'amount' => 'Enter an amount, for example 8000' }
                    }));
                    return;
                }
            }
            relay(json);
        }
    }

    private static void relay(String json) {
        lastPublished = new Optima_Copilot_Request__e(Payload__c = System.JSON.serialize(new Map<String, Object>{
            'kind' => 'interaction', 'payload' => json
        }));
        Database.SaveResult r = EventBus.publish(lastPublished);
        if (!r.isSuccess()) {
            System.debug(LoggingLevel.ERROR, 'Optima Slack interaction not published: ' + r.getErrors());
        }
    }

    private static String amountInput(Map<String, Object> view) {
        Map<String, Object> values = (Map<String, Object>) ((Map<String, Object>) view.get('state')).get('values');
        Map<String, Object> block = (Map<String, Object>) values.get('amount');
        return block == null ? null : (String) ((Map<String, Object>) block.get('value')).get('value');
    }

    /**
     * Salesforce parses form posts into params, so the raw body Slack signed is usually gone. Rebuild it with each
     * common form encoding (they differ only in *, ~ and spaces) and accept the one that matches the signature.
     */
    @TestVisible
    private static Boolean verifiedAny(RestRequest req) {
        Set<String> candidates = new Set<String>{ rawBody(req) };
        String payload = req.params.get('payload');
        if (payload != null) {
            String base = 'payload=' + EncodingUtil.urlEncode(payload, 'UTF-8');
            for (String v : new List<String>{ base, base.replace('*', '%2A'), base.replace('%7E', '~'), base.replace('*', '%2A').replace('%7E', '~') }) {
                candidates.add(v);
                candidates.add(v.replace('+', '%20'));
            }
        }
        for (String candidate : candidates) {
            if (OptimaSlackEventsResource.verified(req, candidate)) {
                return true;
            }
        }
        return false;
    }

    /** Slack signs the raw form body. Apex may have parsed it into params; rebuild it the way Slack encodes it. */
    @TestVisible
    private static String rawBody(RestRequest req) {
        if (req.requestBody != null && req.requestBody.size() > 0) {
            return req.requestBody.toString();
        }
        String payload = req.params.get('payload');
        return payload == null ? '' : 'payload=' + EncodingUtil.urlEncode(payload, 'UTF-8');
    }
}