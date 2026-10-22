/**
 * Buttons and pop-ups on Optima Slack posts (Slack Interactivity), as the person who clicked:
 * - "Assign to me" on new applications
 * - "Approve" / "Reject" on applications waiting for the manager, each opening a Slack pop-up
 *   (approved amount and comment, or rejection reason)
 * When the decision is saved, the original post loses its buttons and shows who did what.
 *
 * Clicks reach OptimaSlackInteractResource (site guest user), which relays them as Optima_Copilot_Request__e.
 * Same staging as Optima Copilot, because Apex can't call out after DML:
 *   Interact (Queueable, callouts): match the Slack member, check the application, open the pop-up,
 *     or hand the decision on as a "slack_action" event.
 *   decide (event trigger): runs the decision through LoanReviewService as that user (OptimaActor).
 *   PostUpdate (Queueable, callouts): rewrites the post, or tells only that person what went wrong.
 */
public without sharing class OptimaSlackActions {

    public static final String ASSIGN = 'optima_assign';
    public static final String APPROVE = 'optima_approve';
    public static final String REJECT = 'optima_reject';

    private static final String API = 'callout:Slack_API/api/';
    private static final String PENDING_MANAGER = 'Pending Manager Approval';
    private static final Integer TIMEOUT_MS = 10000;

    @TestVisible private static List<Map<String, Object>> lastCalls = new List<Map<String, Object>>();
    @TestVisible private static List<Map<String, Object>> lastActions = new List<Map<String, Object>>();
    @TestVisible private static List<PostUpdate> lastUpdates = new List<PostUpdate>();

    // ---------- 1. Interact ----------

    public class Interact implements Queueable, Database.AllowsCallouts {
        private final String raw;

        public Interact(String raw) {
            this.raw = raw;
        }

        public void execute(QueueableContext context) {
            Map<String, Object> p = (Map<String, Object>) JSON.deserializeUntyped(raw);
            String slackUser = (String) ((Map<String, Object>) p.get('user')).get('id');
            User user = OptimaCopilotService.matchUser(slackUser);
            if (p.get('type') == 'block_actions') {
                clicked(p, slackUser, user);
            } else if (p.get('type') == 'view_submission') {
                submitted(p, slackUser, user);
            }
        }
    }

    private static void clicked(Map<String, Object> p, String slackUser, User user) {
        Map<String, Object> action = (Map<String, Object>) ((List<Object>) p.get('actions'))[0];
        String actionId = (String) action.get('action_id');
        Id appId = (Id) action.get('value');
        // From a channel post: rewrite that post afterwards. From the Home tab: Home refreshes by itself.
        Map<String, Object> container = (Map<String, Object>) p.get('container');
        String channel = (String) container.get('channel_id');
        String ts = (String) container.get('message_ts');
        Map<String, Object> message = (Map<String, Object>) p.get('message');
        List<Object> blocks = message == null ? null : (List<Object>) message.get('blocks');
        // A card in the morning digest: answer in a thread under the digest instead of rewriting it.
        String blockId = (String) action.get('block_id');
        if (blockId != null && blockId.startsWith(OptimaSlackDigest.BLOCK_PREFIX)) {
            blocks = null;
        }

        if (user == null) {
            ephemeral(channel, slackUser, 'I couldn\'t match your Slack account to an Optima Salesforce user. '
                + 'Your Slack email must be the same as your Salesforce user email.');
            return;
        }
        if (actionId == OptimaSlackHome.REFRESH) {
            OptimaSlackHome.publish(user, slackUser);
            return;
        }
        if (actionId == ASSIGN) {
            publish(new Map<String, Object>{
                'kind' => 'slack_action', 'action' => 'assign', 'userId' => user.Id, 'slackUser' => slackUser,
                'appId' => appId, 'channel' => channel, 'ts' => ts, 'blocks' => blocks
            });
            return;
        }
        // Slack allows 3 seconds to open the pop-up: open it with the facts now, add the AI assessment after.
        Map<String, Object> view = decisionView(actionId, appId, user, channel, ts, null, true);
        Map<String, Object> res = call('views.open', new Map<String, Object>{ 'trigger_id' => p.get('trigger_id'), 'view' => view });
        if (res.get('ok') != true) {
            ephemeral(channel, slackUser, ':warning: Slack took too long to open the form (' + res.get('error')
                + '). Please click the button again.');
            return;
        }
        Map<String, Object> opened = (Map<String, Object>) res.get('view');
        if (view.containsKey('submit') && opened != null && opened.get('id') != null) {
            Map<String, Object> ai;
            try {
                ai = OptimaCopilotSummary.parseAi(OptimaCopilotService.generate(
                    OptimaCopilotSummary.prompt(OptimaCopilotSummary.build(appId), 'en')));
            } catch (Exception e) {
                System.debug(LoggingLevel.WARN, 'Optima pop-up assessment: ' + e.getMessage());
            }
            // Same input block ids, so anything already typed in the pop-up stays.
            call('views.update', new Map<String, Object>{
                'view_id' => opened.get('id'), 'view' => decisionView(actionId, appId, user, channel, ts, ai, false)
            });
        }
        if (ts == null) {
            return;
        }
        // The post is rewritten after the decision, so keep its blocks until then (callouts are done now).
        Database.upsert(new Optima_Copilot_Pending__c(
            Slack_User_Id__c = messageKey(ts), Action__c = 'message', Application__c = channel,
            Detail__c = JSON.serialize(blocks), Expires__c = Datetime.now().addDays(2)
        ), Optima_Copilot_Pending__c.Slack_User_Id__c, AccessLevel.SYSTEM_MODE);
    }

    private static void submitted(Map<String, Object> p, String slackUser, User user) {
        Map<String, Object> view = (Map<String, Object>) p.get('view');
        Map<String, Object> meta = (Map<String, Object>) JSON.deserializeUntyped((String) view.get('private_metadata'));
        if (user == null) {
            ephemeral((String) meta.get('channel'), slackUser, 'I couldn\'t match your Slack account to an Optima Salesforce user.');
            return;
        }
        Map<String, Object> values = (Map<String, Object>) ((Map<String, Object>) view.get('state')).get('values');
        publish(new Map<String, Object>{
            'kind' => 'slack_action',
            'action' => view.get('callback_id') == APPROVE ? 'approve' : 'reject',
            'userId' => user.Id, 'slackUser' => slackUser,
            'appId' => meta.get('appId'), 'channel' => meta.get('channel'), 'ts' => meta.get('ts'),
            'amount' => inputValue(values, 'amount'), 'text' => inputValue(values, 'text')
        });
    }

    @TestVisible
    private static Map<String, Object> decisionView(String actionId, Id appId, User user, String channel, String ts) {
        return decisionView(actionId, appId, user, channel, ts, null, true);
    }

    /** The pop-up for Approve / Reject: the loan summary (AI assessment when ready), then the decision fields.
     *  Or an explanation when the decision isn't possible now. */
    private static Map<String, Object> decisionView(String actionId, Id appId, User user, String channel, String ts,
            Map<String, Object> ai, Boolean aiPending) {
        ApplicationForm app = application(appId);
        String applicant = LoanAgentService.applicantName(app);
        Boolean approve = actionId == APPROVE;
        String title = approve ? 'Final approval' : 'Reject application';

        if (app.Status__c != PENDING_MANAGER) {
            return notice(title, '*' + app.Name + '* is now *' + app.Status__c + '*, so there is nothing to decide here.');
        }
        if (!OptimaActor.userHasPermission(user.Id, LoanReviewService.MANAGER_PERMISSION)) {
            return notice(title, 'Only loan managers can approve or reject applications waiting for the manager.');
        }
        if (approve) {
            List<String> open = OptimaDocumentChecklistService.unverifiedRequired(app.Id);
            if (!open.isEmpty()) {
                return notice(title, '*' + app.Name + '* can\'t be approved until every required document is verified.\n'
                    + 'Not verified: ' + String.join(open, ', ') + '.');
            }
        }

        List<Object> blocks;
        try {
            blocks = OptimaCopilotSummary.modalBlocks(OptimaCopilotSummary.build(appId), ai, 'en', aiPending);
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Optima pop-up summary: ' + e.getMessage());
            blocks = new List<Object>{
                section('*' + app.Name + '* · ' + applicant + '\n' + (app.Product_Name__c == null ? '' : app.Product_Name__c + ' · ')
                    + 'Requested ' + LoanAgentService.amount(app.Requested_Amount__c))
            };
        }
        blocks.add(new Map<String, Object>{ 'type' => 'divider' });
        if (approve) {
            blocks.add(input('amount', 'Approved amount (USD)', false,
                app.Requested_Amount__c == null ? null : String.valueOf(app.Requested_Amount__c.setScale(2)), true));
            blocks.add(input('text', 'Comment', true, null, false));
        } else {
            blocks.add(input('text', 'Reason for rejection', true, null, true));
            blocks.add(context('The applicant\'s Lead is closed as Unqualified.'));
        }
        return new Map<String, Object>{
            'type' => 'modal',
            'callback_id' => actionId,
            'title' => plain(title),
            'submit' => plain(approve ? 'Approve' : 'Reject'),
            'close' => plain('Cancel'),
            'private_metadata' => JSON.serialize(new Map<String, Object>{ 'appId' => appId, 'channel' => channel, 'ts' => ts }),
            'blocks' => blocks
        };
    }

    private static ApplicationForm application(Id appId) {
        return [
            SELECT Id, Name, Status__c, Product_Name__c, Requested_Amount__c,
                Primary_Applicant__r.FirstName, Primary_Applicant__r.LastName
            FROM ApplicationForm WHERE Id = :appId WITH SYSTEM_MODE
        ];
    }

    private static void publish(Map<String, Object> payload) {
        lastActions.add(payload);
        Database.SaveResult r = EventBus.publish(new Optima_Copilot_Request__e(Payload__c = JSON.serialize(payload)));
        if (!r.isSuccess()) {
            System.debug(LoggingLevel.ERROR, 'Optima Slack action not published: ' + r.getErrors());
        }
    }

    // ---------- 2. Decide ----------

    public static void decide(Map<String, Object> p) {
        PostUpdate post = new PostUpdate((String) p.get('channel'), (String) p.get('ts'), (String) p.get('slackUser'));
        post.blocks = (List<Object>) p.get('blocks');
        try {
            Id userId = (Id) p.get('userId');
            User user = [SELECT Id, Name, FirstName FROM User WHERE Id = :userId WITH SYSTEM_MODE];
            Id appId = (Id) p.get('appId');
            String action = (String) p.get('action');
            OptimaActor.actAs(user);
            if (action == 'assign') {
                ApplicationForm app = application(appId);
                if (!OptimaActor.userHasPermission(user.Id, LoanReviewService.OFFICER_PERMISSION)
                        && !OptimaActor.userHasPermission(user.Id, LoanReviewService.MANAGER_PERMISSION)) {
                    post.fail('Only loan officers and managers can take applications.');
                } else if (!OptimaHomeController.isInReview(app.Status__c)) {
                    post.fail(app.Name + ' is ' + app.Status__c + ', so it can\'t be assigned.');
                } else {
                    Database.update(new ApplicationForm(Id = appId, OwnerId = user.Id), AccessLevel.SYSTEM_MODE);
                    post.done(':bust_in_silhouette: *Taken by ' + user.Name + '*', false);
                }
            } else {
                String text = (String) p.get('text');
                LoanReviewService.Outcome outcome;
                if (action == 'approve') {
                    Decimal amount = String.isBlank((String) p.get('amount')) ? null : parseAmount((String) p.get('amount'));
                    outcome = LoanReviewService.finalApprove(appId, amount, text);
                    if (outcome.success) {
                        ApplicationForm app = [SELECT Approved_Amount__c FROM ApplicationForm WHERE Id = :appId WITH SYSTEM_MODE];
                        post.done(':white_check_mark: *Approved by ' + user.Name + '* · ' + LoanAgentService.amount(app.Approved_Amount__c)
                            + (String.isBlank(text) ? '' : '\n_' + text.trim() + '_'), true);
                    }
                } else {
                    outcome = LoanReviewService.reject(appId, text);
                    if (outcome.success) {
                        post.done(':x: *Rejected by ' + user.Name + '*\n_' + text.trim() + '_', true);
                    }
                }
                if (!outcome.success) {
                    post.fail(outcome.message);
                }
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Optima Slack action: ' + e.getTypeName() + ': ' + e.getMessage() + '\n' + e.getStackTraceString());
            post.fail(e.getMessage());
        } finally {
            OptimaActor.clear();
        }
        lastUpdates.add(post);
        if (!Test.isRunningTest()) {
            System.enqueueJob(post);
        }
    }

    /** "$8,000", "8000.50", "8.000" (thousands) -> number; null when it isn't one. */
    public static Decimal parseAmount(String value) {
        if (String.isBlank(value)) {
            return null;
        }
        String clean = value.replaceAll('[^0-9.,]', '');
        clean = clean.contains(',') && !clean.contains('.') && clean.substringAfterLast(',').length() == 2
            ? clean.replace(',', '.') : clean.replace(',', '');
        try {
            Decimal d = Decimal.valueOf(clean);
            return d > 0 ? d : null;
        } catch (Exception e) {
            return null;
        }
    }

    // ---------- 3. Update ----------

    public class PostUpdate implements Queueable, Database.AllowsCallouts {
        public String channel;
        public String ts;
        public String slackUser;
        public List<Object> blocks;
        public Boolean success = false;
        public String text;
        /** Decisions came through a pop-up, so the post's blocks were stored when it opened. */
        public Boolean storedBlocks = false;

        public PostUpdate(String channel, String ts, String slackUser) {
            this.channel = channel;
            this.ts = ts;
            this.slackUser = slackUser;
        }

        public void done(String text, Boolean storedBlocks) {
            this.success = true;
            this.text = text;
            this.storedBlocks = storedBlocks;
        }

        public void fail(String text) {
            this.success = false;
            this.text = text;
        }

        public void execute(QueueableContext context) {
            if (!success) {
                ephemeral(channel, slackUser, ':warning: ' + text);
                return;
            }
            if (ts == null) {
                return;
            }
            Optima_Copilot_Pending__c stored;
            if (storedBlocks) {
                List<Optima_Copilot_Pending__c> rows = [
                    SELECT Id, Detail__c FROM Optima_Copilot_Pending__c WHERE Slack_User_Id__c = :messageKey(ts) WITH SYSTEM_MODE LIMIT 1
                ];
                if (!rows.isEmpty()) {
                    stored = rows[0];
                    blocks = (List<Object>) JSON.deserializeUntyped(stored.Detail__c);
                }
            }
            if (blocks == null) {
                call('chat.postMessage', new Map<String, Object>{ 'channel' => channel, 'thread_ts' => ts, 'text' => text });
            } else {
                call('chat.update', new Map<String, Object>{
                    'channel' => channel, 'ts' => ts, 'text' => text, 'blocks' => decided(blocks, text)
                });
            }
            if (stored != null) {
                Database.delete(stored, AccessLevel.SYSTEM_MODE);
            }
        }
    }

    /** The post without its action buttons (link buttons stay), plus who decided what. */
    @TestVisible
    private static List<Object> decided(List<Object> blocks, String outcome) {
        List<Object> result = new List<Object>();
        List<Object> links = new List<Object>();
        Object footer;
        for (Object o : blocks) {
            Map<String, Object> block = (Map<String, Object>) o;
            if (block.get('type') == 'actions') {
                for (Object e : (List<Object>) block.get('elements')) {
                    if (((Map<String, Object>) e).get('url') != null) {
                        links.add(e);
                    }
                }
            } else if (block.get('type') == 'context') {
                footer = block;
            } else {
                result.add(block);
            }
        }
        result.add(section(outcome));
        if (!links.isEmpty()) {
            result.add(new Map<String, Object>{ 'type' => 'actions', 'elements' => links });
        }
        if (footer != null) {
            result.add(footer);
        }
        return result;
    }

    // ---------- Slack ----------

    private static String messageKey(String ts) {
        return 'M' + ts;
    }

    /** Only this person sees it: a private note in the channel, or a DM when the click came from the Home tab. */
    private static void ephemeral(String channel, String slackUser, String text) {
        if (channel == null) {
            call('chat.postMessage', new Map<String, Object>{ 'channel' => slackUser, 'text' => text });
            return;
        }
        call('chat.postEphemeral', new Map<String, Object>{ 'channel' => channel, 'user' => slackUser, 'text' => text });
    }

    private static Map<String, Object> call(String method, Map<String, Object> body) {
        lastCalls.add(new Map<String, Object>{ 'method' => method, 'body' => body });
        HttpRequest req = new HttpRequest();
        req.setEndpoint(API + method);
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/json; charset=utf-8');
        req.setTimeout(TIMEOUT_MS);
        req.setBody(JSON.serialize(body));
        try {
            Map<String, Object> res = (Map<String, Object>) JSON.deserializeUntyped(new Http().send(req).getBody());
            if (res.get('ok') != true) {
                System.debug(LoggingLevel.ERROR, 'Slack ' + method + ' failed: ' + JSON.serialize(res));
            }
            return res;
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Slack ' + method + ' failed: ' + e.getMessage());
            return new Map<String, Object>{ 'ok' => false, 'error' => e.getMessage() };
        }
    }

    private static String inputValue(Map<String, Object> values, String blockId) {
        Map<String, Object> block = (Map<String, Object>) values.get(blockId);
        return block == null ? null : (String) ((Map<String, Object>) block.get('value')).get('value');
    }

    private static Map<String, Object> notice(String title, String text) {
        return new Map<String, Object>{
            'type' => 'modal', 'title' => plain(title), 'close' => plain('OK'),
            'blocks' => new List<Object>{ section(':information_source: ' + text) }
        };
    }

    private static Map<String, Object> input(String blockId, String label, Boolean multiline, String initial, Boolean required) {
        Map<String, Object> element = new Map<String, Object>{
            'type' => 'plain_text_input', 'action_id' => 'value', 'multiline' => multiline
        };
        if (initial != null) {
            element.put('initial_value', initial);
        }
        return new Map<String, Object>{
            'type' => 'input', 'block_id' => blockId, 'label' => plain(label), 'optional' => !required, 'element' => element
        };
    }

    private static Map<String, Object> section(String text) {
        return new Map<String, Object>{ 'type' => 'section', 'text' => new Map<String, Object>{ 'type' => 'mrkdwn', 'text' => text } };
    }

    private static Map<String, Object> context(String text) {
        return new Map<String, Object>{ 'type' => 'context', 'elements' => new List<Object>{
            new Map<String, Object>{ 'type' => 'mrkdwn', 'text' => text } } };
    }

    private static Map<String, Object> plain(String text) {
        return new Map<String, Object>{ 'type' => 'plain_text', 'text' => text.abbreviate(24) };
    }
}