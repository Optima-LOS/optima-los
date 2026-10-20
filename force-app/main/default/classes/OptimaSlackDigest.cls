/**
 * Morning digest in Slack (DM) for every member of the Loan Review and Manager Approval queues:
 * what is in their queue, what is overdue, documents to verify, applicants who owe information,
 * approvals waiting (managers) and today's tasks. Scheduled daily; see scheduleDaily().
 */
public without sharing class OptimaSlackDigest implements Schedulable {

    public static final String JOB_NAME = 'Optima Slack morning digest';
    private static final Integer OVERDUE_HOURS = 48;
    private static final Set<String> ACTIVE = new Set<String>{ 'Submitted', 'Under Review', 'Pending Manager Approval' };

    public void execute(SchedulableContext context) {
        SlackNotificationService.notify(buildAll());
    }

    /** One digest per active queue member with something to say. */
    public static List<SlackNotificationService.Notification> buildAll() {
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
        if (everyone.isEmpty()) {
            return new List<SlackNotificationService.Notification>();
        }

        Datetime overdueBefore = Datetime.now().addHours(-OVERDUE_HOURS);
        Map<Id, Integer> mine = new Map<Id, Integer>();
        Map<Id, Integer> overdue = new Map<Id, Integer>();
        Map<Id, Integer> waiting = new Map<Id, Integer>();
        Map<Id, Integer> myApprovals = new Map<Id, Integer>();
        Set<Id> myAppIds = new Set<Id>();
        Map<Id, Id> ownerByApp = new Map<Id, Id>();
        for (ApplicationForm app : [
            SELECT Id, OwnerId, Status__c, Submitted_Date__c FROM ApplicationForm
            WHERE OwnerId IN :everyone AND Status__c IN ('Submitted', 'Under Review', 'Pending Manager Approval', 'More Information Required')
            WITH SYSTEM_MODE
        ]) {
            if (app.Status__c == 'More Information Required') {
                bump(waiting, app.OwnerId);
                continue;
            }
            if (app.Status__c == 'Pending Manager Approval') {
                bump(myApprovals, app.OwnerId);
            }
            bump(mine, app.OwnerId);
            if (app.Submitted_Date__c != null && app.Submitted_Date__c < overdueBefore) {
                bump(overdue, app.OwnerId);
            }
            myAppIds.add(app.Id);
            ownerByApp.put(app.Id, app.OwnerId);
        }
        Map<Id, Integer> docs = new Map<Id, Integer>();
        if (!myAppIds.isEmpty()) {
            for (DocumentChecklistItem d : [
                SELECT ParentRecordId FROM DocumentChecklistItem WHERE ParentRecordId IN :myAppIds AND Status = 'Pending' WITH SYSTEM_MODE
            ]) {
                bump(docs, ownerByApp.get(d.ParentRecordId));
            }
        }
        Integer reviewQueueSize = [SELECT COUNT() FROM ApplicationForm WHERE OwnerId = :reviewQueue AND Status__c IN :ACTIVE WITH SYSTEM_MODE];
        Integer approvalQueueSize = [SELECT COUNT() FROM ApplicationForm WHERE OwnerId = :managerQueue AND Status__c IN :ACTIVE WITH SYSTEM_MODE];
        Map<Id, Integer> tasks = new Map<Id, Integer>();
        for (Task t : [
            SELECT OwnerId FROM Task WHERE OwnerId IN :everyone AND IsClosed = false AND ActivityDate <= TODAY WITH SYSTEM_MODE
        ]) {
            bump(tasks, t.OwnerId);
        }

        List<SlackNotificationService.Notification> result = new List<SlackNotificationService.Notification>();
        for (User u : [SELECT Id, FirstName, Email FROM User WHERE Id IN :everyone AND IsActive = true WITH SYSTEM_MODE]) {
            if (String.isBlank(u.Email)) {
                continue;
            }
            Boolean isManager = managers.contains(u.Id);
            SlackNotificationService.Notification n = new SlackNotificationService.Notification(
                'LOAN_REVIEW', SlackNotificationService.Status.INFO,
                'Good morning' + (String.isBlank(u.FirstName) ? '' : ', ' + u.FirstName) + '. Your day in Optima LOS'
            ).toUser(u.Email);
            if (isManager) {
                n.addField('Approvals waiting (team)', approvalQueueSize);
                n.addField('Approvals with you', get(myApprovals, u.Id));
            } else {
                n.addField('In your queue', get(mine, u.Id));
                n.addField('Overdue (48h+)', get(overdue, u.Id));
                n.addField('Documents to verify', get(docs, u.Id));
                n.addField('Waiting on applicants', get(waiting, u.Id));
                n.addField('Unassigned in Loan Review', reviewQueueSize);
            }
            n.addField('Tasks due today', get(tasks, u.Id));
            n.addButton('Open Optima LOS', URL.getOrgDomainUrl().toExternalForm() + '/lightning/page/home', 'primary');
            result.add(n);
        }
        return result;
    }

    /** Schedules the digest every day at the given hour (the scheduling user's time zone). */
    public static void scheduleDaily(Integer hour) {
        for (CronTrigger c : [SELECT Id FROM CronTrigger WHERE CronJobDetail.Name = :JOB_NAME]) {
            System.abortJob(c.Id);
        }
        System.schedule(JOB_NAME, '0 0 ' + hour + ' * * ?', new OptimaSlackDigest());
    }

    private static void bump(Map<Id, Integer> counts, Id key) {
        if (key != null) {
            counts.put(key, get(counts, key) + 1);
        }
    }

    private static Integer get(Map<Id, Integer> counts, Id key) {
        return counts.containsKey(key) ? counts.get(key) : 0;
    }
}
