/**
 * Morning digest in Slack (DM) for every member of the Loan Review and Manager Approval queues.
 * Leads with one line of what needs the person today (zero counts left out), then cards to act on:
 * - officers: their oldest applications (Open) and unassigned ones in Loan Review (Assign to me)
 * - managers: approvals waiting (Approve / Reject pop-ups)
 * Nothing to do: a short "All clear". Same data as the Home tab (OptimaHomeController).
 *
 * Cards use the 2026 card / carousel blocks. If Slack rejects them, the classic layout (counts as fields)
 * is sent instead. Clicks on digest cards are answered in a thread under the digest (block_id "digest_…").
 * Scheduled daily; see scheduleDaily().
 */
public without sharing class OptimaSlackDigest implements Schedulable {

    public static final String JOB_NAME = 'Optima Slack morning digest';
    /** Card block ids start with this, so OptimaSlackActions answers a click in a thread instead of rewriting the digest. */
    public static final String BLOCK_PREFIX = 'digest_';
    private static final Integer TOP = 3;

    public void execute(SchedulableContext context) {
        System.enqueueJob(new Send());
    }

    /** Sends every digest: cards first, the classic layout when Slack rejects the cards. */
    public class Send implements Queueable, Database.AllowsCallouts {
        public void execute(QueueableContext context) {
            for (Digest d : digests()) {
                SlackNotificationService.Result r = SlackNotificationService.sendBlocks(d.email, d.text, d.blocks);
                if (!r.success && OptimaSlackHome.blocksRejected(r.error)) {
                    SlackNotificationService.sendNow(d.classic);
                }
            }
        }
    }

    public class Digest {
        public String email;
        public String text;
        public List<Object> blocks;
        public SlackNotificationService.Notification classic;
    }

    /** The classic layout of every digest (the fallback). */
    public static List<SlackNotificationService.Notification> buildAll() {
        List<SlackNotificationService.Notification> result = new List<SlackNotificationService.Notification>();
        for (Digest d : digests()) {
            result.add(d.classic);
        }
        return result;
    }

    /** One digest per active queue member with a Slack-matchable email. */
    public static List<Digest> digests() {
        Id reviewQueue = OptimaRouting.queueId(OptimaRouting.REVIEW_QUEUE);
        Id managerQueue = OptimaRouting.queueId(OptimaRouting.MANAGER_QUEUE);
        Set<Id> officers = new Set<Id>();
        Set<Id> managers = new Set<Id>();
        for (GroupMember m : [
            SELECT GroupId, UserOrGroupId FROM GroupMember WHERE GroupId IN (:reviewQueue, :managerQueue) WITH SYSTEM_MODE
        ]) {
            if (m.UserOrGroupId.getSObjectType() == User.SObjectType) {
                (m.GroupId == managerQueue ? managers : officers).add(m.UserOrGroupId);
            }
        }
        Set<Id> everyone = new Set<Id>(officers);
        everyone.addAll(managers);
        List<Digest> result = new List<Digest>();
        for (User u : [SELECT Id, FirstName, Email FROM User WHERE Id IN :everyone AND IsActive = true WITH SYSTEM_MODE]) {
            if (String.isNotBlank(u.Email)) {
                result.add(build(u, officers.contains(u.Id), managers.contains(u.Id)));
            }
        }
        return result;
    }

    @TestVisible
    private static Digest build(User u, Boolean officer, Boolean manager) {
        OptimaHomeController.Summary s = OptimaHomeController.summaryFor(u.Id, u.FirstName);
        String name = String.isBlank(u.FirstName) ? '' : ', ' + u.FirstName;

        Integer waitingMine = 0;
        for (OptimaHomeController.WorkItem w : s.waitingOnApplicant) {
            if (w.mine) {
                waitingMine++;
            }
        }
        Integer tasksToday = 0;
        for (OptimaHomeController.TaskItem t : s.tasks) {
            if (t.dueDate != null && t.dueDate <= Date.today()) {
                tasksToday++;
            }
        }
        List<OptimaHomeController.WorkItem> unassigned = officer ? OptimaSlackHome.unassigned(s) : new List<OptimaHomeController.WorkItem>();
        List<OptimaHomeController.WorkItem> approvals = manager ? OptimaSlackHome.approvals(s, false) : new List<OptimaHomeController.WorkItem>();
        Decimal approvalAmount = 0;
        Integer approvalsWithMe = 0;
        for (OptimaHomeController.WorkItem w : approvals) {
            approvalAmount += w.amount == null ? 0 : w.amount;
            if (w.mine) {
                approvalsWithMe++;
            }
        }

        // What needs the person today, most urgent first; zeros are left out.
        List<String> parts = new List<String>();
        List<String> labels = new List<String>();
        List<Integer> values = new List<Integer>();
        if (manager) {
            addPart(parts, labels, values, approvals.size(), 'approval waiting', 'approvals waiting',
                approvals.isEmpty() ? '' : ' (' + LoanAgentService.amount(approvalAmount) + ')', 'Approvals waiting (team)');
            addPart(null, labels, values, approvalsWithMe, null, null, null, 'Approvals with you');
        }
        if (officer) {
            if (s.myOverdue > 0) {
                parts.add(':red_circle: *' + s.myOverdue + '* overdue');
            }
            addPart(null, labels, values, s.myOverdue, null, null, null, 'Overdue (48h+)');
            addPart(parts, labels, values, s.docsToVerify, 'document to verify', 'documents to verify', '', 'Documents to verify');
            addPart(parts, labels, values, s.myQueue, 'in your queue', 'in your queue', '', 'In your queue');
            addPart(parts, labels, values, unassigned.size(), 'unassigned', 'unassigned', '', 'Unassigned in Loan Review');
            addPart(parts, labels, values, waitingMine, 'waiting on an applicant', 'waiting on applicants', '', 'Waiting on applicants');
        }
        addPart(parts, labels, values, tasksToday, 'task due today', 'tasks due today', '', 'Tasks due today');

        Digest d = new Digest();
        d.email = u.Email;
        d.text = 'Good morning' + name + (parts.isEmpty() ? '. All clear today.' : ': ' + String.join(parts, ' · ').remove(':red_circle: ').remove('*'));

        List<Object> blocks = new List<Object>{ OptimaSlackHome.header(':sunny: Good morning' + name) };
        if (parts.isEmpty()) {
            blocks.add(OptimaSlackHome.section(':white_check_mark: *All clear.* Nothing needs you this morning.'));
        } else {
            blocks.add(OptimaSlackHome.section(String.join(parts, '  ·  ')));
        }
        if (!approvals.isEmpty()) {
            blocks.add(OptimaSlackHome.section('*Approvals waiting*'));
            blocks.add(OptimaSlackHome.carousel(OptimaSlackHome.approvalCards(approvals, TOP, BLOCK_PREFIX + 'a_')));
            OptimaSlackHome.more(blocks, approvals.size(), TOP);
        }
        if (officer && !s.mine.isEmpty()) {
            blocks.add(OptimaSlackHome.section('*Needs you now*'));
            blocks.add(OptimaSlackHome.carousel(OptimaSlackHome.workCards(s.mine, TOP, s.waitingHours, false, BLOCK_PREFIX + 'm_')));
            OptimaSlackHome.more(blocks, s.mine.size(), TOP);
        }
        if (!unassigned.isEmpty()) {
            blocks.add(OptimaSlackHome.section('*Unassigned in Loan Review*'));
            blocks.add(OptimaSlackHome.carousel(OptimaSlackHome.workCards(unassigned, TOP, s.waitingHours, true, BLOCK_PREFIX + 'u_')));
            OptimaSlackHome.more(blocks, unassigned.size(), TOP);
        }
        blocks.add(new Map<String, Object>{ 'type' => 'actions', 'elements' => new List<Object>{
            OptimaSlackHome.linkButton('Open Optima in Salesforce', OptimaSlackHome.optimaHomeUrl())
        } });
        blocks.add(OptimaSlackHome.context('Your live dashboard is in the *Home* tab · Reply here to ask anything, e.g. _status of AF-12_'));
        d.blocks = blocks;

        SlackNotificationService.Notification n = new SlackNotificationService.Notification(
            'LOAN_REVIEW', SlackNotificationService.Status.INFO, 'Good morning' + name + '. Your day with Optima Loan Agent'
        ).toUser(u.Email);
        for (Integer i = 0; i < labels.size(); i++) {
            n.addField(labels[i], values[i]);
        }
        if (labels.isEmpty()) {
            n.withMessage('All clear: nothing needs you this morning.');
        }
        n.addButton('Open Optima in Salesforce', OptimaSlackHome.optimaHomeUrl(), 'primary');
        d.classic = n;
        return d;
    }

    /** A non-zero count: "2 documents to verify" in the headline, and a field in the classic layout. */
    private static void addPart(List<String> parts, List<String> labels, List<Integer> values, Integer count,
            String one, String many, String suffix, String label) {
        if (count == null || count <= 0) {
            return;
        }
        if (parts != null) {
            parts.add('*' + count + '* ' + (count == 1 ? one : many) + suffix);
        }
        labels.add(label);
        values.add(count);
    }

    /** Schedules the digest every day at the given hour (the scheduling user's time zone). */
    public static void scheduleDaily(Integer hour) {
        for (CronTrigger c : [SELECT Id FROM CronTrigger WHERE CronJobDetail.Name = :JOB_NAME]) {
            System.abortJob(c.Id);
        }
        System.schedule(JOB_NAME, '0 0 ' + hour + ' * * ?', new OptimaSlackDigest());
    }
}
