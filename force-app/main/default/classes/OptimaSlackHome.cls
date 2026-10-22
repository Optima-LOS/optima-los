/**
 * Optima Loan Agent's Home tab in Slack: a personal loan dashboard.
 * - Loan officers: their numbers, their applications with document progress and next step, applicants who owe
 *   information, unassigned applications (Assign to me) and tasks due.
 * - Loan managers: approvals waiting (Approve / Reject pop-ups), month numbers and the team pipeline.
 * People with both permissions see both. Same data as the Optima home page (OptimaHomeController).
 *
 * Two layouts: cards (card / carousel / data_visualization blocks, 2026) and the classic text layout.
 * Cards are published first; if Slack rejects them (a workspace or client without the new blocks),
 * the classic layout is published instead, so the tab is never blank.
 *
 * Published (views.publish) when someone opens the Home tab (app_home_opened), when they press Refresh,
 * and for every officer and manager when an application changes status or owner (requestRefresh).
 * Buttons are handled by OptimaSlackActions, exactly as on channel posts. The card helpers are shared
 * with the morning digest (OptimaSlackDigest).
 */
public without sharing class OptimaSlackHome {

    public static final String REFRESH = 'optima_home_refresh';
    private static final String PUBLISH_ENDPOINT = 'callout:Slack_API/api/views.publish';
    private static final String PENDING_MANAGER = 'Pending Manager Approval';
    private static final Integer MAX_ITEMS = 8;
    private static final Integer MAX_CARDS = 10;
    private static final Integer TIMEOUT_MS = 10000;
    private static final Set<String> ROLE_SETS = new Set<String>{ 'Optima_Loan_Officer', 'Optima_Loan_Manager' };
    // Chart categories are limited to 20 characters.
    private static final Map<String, String> SHORT_STAGE = new Map<String, String>{
        'More Information Required' => 'More info needed', 'Pending Manager Approval' => 'Manager approval'
    };

    // Tests that only touch loan records must not publish Home refreshes; Home tests switch this on.
    @TestVisible private static Boolean refreshInTests = false;
    // Home tests that check the card-to-classic fallback switch this on (with a callout mock).
    @TestVisible private static Boolean sendInTests = false;
    @TestVisible private static List<Map<String, Object>> lastPublished = new List<Map<String, Object>>();
    private static Boolean refreshRequested = false;

    @TestVisible
    private static Boolean refreshWasRequested() {
        return refreshRequested;
    }

    // ---------- When to refresh ----------

    /** After insert / update of applications: any status or owner change refreshes every officer's and manager's Home. */
    public static void requestRefresh(List<ApplicationForm> forms, Map<Id, ApplicationForm> oldMap) {
        try {
            if (refreshRequested || (Test.isRunningTest() && !refreshInTests)) {
                return;
            }
            Boolean changed = false;
            for (ApplicationForm form : forms) {
                ApplicationForm before = oldMap == null ? null : oldMap.get(form.Id);
                if (before == null ? OptimaHomeController.isInReview(form.Status__c)
                        : form.Status__c != before.Status__c || form.OwnerId != before.OwnerId) {
                    changed = true;
                    break;
                }
            }
            if (!changed) {
                return;
            }
            refreshRequested = true;
            // An event, so it works for the website guest and inside background jobs alike.
            Database.SaveResult r = EventBus.publish(new Optima_Copilot_Request__e(
                Payload__c = JSON.serialize(new Map<String, Object>{ 'kind' => 'home_refresh' })));
            if (!r.isSuccess()) {
                System.debug(LoggingLevel.ERROR, 'Slack Home refresh not published: ' + r.getErrors());
            }
        } catch (Exception e) {
            // Never block a loan change because of Slack.
            System.debug(LoggingLevel.ERROR, 'Slack Home refresh: ' + e.getMessage());
        }
    }

    /** Publishes Home for one Slack member (opened the tab) or for all officers and managers (slackUser null). */
    public class Publish implements Queueable, Database.AllowsCallouts {
        private final String slackUser;

        public Publish(String slackUser) {
            this.slackUser = slackUser;
        }

        public void execute(QueueableContext context) {
            if (slackUser != null) {
                publish(OptimaCopilotService.matchUser(slackUser), slackUser);
                return;
            }
            Set<Id> userIds = new Set<Id>();
            for (PermissionSetAssignment psa : [
                SELECT AssigneeId FROM PermissionSetAssignment
                WHERE PermissionSet.Name IN :ROLE_SETS AND Assignee.IsActive = true
                WITH SYSTEM_MODE
            ]) {
                userIds.add(psa.AssigneeId);
            }
            for (User u : [SELECT Id, Name, FirstName, Email, TimeZoneSidKey FROM User WHERE Id IN :userIds WITH SYSTEM_MODE]) {
                String slackId = SlackNotificationService.slackUserId(u.Email.toLowerCase());
                if (slackId != null) {
                    publish(u, slackId);
                }
            }
        }
    }

    /** Publishes the card layout; falls back to the classic layout when Slack rejects the new blocks. */
    public static void publish(User user, String slackUser) {
        if (!send(slackUser, view(user))) {
            send(slackUser, classicView(user));
        }
    }

    /** False only when Slack refused the blocks themselves (worth retrying with the classic layout). */
    private static Boolean send(String slackUser, Map<String, Object> view) {
        Map<String, Object> body = new Map<String, Object>{ 'user_id' => slackUser, 'view' => view };
        lastPublished.add(body);
        if (Test.isRunningTest() && !sendInTests) {
            return true;
        }
        HttpRequest req = new HttpRequest();
        req.setEndpoint(PUBLISH_ENDPOINT);
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/json; charset=utf-8');
        req.setTimeout(TIMEOUT_MS);
        req.setBody(JSON.serialize(body));
        try {
            String res = new Http().send(req).getBody();
            if (res.contains('"ok":true')) {
                return true;
            }
            System.debug(LoggingLevel.ERROR, 'Slack views.publish failed for ' + slackUser + ': ' + res);
            return !blocksRejected(res);
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Slack views.publish failed: ' + e.getMessage());
            return true;
        }
    }

    /** Slack's answer when it doesn't accept a block (unknown type or field). */
    public static Boolean blocksRejected(String error) {
        return error != null && (error.contains('invalid_blocks') || error.contains('invalid_arguments'));
    }

    // ---------- The view ----------

    /** The card layout. */
    @TestVisible
    private static Map<String, Object> view(User user) {
        return build(user, true);
    }

    /** The classic text layout (fallback). */
    @TestVisible
    private static Map<String, Object> classicView(User user) {
        return build(user, false);
    }

    private static Map<String, Object> build(User user, Boolean cards) {
        List<Object> blocks = new List<Object>();
        if (user == null) {
            blocks.add(section(':wave: I couldn\'t match your Slack account to an Optima Salesforce user. '
                + 'Your Slack email must be the same as your Salesforce user email.'));
            return home(blocks);
        }
        Boolean officer = OptimaActor.userHasPermission(user.Id, LoanReviewService.OFFICER_PERMISSION);
        Boolean manager = OptimaActor.userHasPermission(user.Id, LoanReviewService.MANAGER_PERMISSION);
        String tz = String.isBlank(user.TimeZoneSidKey) ? 'America/El_Salvador' : user.TimeZoneSidKey;
        Datetime now = Datetime.now();

        blocks.add(header(greeting(Integer.valueOf(now.format('H', tz))) + ', ' + (String.isBlank(user.FirstName) ? user.Name : user.FirstName)));
        blocks.add(new Map<String, Object>{ 'type' => 'actions', 'elements' => new List<Object>{
            button(':arrows_counterclockwise: Refresh', REFRESH, null, null),
            linkButton('Open Optima in Salesforce', URL.getOrgDomainUrl().toExternalForm() + '/lightning/page/home')
        } });
        blocks.add(context('Updated ' + now.format('d MMM, h:mm a', tz) + ' · Ask me anything in the Messages tab, e.g. _status of AF-12_'));

        if (!officer && !manager) {
            blocks.add(section('Optima Loan Agent is for loan officers and loan managers. Ask your admin for the Optima Loan Officer or Loan Manager permission set.'));
            return home(blocks);
        }
        OptimaHomeController.Summary s = OptimaHomeController.summaryFor(user.Id, user.FirstName);
        if (manager) {
            if (cards) {
                addManagerCards(blocks, s);
            } else {
                addManager(blocks, s);
            }
        }
        if (officer) {
            if (cards) {
                addOfficerCards(blocks, s);
            } else {
                addOfficer(blocks, s);
            }
        }
        addTasks(blocks, s);
        return home(blocks);
    }

    // ---------- Card layout ----------

    private static void addOfficerCards(List<Object> blocks, OptimaHomeController.Summary s) {
        blocks.add(divider());
        blocks.add(header('My work'));
        blocks.add(carousel(new List<Object>{
            statCard(String.valueOf(s.myQueue), 'My queue'),
            statCard((s.myOverdue > 0 ? ':red_circle: ' : '') + s.myOverdue, 'Overdue (' + s.waitingHours + 'h+)'),
            statCard(String.valueOf(s.docsToVerify), 'Documents to verify'),
            statCard(String.valueOf(s.myDecisionsWeek), 'My decisions this week')
        }));

        if (s.mine.isEmpty()) {
            blocks.add(section(':tada: _Nothing in your queue. Take one from the unassigned list below._'));
        } else {
            blocks.add(section('*Needs you now*'));
            blocks.add(carousel(workCards(s.mine, MAX_CARDS, s.waitingHours, false, null)));
            more(blocks, s.mine.size(), MAX_CARDS);
        }

        if (!s.waitingOnApplicant.isEmpty()) {
            List<String> lines = new List<String>();
            for (OptimaHomeController.WorkItem w : first(s.waitingOnApplicant, MAX_ITEMS)) {
                lines.add(':hourglass_flowing_sand: *' + w.name + '* · ' + esc(who(w)) + waiting(w) + (w.mine ? '' : ' · ' + esc(w.ownerName)));
            }
            blocks.add(section('*Waiting on applicants (' + s.waitingOnApplicant.size() + ')*\n' + String.join(lines, '\n')));
        }

        List<OptimaHomeController.WorkItem> unassigned = unassigned(s);
        blocks.add(section('*Unassigned in Loan Review (' + unassigned.size() + ')*'
            + (unassigned.isEmpty() ? '\n:white_check_mark: _All caught up._' : '')));
        if (!unassigned.isEmpty()) {
            blocks.add(carousel(workCards(unassigned, MAX_CARDS, s.waitingHours, true, null)));
            more(blocks, unassigned.size(), MAX_CARDS);
        }
    }

    private static void addManagerCards(List<Object> blocks, OptimaHomeController.Summary s) {
        List<OptimaHomeController.WorkItem> approvals = approvals(s, false);
        Decimal waitingAmount = 0;
        for (OptimaHomeController.WorkItem w : approvals) {
            waitingAmount += w.amount == null ? 0 : w.amount;
        }
        blocks.add(divider());
        blocks.add(header('Approvals'));
        blocks.add(carousel(new List<Object>{
            statCard(String.valueOf(approvals.size()), 'Waiting for approval'),
            statCard(LoanAgentService.amount(waitingAmount), 'Amount waiting'),
            statCard(String.valueOf(s.approvedThisMonth), 'Approved this month'),
            statCard(LoanAgentService.amount(s.approvedAmountThisMonth), 'Approved amount (month)')
        }));
        if (approvals.isEmpty()) {
            blocks.add(section(':tada: _No applications are waiting for your approval._'));
        } else {
            blocks.add(carousel(approvalCards(approvals, MAX_CARDS, null)));
            more(blocks, approvals.size(), MAX_CARDS);
        }

        List<String> categories = new List<String>();
        List<Object> points = new List<Object>();
        Integer total = 0;
        for (OptimaHomeController.StageCount sc : s.stages) {
            String label = (SHORT_STAGE.containsKey(sc.stage) ? SHORT_STAGE.get(sc.stage) : sc.stage).left(20);
            categories.add(label);
            points.add(new Map<String, Object>{ 'label' => label, 'value' => sc.count });
            total += sc.count;
        }
        if (total == 0) {
            blocks.add(section('*Team pipeline*\n_No applications yet._'));
        } else {
            blocks.add(new Map<String, Object>{
                'type' => 'data_visualization', 'title' => 'Team pipeline',
                'chart' => new Map<String, Object>{
                    'type' => 'bar',
                    'series' => new List<Object>{ new Map<String, Object>{ 'name' => 'Applications', 'data' => points } },
                    'axis_config' => new Map<String, Object>{ 'categories' => categories, 'y_label' => 'Applications' }
                }
            });
        }
        if (s.avgDecisionDays != null) {
            blocks.add(context('Average time to decision: ' + s.avgDecisionDays.setScale(1) + ' days'));
        }
    }

    // ---------- Cards (shared with the morning digest) ----------

    /** Applications waiting for the manager; onlyMine keeps the ones owned by this person. */
    public static List<OptimaHomeController.WorkItem> approvals(OptimaHomeController.Summary s, Boolean onlyMine) {
        List<OptimaHomeController.WorkItem> result = new List<OptimaHomeController.WorkItem>();
        for (List<OptimaHomeController.WorkItem> items : new List<List<OptimaHomeController.WorkItem>>{ s.mine, s.team }) {
            for (OptimaHomeController.WorkItem w : items) {
                if (w.status == PENDING_MANAGER && (!onlyMine || w.mine)) {
                    result.add(w);
                }
            }
        }
        return result;
    }

    /** Applications nobody has taken yet in Loan Review. */
    public static List<OptimaHomeController.WorkItem> unassigned(OptimaHomeController.Summary s) {
        List<OptimaHomeController.WorkItem> result = new List<OptimaHomeController.WorkItem>();
        for (OptimaHomeController.WorkItem w : s.team) {
            if (w.queueOwned && w.status != PENDING_MANAGER) {
                result.add(w);
            }
        }
        return result;
    }

    /** One card per application: urgency, applicant, product and amount, document progress, waiting time, next step.
     *  assign adds "Assign to me"; blockPrefix (digest) tags each card so a click is answered in a thread. */
    public static List<Object> workCards(List<OptimaHomeController.WorkItem> items, Integer max, Integer waitingHours,
            Boolean assign, String blockPrefix) {
        List<Object> cards = new List<Object>();
        for (OptimaHomeController.WorkItem w : first(items, max)) {
            List<String> body = new List<String>();
            if (w.docsTotal > 0) {
                body.add(docsBar(w.docsVerified, w.docsTotal) + '  ' + w.docsVerified + '/' + w.docsTotal + ' docs verified');
            }
            body.add(w.status + (w.submittedDate == null ? '' : ' · waiting ' + duration(w.submittedDate)));
            if (w.nextAction != null) {
                body.add('→ _' + esc(w.nextAction) + '_');
            }
            List<Object> actions = new List<Object>();
            if (assign) {
                actions.add(button('Assign to me', OptimaSlackActions.ASSIGN, w.id, 'primary'));
            }
            actions.add(linkButton('Open', recordUrl(w.id)));
            cards.add(card(urgency(w, waitingHours) + ' *' + w.name + '* · ' + esc(applicant(w)), esc(productLine(w)),
                String.join(body, '\n'), actions, blockPrefix == null ? null : blockPrefix + w.id));
        }
        return cards;
    }

    /** One card per approval with the officer who sent it, how long it has waited, their comment and Approve / Reject. */
    public static List<Object> approvalCards(List<OptimaHomeController.WorkItem> approvals, Integer max, String blockPrefix) {
        List<OptimaHomeController.WorkItem> shown = first(approvals, max);
        Set<Id> ids = new Set<Id>();
        for (OptimaHomeController.WorkItem w : shown) {
            ids.add(w.id);
        }
        Map<Id, ApplicationForm> notes = ids.isEmpty() ? new Map<Id, ApplicationForm>() : new Map<Id, ApplicationForm>([
            SELECT Id, Officer_Comments__c, Officer_Reviewed_By__r.Name, Officer_Reviewed_Date__c
            FROM ApplicationForm WHERE Id IN :ids WITH SYSTEM_MODE
        ]);
        List<Object> cards = new List<Object>();
        for (OptimaHomeController.WorkItem w : shown) {
            ApplicationForm n = notes.get(w.id);
            List<String> body = new List<String>();
            if (w.docsTotal > 0) {
                body.add(docsBar(w.docsVerified, w.docsTotal) + '  ' + w.docsVerified + '/' + w.docsTotal + ' docs verified');
            }
            String sentBy = n?.Officer_Reviewed_By__r?.Name;
            if (sentBy != null || n?.Officer_Reviewed_Date__c != null) {
                body.add((sentBy == null ? 'Sent' : 'Sent by ' + esc(sentBy))
                    + (n?.Officer_Reviewed_Date__c == null ? '' : ' · waiting ' + duration(n.Officer_Reviewed_Date__c)));
            }
            if (String.isNotBlank(n?.Officer_Comments__c)) {
                body.add('“' + esc(n.Officer_Comments__c.abbreviate(90)) + '”');
            }
            cards.add(card(':scales: *' + w.name + '* · ' + esc(applicant(w)), esc(productLine(w)), String.join(body, '\n'),
                new List<Object>{
                    button('Approve', OptimaSlackActions.APPROVE, w.id, 'primary'),
                    button('Reject', OptimaSlackActions.REJECT, w.id, 'danger'),
                    linkButton('Open', recordUrl(w.id))
                }, blockPrefix == null ? null : blockPrefix + w.id));
        }
        return cards;
    }

    public static Map<String, Object> card(String title, String subtitle, String body, List<Object> actions, String blockId) {
        Map<String, Object> c = new Map<String, Object>{ 'type' => 'card', 'title' => mrkdwn(title.abbreviate(150)) };
        if (String.isNotBlank(subtitle)) {
            c.put('subtitle', mrkdwn(subtitle.abbreviate(150)));
        }
        if (String.isNotBlank(body)) {
            c.put('body', mrkdwn(body.abbreviate(200)));
        }
        if (actions != null && !actions.isEmpty()) {
            c.put('actions', actions);
        }
        if (blockId != null) {
            c.put('block_id', blockId);
        }
        return c;
    }

    /** A small number card: the value as the title, what it counts underneath. */
    public static Map<String, Object> statCard(String value, String label) {
        return card('*' + value + '*', label, null, null, null);
    }

    /** 1 to 10 cards side by side. */
    public static Map<String, Object> carousel(List<Object> cards) {
        List<Object> shown = new List<Object>();
        for (Integer i = 0; i < cards.size() && i < MAX_CARDS; i++) {
            shown.add(cards[i]);
        }
        return new Map<String, Object>{ 'type' => 'carousel', 'elements' => shown };
    }

    /** ▰▰▰▱ for 3 of 4 (at most 10 marks). */
    @TestVisible
    private static String docsBar(Integer done, Integer total) {
        if (total == null || total <= 0) {
            return '';
        }
        Integer marks = Math.min(total, 10);
        Integer filled = (Decimal.valueOf(Math.max(0, Math.min(done == null ? 0 : done, total))) * marks / total).intValue();
        return '▰'.repeat(filled) + '▱'.repeat(marks - filled);
    }

    /** Red past the overdue limit, yellow after a day, green otherwise. */
    @TestVisible
    private static String urgency(OptimaHomeController.WorkItem w, Integer waitingHours) {
        if (w.hoursWaiting == null) {
            return ':white_circle:';
        }
        return w.hoursWaiting > waitingHours ? ':red_circle:' : w.hoursWaiting > 24 ? ':large_yellow_circle:' : ':large_green_circle:';
    }

    private static String applicant(OptimaHomeController.WorkItem w) {
        return String.isBlank(w.applicant) ? 'Applicant' : w.applicant;
    }

    private static String productLine(OptimaHomeController.WorkItem w) {
        List<String> parts = new List<String>();
        if (w.product != null) {
            parts.add(w.product);
        }
        if (w.amount != null) {
            parts.add(LoanAgentService.amount(w.amount));
        }
        if (w.termMonths != null) {
            parts.add(w.termMonths.intValue() + ' months');
        }
        return String.join(parts, ' · ');
    }

    /** Slack requires &, <, > to be escaped in mrkdwn text. */
    public static String esc(String value) {
        return value == null ? '' : value.replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;');
    }

    private static void addOfficer(List<Object> blocks, OptimaHomeController.Summary s) {
        blocks.add(divider());
        blocks.add(header('My work'));
        blocks.add(fields(new List<String>{
            '*My queue*\n' + s.myQueue,
            '*Overdue (' + s.waitingHours + 'h+)*\n' + (s.myOverdue > 0 ? ':warning: ' + s.myOverdue : '0'),
            '*Documents to verify*\n' + s.docsToVerify,
            '*My decisions this week*\n' + s.myDecisionsWeek
        }));

        if (s.mine.isEmpty()) {
            blocks.add(section('_Nothing in your queue. Take one from the unassigned list below._'));
        }
        for (OptimaHomeController.WorkItem w : first(s.mine, MAX_ITEMS)) {
            Boolean overdue = w.hoursWaiting != null && w.hoursWaiting > s.waitingHours;
            String text = '*' + w.name + '* · ' + who(w) + amount(w) + '\n' + w.status
                + (w.docsTotal > 0 ? ' · docs ' + w.docsVerified + '/' + w.docsTotal + ' verified' : '')
                + waiting(w) + (overdue ? ' :warning:' : '')
                + (w.nextAction == null ? '' : '\n→ _' + w.nextAction + '_');
            blocks.add(sectionWithButton(text, linkButton('Open', recordUrl(w.id))));
        }
        more(blocks, s.mine.size(), MAX_ITEMS);

        if (!s.waitingOnApplicant.isEmpty()) {
            List<String> lines = new List<String>();
            for (OptimaHomeController.WorkItem w : first(s.waitingOnApplicant, MAX_ITEMS)) {
                lines.add('• *' + w.name + '* · ' + who(w) + waiting(w) + (w.mine ? '' : ' · ' + w.ownerName));
            }
            blocks.add(section('*Waiting on applicants (' + s.waitingOnApplicant.size() + ')*\n' + String.join(lines, '\n')));
        }

        List<OptimaHomeController.WorkItem> unassigned = unassigned(s);
        blocks.add(section('*Unassigned in Loan Review (' + unassigned.size() + ')*'
            + (unassigned.isEmpty() ? '\n_All caught up._' : '')));
        for (OptimaHomeController.WorkItem w : first(unassigned, MAX_ITEMS)) {
            blocks.add(section('*' + w.name + '* · ' + who(w) + amount(w) + waiting(w)));
            blocks.add(new Map<String, Object>{ 'type' => 'actions', 'elements' => new List<Object>{
                button('Assign to me', OptimaSlackActions.ASSIGN, w.id, 'primary'),
                linkButton('Open', recordUrl(w.id))
            } });
        }
        more(blocks, unassigned.size(), MAX_ITEMS);
    }

    private static void addManager(List<Object> blocks, OptimaHomeController.Summary s) {
        List<OptimaHomeController.WorkItem> approvals = approvals(s, false);
        Decimal waitingAmount = 0;
        for (OptimaHomeController.WorkItem w : approvals) {
            waitingAmount += w.amount == null ? 0 : w.amount;
        }
        Map<Id, ApplicationForm> officerNotes = new Map<Id, ApplicationForm>();
        Set<Id> ids = new Set<Id>();
        for (OptimaHomeController.WorkItem w : approvals) {
            ids.add(w.id);
        }
        if (!ids.isEmpty()) {
            officerNotes = new Map<Id, ApplicationForm>([
                SELECT Id, Officer_Comments__c, Officer_Reviewed_By__r.Name, Officer_Reviewed_Date__c
                FROM ApplicationForm WHERE Id IN :ids WITH SYSTEM_MODE
            ]);
        }

        blocks.add(divider());
        blocks.add(header('Approvals'));
        blocks.add(fields(new List<String>{
            '*Waiting for approval*\n' + approvals.size(),
            '*Amount waiting*\n' + LoanAgentService.amount(waitingAmount),
            '*Approved this month*\n' + s.approvedThisMonth,
            '*Approved amount (month)*\n' + LoanAgentService.amount(s.approvedAmountThisMonth)
        }));
        if (approvals.isEmpty()) {
            blocks.add(section('_No applications are waiting for your approval._'));
        }
        for (OptimaHomeController.WorkItem w : first(approvals, MAX_ITEMS)) {
            ApplicationForm notes = officerNotes.get(w.id);
            String sentBy = notes?.Officer_Reviewed_By__r?.Name;
            String since = notes?.Officer_Reviewed_Date__c == null ? '' : ' · waiting ' + duration(notes.Officer_Reviewed_Date__c);
            String text = '*' + w.name + '* · ' + who(w) + amount(w)
                + (w.docsTotal > 0 ? '\nDocs ' + w.docsVerified + '/' + w.docsTotal + ' verified' : '')
                + (sentBy == null ? '' : ' · sent by ' + sentBy) + since
                + (String.isBlank(notes?.Officer_Comments__c) ? '' : '\n> ' + notes.Officer_Comments__c.abbreviate(200));
            blocks.add(section(text));
            blocks.add(new Map<String, Object>{ 'type' => 'actions', 'elements' => new List<Object>{
                button('Approve', OptimaSlackActions.APPROVE, w.id, 'primary'),
                button('Reject', OptimaSlackActions.REJECT, w.id, 'danger'),
                linkButton('Open', recordUrl(w.id))
            } });
        }
        more(blocks, approvals.size(), MAX_ITEMS);

        List<String> stages = new List<String>();
        for (OptimaHomeController.StageCount sc : s.stages) {
            stages.add(sc.stage + ' *' + sc.count + '*');
        }
        blocks.add(section('*Team pipeline*\n' + String.join(stages, '  ·  ')));
        if (s.avgDecisionDays != null) {
            blocks.add(context('Average time to decision: ' + s.avgDecisionDays.setScale(1) + ' days'));
        }
    }

    private static void addTasks(List<Object> blocks, OptimaHomeController.Summary s) {
        if (s.tasks.isEmpty()) {
            return;
        }
        List<String> lines = new List<String>();
        for (OptimaHomeController.TaskItem t : s.tasks) {
            Boolean late = t.dueDate != null && t.dueDate < Date.today();
            lines.add('• ' + (late ? ':warning: ' : '') + t.subject
                + (t.dueDate == null ? '' : ' · ' + (t.dueDate == Date.today() ? 'today' : t.dueDate.format()))
                + (t.relatedName == null ? '' : ' · ' + t.relatedName));
        }
        blocks.add(divider());
        blocks.add(section('*Tasks due this week*\n' + String.join(lines, '\n')));
    }

    // ---------- Formatting ----------

    @TestVisible
    private static String greeting(Integer hour) {
        return hour < 12 ? ':sunny: Good morning' : hour < 18 ? ':wave: Good afternoon' : ':crescent_moon: Good evening';
    }

    private static List<OptimaHomeController.WorkItem> first(List<OptimaHomeController.WorkItem> items, Integer max) {
        List<OptimaHomeController.WorkItem> out = new List<OptimaHomeController.WorkItem>();
        for (Integer i = 0; i < items.size() && i < max; i++) {
            out.add(items[i]);
        }
        return out;
    }

    public static void more(List<Object> blocks, Integer total, Integer shown) {
        if (total > shown) {
            blocks.add(context('+ ' + (total - shown) + ' more in Salesforce'));
        }
    }

    private static String who(OptimaHomeController.WorkItem w) {
        return (String.isBlank(w.applicant) ? 'Applicant' : w.applicant) + (w.product == null ? '' : ' · ' + w.product);
    }

    private static String amount(OptimaHomeController.WorkItem w) {
        return w.amount == null ? '' : ' · ' + LoanAgentService.amount(w.amount);
    }

    private static String waiting(OptimaHomeController.WorkItem w) {
        return w.submittedDate == null ? '' : ' · waiting ' + duration(w.submittedDate);
    }

    @TestVisible
    private static String duration(Datetime since) {
        Long hours = (Datetime.now().getTime() - since.getTime()) / 3600000;
        return hours < 1 ? '<1h' : hours < 24 ? hours + 'h' : (hours / 24) + 'd';
    }

    public static String recordUrl(Id recordId) {
        return URL.getOrgDomainUrl().toExternalForm() + '/lightning/r/ApplicationForm/' + recordId + '/view';
    }

    public static String optimaHomeUrl() {
        return URL.getOrgDomainUrl().toExternalForm() + '/lightning/page/home';
    }

    private static Map<String, Object> home(List<Object> blocks) {
        while (blocks.size() > 100) {
            blocks.remove(blocks.size() - 1);
        }
        return new Map<String, Object>{ 'type' => 'home', 'blocks' => blocks };
    }

    public static Map<String, Object> header(String text) {
        return new Map<String, Object>{ 'type' => 'header', 'text' => new Map<String, Object>{
            'type' => 'plain_text', 'text' => text.abbreviate(150), 'emoji' => true } };
    }

    public static Map<String, Object> section(String text) {
        return new Map<String, Object>{ 'type' => 'section', 'text' => mrkdwn(text.abbreviate(3000)) };
    }

    private static Map<String, Object> sectionWithButton(String text, Map<String, Object> button) {
        Map<String, Object> s = section(text);
        s.put('accessory', button);
        return s;
    }

    private static Map<String, Object> fields(List<String> texts) {
        List<Object> f = new List<Object>();
        for (String t : texts) {
            f.add(mrkdwn(t));
        }
        return new Map<String, Object>{ 'type' => 'section', 'fields' => f };
    }

    public static Map<String, Object> context(String text) {
        return new Map<String, Object>{ 'type' => 'context', 'elements' => new List<Object>{ mrkdwn(text) } };
    }

    private static Map<String, Object> divider() {
        return new Map<String, Object>{ 'type' => 'divider' };
    }

    private static Map<String, Object> mrkdwn(String text) {
        return new Map<String, Object>{ 'type' => 'mrkdwn', 'text' => text };
    }

    public static Map<String, Object> button(String label, String actionId, Id value, String style) {
        Map<String, Object> b = new Map<String, Object>{
            'type' => 'button', 'action_id' => actionId,
            'text' => new Map<String, Object>{ 'type' => 'plain_text', 'text' => label, 'emoji' => true }
        };
        if (value != null) {
            b.put('value', String.valueOf(value));
        }
        if (style != null) {
            b.put('style', style);
        }
        return b;
    }

    private static Integer linkCount = 0;

    public static Map<String, Object> linkButton(String label, String url) {
        return new Map<String, Object>{
            'type' => 'button', 'action_id' => 'optima_link_home_' + (linkCount++), 'url' => url,
            'text' => new Map<String, Object>{ 'type' => 'plain_text', 'text' => label, 'emoji' => true }
        };
    }
}