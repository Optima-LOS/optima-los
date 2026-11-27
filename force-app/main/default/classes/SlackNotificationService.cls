/**
 * Reusable Slack notifications.
 *
 * Usage (Apex):
 *   SlackNotificationService.notify(
 *       new SlackNotificationService.Notification(
 *               'LOAN_REVIEW',
 *               SlackNotificationService.Status.SUCCESS,
 *               'Loan Application Approved'
 *           )
 *           .withMessage('Approved by underwriting.')
 *           .addField('Application', 'AF-00001001')
 *           .addField('Amount', 25000)
 *   );
 *
 * notify()  -> async (Queueable), safe to call from triggers/Flows after DML.
 * sendNow() -> sync callout, returns a Result with the HTTP status code and Slack error.
 */
public with sharing class SlackNotificationService {

    public enum Status { SUCCESS, INFO, WARNING, ERROR }

    private static final String ENDPOINT = 'callout:Slack_API/api/chat.postMessage';
    private static final String LOOKUP_ENDPOINT = 'callout:Slack_API/api/users.lookupByEmail?email=';
    // Slack member id by email, per transaction (one lookup per person per job).
    private static final Map<String, String> SLACK_IDS = new Map<String, String>();
    @TestVisible private static String lastLookupError;
    private static final Integer TIMEOUT_MS = 10000;

    // Channel keys callers may use. Add new channels here.
    private static final Map<String, String> CHANNELS = new Map<String, String>{
        'LOAN_REVIEW' => 'C0CADS14Y3W'
    };

    private static final Map<Status, String> STATUS_EMOJI = new Map<Status, String>{
        Status.SUCCESS => ':white_check_mark:',
        Status.INFO => ':information_source:',
        Status.WARNING => ':warning:',
        Status.ERROR => ':rotating_light:'
    };

    // Slack Block Kit limits.
    @TestVisible private static final Integer MAX_HEADER_LENGTH = 150;
    @TestVisible private static final Integer MAX_MESSAGE_LENGTH = 3000;
    @TestVisible private static final Integer MAX_FIELDS = 10;
    @TestVisible private static final Integer MAX_FIELD_LENGTH = 2000;
    @TestVisible private static final Integer MAX_BUTTONS = 5;

    public class SlackNotificationException extends Exception {}

    // Tests that only touch loan records must not make Slack callouts; Slack tests switch this on.
    @TestVisible private static Boolean sendInTests = false;

    // ---------- Message model ----------

    public class Notification {
        public String channelKey { get; private set; }
        public Status status { get; private set; }
        public String title { get; private set; }
        public String message { get; private set; }
        public List<Field> fields { get; private set; }
        public List<Button> buttons { get; private set; }
        /** Set for a direct message: the person's email, matched to their Slack account. */
        public String recipientEmail { get; private set; }

        public Notification(String channelKey, Status status, String title) {
            if (String.isBlank(channelKey) || !CHANNELS.containsKey(channelKey)) {
                throw new SlackNotificationException(
                    'Unknown Slack channel key: ' + channelKey
                    + '. Valid keys: ' + String.join(new List<String>(CHANNELS.keySet()), ', ')
                );
            }
            if (status == null) {
                throw new SlackNotificationException('Slack notification status is required.');
            }
            if (String.isBlank(title)) {
                throw new SlackNotificationException('Slack notification title is required.');
            }
            this.channelKey = channelKey;
            this.status = status;
            this.title = title.trim();
            this.fields = new List<Field>();
            this.buttons = new List<Button>();
        }

        /** A link button under the message (opens the URL; no Slack app interactivity needed).
         *  style: null (default), 'primary' (green) or 'danger' (red). */
        public Notification addButton(String label, String url, String style) {
            if (String.isBlank(label) || String.isBlank(url)) {
                throw new SlackNotificationException('Slack button label and URL are required.');
            }
            if (buttons.size() >= MAX_BUTTONS) {
                throw new SlackNotificationException('A Slack notification supports at most ' + MAX_BUTTONS + ' buttons.');
            }
            buttons.add(new Button(label.trim(), url.trim(), style));
            return this;
        }

        /** An interactive button: Slack sends the click (actionId, value) to the Optima interactivity endpoint.
         *  style: null, 'primary' or 'danger'. */
        public Notification addAction(String label, String actionId, String value, String style) {
            if (String.isBlank(label) || String.isBlank(actionId)) {
                throw new SlackNotificationException('Slack action label and id are required.');
            }
            if (buttons.size() >= MAX_BUTTONS) {
                throw new SlackNotificationException('A Slack notification supports at most ' + MAX_BUTTONS + ' buttons.');
            }
            Button b = new Button(label.trim(), null, style);
            b.actionId = actionId;
            b.value = value;
            buttons.add(b);
            return this;
        }

        /** Sends this notification as a direct message to the Slack member with this email. */
        public Notification toUser(String email) {
            if (String.isBlank(email)) {
                throw new SlackNotificationException('A direct message needs the recipient email.');
            }
            this.recipientEmail = email.trim().toLowerCase();
            return this;
        }

        public Notification withMessage(String message) {
            this.message = String.isBlank(message) ? null : message.trim();
            return this;
        }

        public Notification addField(String label, Object value) {
            if (String.isBlank(label)) {
                throw new SlackNotificationException('Slack field label is required.');
            }
            if (fields.size() >= MAX_FIELDS) {
                throw new SlackNotificationException(
                    'A Slack notification supports at most ' + MAX_FIELDS + ' fields.'
                );
            }
            String text = value == null ? '' : String.valueOf(value);
            fields.add(new Field(label.trim(), String.isBlank(text) ? '-' : text.trim()));
            return this;
        }
    }

    public class Field {
        public String label { get; private set; }
        public String value { get; private set; }

        public Field(String label, String value) {
            this.label = label;
            this.value = value;
        }
    }

    public class Button {
        public String label { get; private set; }
        public String url { get; private set; }
        public String style { get; private set; }
        public String actionId { get; private set; }
        public String value { get; private set; }

        public Button(String label, String url, String style) {
            this.label = label;
            this.url = url;
            this.style = style == 'primary' || style == 'danger' ? style : null;
        }
    }

    public class Result {
        @AuraEnabled public Boolean success;
        @AuraEnabled public Integer statusCode;
        @AuraEnabled public String error;
        @AuraEnabled public String channelId;
        @AuraEnabled public String messageTs;
    }

    // ---------- Public API ----------

    // Async send. One Queueable job for the whole list.
    public static void notify(List<Notification> notifications) {
        List<Notification> toSend = new List<Notification>();
        if (notifications != null) {
            for (Notification n : notifications) {
                if (n != null) {
                    toSend.add(n);
                }
            }
        }
        if (toSend.isEmpty()) {
            return;
        }
        // The website's guest user can't use the Slack credential: hand the messages to an internal user.
        if (UserInfo.getUserType() == 'Guest' || forceRelay) {
            lastRelayed = toSend;
            Database.SaveResult r = EventBus.publish(new Optima_Slack_Message__e(Payload__c = toWire(toSend)));
            if (!r.isSuccess()) {
                System.debug(LoggingLevel.ERROR, 'Slack relay event not published: ' + r.getErrors());
            }
            return;
        }
        if (Test.isRunningTest() && !sendInTests) {
            return;
        }
        System.enqueueJob(new SlackMessageJob(toSend));
    }

    @TestVisible private static Boolean forceRelay = false;
    @TestVisible private static List<Notification> lastRelayed;

    /** Notifications as plain JSON, so they can travel in a platform event. */
    public static String toWire(List<Notification> notifications) {
        List<Object> out = new List<Object>();
        for (Notification n : notifications) {
            List<Object> fields = new List<Object>();
            for (Field f : n.fields) {
                fields.add(new Map<String, Object>{ 'label' => f.label, 'value' => f.value });
            }
            List<Object> buttons = new List<Object>();
            for (Button b : n.buttons) {
                buttons.add(new Map<String, Object>{ 'label' => b.label, 'url' => b.url, 'style' => b.style, 'actionId' => b.actionId, 'value' => b.value });
            }
            out.add(new Map<String, Object>{
                'channelKey' => n.channelKey, 'status' => n.status.name(), 'title' => n.title, 'message' => n.message,
                'recipientEmail' => n.recipientEmail, 'fields' => fields, 'buttons' => buttons
            });
        }
        return JSON.serialize(out);
    }

    /** Rebuilds notifications from toWire() through the normal builder (same validation). */
    public static List<Notification> fromWire(String payload) {
        List<Notification> result = new List<Notification>();
        if (String.isBlank(payload)) {
            return result;
        }
        for (Object o : (List<Object>) JSON.deserializeUntyped(payload)) {
            Map<String, Object> m = (Map<String, Object>) o;
            Notification n = new Notification((String) m.get('channelKey'), parseStatus((String) m.get('status')), (String) m.get('title'))
                .withMessage((String) m.get('message'));
            if (m.get('recipientEmail') != null) {
                n.toUser((String) m.get('recipientEmail'));
            }
            for (Object fo : (List<Object>) m.get('fields')) {
                Map<String, Object> f = (Map<String, Object>) fo;
                n.addField((String) f.get('label'), f.get('value'));
            }
            for (Object bo : (List<Object>) m.get('buttons')) {
                Map<String, Object> b = (Map<String, Object>) bo;
                if (b.get('actionId') != null) {
                    n.addAction((String) b.get('label'), (String) b.get('actionId'), (String) b.get('value'), (String) b.get('style'));
                } else {
                    n.addButton((String) b.get('label'), (String) b.get('url'), (String) b.get('style'));
                }
            }
            result.add(n);
        }
        return result;
    }

    public static void notify(Notification notification) {
        notify(new List<Notification>{ notification });
    }

    public static void notify(String channelKey, Status status, String title, String message) {
        notify(new Notification(channelKey, status, title).withMessage(message));
    }

    // Sync send. Fails (success = false) if called after uncommitted DML.
    public static Result sendNow(Notification notification) {
        if (notification == null) {
            throw new SlackNotificationException('Slack notification cannot be null.');
        }

        String channelId = CHANNELS.get(notification.channelKey);
        if (notification.recipientEmail != null) {
            channelId = slackUserId(notification.recipientEmail);
            if (channelId == null) {
                Result skipped = new Result();
                skipped.success = false;
                skipped.error = 'no_slack_user';
                System.debug(LoggingLevel.WARN, 'No Slack member for ' + notification.recipientEmail + '; DM skipped.');
                return skipped;
            }
        }

        Result result = post(channelId, buildPayload(notification, channelId));
        if (!result.success) {
            System.debug(LoggingLevel.ERROR,
                'Slack notification failed. Channel: ' + channelId
                + ', HTTP: ' + result.statusCode + ', Error: ' + result.error
                + ', Title: ' + notification.title);
        }
        return result;
    }

    /** Sync DM with ready-made Block Kit blocks (e.g. cards); text is the push-notification fallback. */
    public static Result sendBlocks(String email, String text, List<Object> blocks) {
        String channelId = String.isBlank(email) ? null : slackUserId(email.trim().toLowerCase());
        if (channelId == null) {
            Result skipped = new Result();
            skipped.success = false;
            skipped.error = 'no_slack_user';
            return skipped;
        }
        Result result = post(channelId, new Map<String, Object>{
            'channel' => channelId, 'text' => text.abbreviate(MAX_MESSAGE_LENGTH), 'blocks' => blocks
        });
        if (!result.success) {
            System.debug(LoggingLevel.ERROR, 'Slack blocks message failed. Channel: ' + channelId + ', Error: ' + result.error);
        }
        return result;
    }

    private static Result post(String channelId, Map<String, Object> payload) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(ENDPOINT);
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/json; charset=utf-8');
        req.setTimeout(TIMEOUT_MS);
        req.setBody(JSON.serialize(payload));
        try {
            return parseResponse(channelId, new Http().send(req));
        } catch (CalloutException e) {
            Result result = new Result();
            result.success = false;
            result.channelId = channelId;
            result.error = e.getMessage();
            return result;
        }
    }

    /** Slack member id for an email (users.lookupByEmail), or null when there is no exact match or no scope. */
    public static String slackUserId(String email) {
        if (SLACK_IDS.containsKey(email)) {
            return SLACK_IDS.get(email);
        }
        String id;
        try {
            HttpRequest req = new HttpRequest();
            req.setEndpoint(LOOKUP_ENDPOINT + EncodingUtil.urlEncode(email, 'UTF-8'));
            req.setMethod('GET');
            req.setTimeout(TIMEOUT_MS);
            HttpResponse res = new Http().send(req);
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
            Object user = body.get('user');
            if (body.get('ok') == true && user != null) {
                id = (String) ((Map<String, Object>) user).get('id');
            } else {
                lastLookupError = String.valueOf(body.get('error'));
                System.debug(LoggingLevel.WARN, 'Slack lookup for ' + email + ': ' + lastLookupError);
            }
        } catch (Exception e) {
            lastLookupError = e.getTypeName() + ': ' + e.getMessage();
            System.debug(LoggingLevel.WARN, 'Slack lookup failed: ' + lastLookupError);
        }
        SLACK_IDS.put(email, id);
        return id;
    }

    public static Status parseStatus(String value) {
        if (String.isNotBlank(value)) {
            for (Status s : Status.values()) {
                if (s.name() == value.trim()) {
                    return s;
                }
            }
        }
        throw new SlackNotificationException(
            'Invalid Slack status "' + value + '". Use one of: ' + Status.values()
        );
    }

    // Quick manual test from LWC / Anonymous Apex.
    @AuraEnabled
    public static Result sendTestMessage(String message) {
        try {
            return sendNow(
                new Notification('LOAN_REVIEW', Status.INFO, 'Test Message')
                    .withMessage(message)
            );
        } catch (SlackNotificationException e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    // ---------- Salesforce Flow action ----------

    public class FlowRequest {
        @InvocableVariable(label='Channel Key' description='Configured channel key, e.g. LOAN_REVIEW' required=true)
        public String channelKey;

        @InvocableVariable(label='Status' description='SUCCESS, INFO, WARNING or ERROR' required=true)
        public String status;

        @InvocableVariable(label='Title' required=true)
        public String title;

        @InvocableVariable(label='Message')
        public String message;

        @InvocableVariable(label='Field Labels' description='Labels, same order as Field Values (max 10)')
        public List<String> fieldLabels;

        @InvocableVariable(label='Field Values' description='Values, same order as Field Labels (max 10)')
        public List<String> fieldValues;
    }

    @InvocableMethod(
        label='Send Slack Notification'
        description='Send a formatted Slack notification with a status, title, message and fields.'
        category='Slack'
    )
    public static void notifyFromFlow(List<FlowRequest> requests) {
        List<Notification> notifications = new List<Notification>();
        if (requests != null) {
            for (FlowRequest request : requests) {
                if (request != null) {
                    notifications.add(toNotification(request));
                }
            }
        }
        notify(notifications);
    }

    private static Notification toNotification(FlowRequest request) {
        Notification n = new Notification(
                request.channelKey,
                parseStatus(request.status),
                request.title
            )
            .withMessage(request.message);

        List<String> labels = request.fieldLabels == null ? new List<String>() : request.fieldLabels;
        List<String> values = request.fieldValues == null ? new List<String>() : request.fieldValues;
        if (labels.size() != values.size()) {
            throw new SlackNotificationException(
                'Field Labels (' + labels.size() + ') and Field Values ('
                + values.size() + ') must have the same number of items.'
            );
        }
        for (Integer i = 0; i < labels.size(); i++) {
            n.addField(labels[i], values[i]);
        }
        return n;
    }

    // ---------- Formatting ----------

    @TestVisible
    private static Map<String, Object> buildPayload(Notification n, String channelId) {
        String emoji = STATUS_EMOJI.get(n.status);
        List<Object> blocks = new List<Object>();

        blocks.add(new Map<String, Object>{
            'type' => 'header',
            'text' => new Map<String, Object>{
                'type' => 'plain_text',
                'text' => (emoji + ' ' + n.title).abbreviate(MAX_HEADER_LENGTH),
                'emoji' => true
            }
        });

        if (n.message != null) {
            blocks.add(new Map<String, Object>{
                'type' => 'section',
                'text' => mrkdwn(escape(n.message).abbreviate(MAX_MESSAGE_LENGTH))
            });
        }

        if (!n.fields.isEmpty()) {
            List<Object> fieldBlocks = new List<Object>();
            for (Field f : n.fields) {
                fieldBlocks.add(mrkdwn(
                    ('*' + escape(f.label) + '*\n' + escape(f.value)).abbreviate(MAX_FIELD_LENGTH)
                ));
            }
            blocks.add(new Map<String, Object>{
                'type' => 'section',
                'fields' => fieldBlocks
            });
        }

        if (!n.buttons.isEmpty()) {
            List<Object> elements = new List<Object>();
            Integer i = 0;
            for (Button b : n.buttons) {
                Map<String, Object> el = new Map<String, Object>{
                    'type' => 'button',
                    'text' => new Map<String, Object>{ 'type' => 'plain_text', 'text' => b.label.abbreviate(75), 'emoji' => true }
                };
                if (b.actionId != null) {
                    el.put('action_id', b.actionId);
                    el.put('value', b.value);
                } else {
                    el.put('action_id', 'optima_link_' + (i++));
                    el.put('url', b.url);
                }
                if (b.style != null) {
                    el.put('style', b.style);
                }
                elements.add(el);
            }
            blocks.add(new Map<String, Object>{ 'type' => 'actions', 'elements' => elements });
        }

        blocks.add(new Map<String, Object>{
            'type' => 'context',
            'elements' => new List<Object>{
                mrkdwn('Status: *' + n.status.name() + '*  |  Sent from Salesforce at '
                    + Datetime.now().format('yyyy-MM-dd HH:mm z'))
            }
        });

        // Fallback text for push notifications and clients without Block Kit.
        String fallback = emoji + ' ' + escape(n.title)
            + (n.message == null ? '' : ': ' + escape(n.message));

        return new Map<String, Object>{
            'channel' => channelId,
            'text' => fallback.abbreviate(MAX_MESSAGE_LENGTH),
            'blocks' => blocks
        };
    }

    private static Map<String, Object> mrkdwn(String text) {
        return new Map<String, Object>{ 'type' => 'mrkdwn', 'text' => text };
    }

    // Slack requires &, <, > to be escaped in mrkdwn text.
    @TestVisible
    private static String escape(String value) {
        return value == null
            ? ''
            : value.replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;');
    }

    @TestVisible
    private static Result parseResponse(String channelId, HttpResponse res) {
        Result result = new Result();
        result.channelId = channelId;
        result.statusCode = res.getStatusCode();

        Map<String, Object> body = new Map<String, Object>();
        try {
            body = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
        } catch (Exception e) {
            // Non-JSON body (e.g. gateway error page); handled below via status code.
        }

        result.success = result.statusCode >= 200
            && result.statusCode < 300
            && body.get('ok') == true;

        if (result.success) {
            result.messageTs = (String) body.get('ts');
        } else if (result.statusCode == 429) {
            result.error = 'rate_limited (retry after ' + res.getHeader('Retry-After') + 's)';
        } else if (body.get('error') != null) {
            result.error = String.valueOf(body.get('error'));
        } else {
            result.error = 'HTTP ' + result.statusCode;
        }
        return result;
    }
}