/**
 * Backs the optimaHomeDashboard component: the loan officer's start screen.
 * - My queue / Team / Waiting on applicant, each application with its document progress and next action
 * - workload tiles, team pipeline and the officer's open tasks
 * - search, "assign to me" and "complete task"
 * Runs with the user's sharing, so everyone sees the applications they have access to.
 */
public with sharing class OptimaHomeController {

    public static final Integer WAITING_HOURS = 48;
    private static final List<String> STAGES = new List<String>{
        'Registered', 'In Progress', 'Submitted', 'Under Review', 'More Information Required',
        'Pending Manager Approval', 'Approved', 'Rejected'
    };
    private static final Set<String> ACTIVE = new Set<String>{ 'Submitted', 'Under Review', 'Pending Manager Approval' };
    private static final String WAITING_APPLICANT = 'More Information Required';
    private static final Set<String> IN_REVIEW = new Set<String>{
        'Submitted', 'Under Review', 'More Information Required', 'Pending Manager Approval'
    };

    public class Summary {
        @AuraEnabled public String firstName;
        @AuraEnabled public Integer waitingHours = WAITING_HOURS;
        @AuraEnabled public Integer myQueue = 0;
        @AuraEnabled public Integer docsToVerify = 0;
        @AuraEnabled public Integer myOverdue = 0;
        @AuraEnabled public Integer myDecisionsWeek = 0;
        @AuraEnabled public Integer teamInReview = 0;
        @AuraEnabled public Decimal teamInReviewAmount = 0;
        @AuraEnabled public Integer approvedThisMonth = 0;
        @AuraEnabled public Decimal approvedAmountThisMonth = 0;
        @AuraEnabled public Decimal avgDecisionDays;
        @AuraEnabled public List<StageCount> stages = new List<StageCount>();
        @AuraEnabled public List<WorkItem> mine = new List<WorkItem>();
        @AuraEnabled public List<WorkItem> team = new List<WorkItem>();
        @AuraEnabled public List<WorkItem> waitingOnApplicant = new List<WorkItem>();
        @AuraEnabled public List<TaskItem> tasks = new List<TaskItem>();
    }

    public class StageCount {
        @AuraEnabled public String stage;
        @AuraEnabled public Integer count;
    }

    public class WorkItem {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String applicant;
        @AuraEnabled public String product;
        @AuraEnabled public String status;
        @AuraEnabled public Decimal amount;
        @AuraEnabled public Decimal termMonths;
        @AuraEnabled public String ownerName;
        @AuraEnabled public Boolean mine;
        /** Owned by a queue (Loan Review or Manager Approval): nobody has taken it yet. */
        @AuraEnabled public Boolean queueOwned = false;
        @AuraEnabled public Datetime submittedDate;
        @AuraEnabled public Decimal hoursWaiting;
        @AuraEnabled public Datetime lastChanged;
        @AuraEnabled public Integer docsTotal = 0;
        @AuraEnabled public Integer docsVerified = 0;
        @AuraEnabled public Integer docsToVerify = 0;
        @AuraEnabled public Integer docsMissing = 0;
        @AuraEnabled public Integer docsRejected = 0;
        @AuraEnabled public String nextAction;
        @AuraEnabled public String nextTone;
    }

    public class TaskItem {
        @AuraEnabled public Id id;
        @AuraEnabled public String subject;
        @AuraEnabled public Date dueDate;
        @AuraEnabled public String priority;
        @AuraEnabled public Id relatedId;
        @AuraEnabled public String relatedName;
    }

    @AuraEnabled
    public static Summary getSummary() {
        return summaryFor(UserInfo.getUserId(), UserInfo.getFirstName());
    }

    /** The same summary for another user (Optima Copilot answers for the Slack member it matched). */
    public static Summary summaryFor(Id me, String firstName) {
        Summary s = new Summary();
        s.firstName = firstName;
        Datetime now = Datetime.now();

        addPipeline(s);
        addDecisions(s, me, now);

        Map<Id, WorkItem> items = new Map<Id, WorkItem>();
        Set<String> inReview = IN_REVIEW;
        for (ApplicationForm app : [
            SELECT Id, Name, Status__c, Product_Name__c, Product__r.Name_ES__c, Requested_Amount__c, Term_Months__c, OwnerId, Owner.Name,
                Submitted_Date__c, LastModifiedDate, Primary_Applicant__r.FirstName, Primary_Applicant__r.LastName
            FROM ApplicationForm
            WHERE Status__c IN :inReview
            WITH USER_MODE
            ORDER BY Submitted_Date__c ASC NULLS LAST
            LIMIT 200
        ]) {
            items.put(app.Id, item(app, me, now));
        }
        addDocuments(items);

        for (WorkItem w : items.values()) {
            w.nextAction = nextAction(w);
            if (w.status == WAITING_APPLICANT) {
                s.waitingOnApplicant.add(w);
            } else if (w.mine) {
                s.mine.add(w);
                s.myQueue++;
                s.docsToVerify += w.docsToVerify;
                if (w.hoursWaiting != null && w.hoursWaiting > WAITING_HOURS) {
                    s.myOverdue++;
                }
            } else {
                s.team.add(w);
            }
        }
        s.tasks = tasks(me);
        return s;
    }

    public static Boolean isInReview(String status) {
        return IN_REVIEW.contains(status);
    }

    /** Applications by number, applicant name or email (user's access). */
    @AuraEnabled
    public static List<WorkItem> searchApplications(String term) {
        String clean = term == null ? '' : term.trim();
        if (clean.length() < 2) {
            return new List<WorkItem>();
        }
        String pattern = '%' + clean + '%';
        String digits = clean.replaceAll('[^0-9]', '');
        String numberPattern = digits.length() > 0 ? '%' + digits : pattern;
        Id me = UserInfo.getUserId();
        Datetime now = Datetime.now();
        List<WorkItem> result = new List<WorkItem>();
        for (ApplicationForm app : [
            SELECT Id, Name, Status__c, Product_Name__c, Product__r.Name_ES__c, Requested_Amount__c, Term_Months__c, OwnerId, Owner.Name,
                Submitted_Date__c, LastModifiedDate, Primary_Applicant__r.FirstName, Primary_Applicant__r.LastName
            FROM ApplicationForm
            WHERE Name LIKE :numberPattern
                OR Primary_Applicant__r.FirstName LIKE :pattern
                OR Primary_Applicant__r.LastName LIKE :pattern
                OR Primary_Applicant__r.Email LIKE :pattern
                OR Product_Name__c LIKE :pattern
            WITH USER_MODE
            ORDER BY LastModifiedDate DESC
            LIMIT 8
        ]) {
            result.add(item(app, me, now));
        }
        return result;
    }

    /** Takes over an application. */
    @AuraEnabled
    public static void assignToMe(Id applicationId) {
        try {
            Database.update(new ApplicationForm(Id = applicationId, OwnerId = UserInfo.getUserId()), AccessLevel.USER_MODE);
        } catch (DmlException e) {
            throw new AuraHandledException(e.getDmlMessage(0));
        } catch (Exception e) {
            throw auraError(OptimaLosI18n.t('You cannot take over this application.', 'No puede asumir esta solicitud.'));
        }
    }

    @AuraEnabled
    public static void completeTask(Id taskId) {
        try {
            Database.update(new Task(Id = taskId, Status = 'Completed'), AccessLevel.USER_MODE);
        } catch (DmlException e) {
            throw new AuraHandledException(e.getDmlMessage(0));
        } catch (Exception e) {
            throw auraError(OptimaLosI18n.t('This task could not be completed.', 'No se pudo completar esta tarea.'));
        }
    }

    /** AuraHandledException whose message is also readable from Apex (tests). */
    private static AuraHandledException auraError(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }

    // ---------- pieces ----------

    private static void addPipeline(Summary s) {
        Map<String, Integer> byStage = new Map<String, Integer>();
        for (AggregateResult ar : [
            SELECT Status__c status, COUNT(Id) n, SUM(Requested_Amount__c) amount
            FROM ApplicationForm
            WITH USER_MODE
            GROUP BY Status__c
        ]) {
            String status = (String) ar.get('status');
            Integer n = (Integer) ar.get('n');
            byStage.put(status, n);
            if (IN_REVIEW.contains(status)) {
                s.teamInReview += n;
                Decimal amount = (Decimal) ar.get('amount');
                s.teamInReviewAmount += amount == null ? 0 : amount;
            }
        }
        for (String stage : STAGES) {
            StageCount sc = new StageCount();
            sc.stage = stage;
            sc.count = byStage.containsKey(stage) ? byStage.get(stage) : 0;
            s.stages.add(sc);
        }
    }

    private static void addDecisions(Summary s, Id me, Datetime now) {
        Date monthStart = Date.today().toStartOfMonth();
        Date weekStart = Date.today().toStartOfWeek();
        Decimal totalDays = 0;
        Integer decided = 0;
        Datetime since = now.addDays(-90);
        for (ApplicationForm app : [
            SELECT Status__c, Approved_Amount__c, Requested_Amount__c, Submitted_Date__c, Manager_Reviewed_Date__c,
                LastModifiedDate
            FROM ApplicationForm
            WHERE Status__c IN ('Approved', 'Rejected') AND LastModifiedDate >= :since
            WITH USER_MODE
            LIMIT 2000
        ]) {
            Datetime decidedAt = app.Manager_Reviewed_Date__c != null ? app.Manager_Reviewed_Date__c : app.LastModifiedDate;
            if (app.Status__c == 'Approved' && decidedAt.date() >= monthStart) {
                s.approvedThisMonth++;
                Decimal amount = app.Approved_Amount__c != null ? app.Approved_Amount__c : app.Requested_Amount__c;
                s.approvedAmountThisMonth += amount == null ? 0 : amount;
            }
            if (app.Submitted_Date__c != null && decidedAt > app.Submitted_Date__c) {
                totalDays += Decimal.valueOf(decidedAt.getTime() - app.Submitted_Date__c.getTime()) / 86400000;
                decided++;
            }
        }
        s.avgDecisionDays = decided == 0 ? null : (totalDays / decided).setScale(1);

        // My decisions this week: as officer (sent to manager / rejected / info requested) or as manager.
        Datetime weekStartAt = Datetime.newInstance(weekStart, Time.newInstance(0, 0, 0, 0));
        s.myDecisionsWeek = [
            SELECT COUNT() FROM ApplicationForm
            WHERE (Officer_Reviewed_By__c = :me AND Officer_Reviewed_Date__c >= :weekStartAt)
                OR (Manager_Reviewed_By__c = :me AND Manager_Reviewed_Date__c >= :weekStartAt)
            WITH USER_MODE
        ];
    }

    private static void addDocuments(Map<Id, WorkItem> items) {
        if (items.isEmpty()) {
            return;
        }
        Set<Id> itemIds = items.keySet();
        for (AggregateResult ar : [
            SELECT ParentRecordId parent, Status status, IsRequired required, COUNT(Id) n
            FROM DocumentChecklistItem
            WHERE ParentRecordId IN :itemIds
            WITH SYSTEM_MODE
            GROUP BY ParentRecordId, Status, IsRequired
        ]) {
            WorkItem w = items.get((Id) ar.get('parent'));
            String status = OptimaDocumentChecklistService.uiStatus((String) ar.get('status'));
            Boolean required = (Boolean) ar.get('required');
            Integer n = (Integer) ar.get('n');
            if (required || status != 'Pending') {
                w.docsTotal += n;
            }
            if (status == 'Verified') {
                w.docsVerified += n;
            } else if (status == 'Uploaded') {
                w.docsToVerify += n;
            } else if (status == 'Rejected') {
                w.docsRejected += n;
            } else if (required) {
                w.docsMissing += n;
            }
        }
    }

    /** What the officer should do next on this application. */
    @TestVisible
    private static String nextAction(WorkItem w) {
        if (w.status == 'Submitted') {
            w.nextTone = 'navy';
            return 'Start review';
        }
        if (w.status == WAITING_APPLICANT) {
            w.nextTone = 'amber';
            return 'Waiting on applicant';
        }
        if (w.status == 'Pending Manager Approval') {
            w.nextTone = 'sky';
            return 'Manager decision';
        }
        if (w.docsToVerify > 0) {
            w.nextTone = 'navy';
            return 'Verify ' + w.docsToVerify + (w.docsToVerify == 1 ? ' document' : ' documents');
        }
        if (w.docsRejected > 0) {
            w.nextTone = 'amber';
            return 'Ask for ' + w.docsRejected + (w.docsRejected == 1 ? ' replacement' : ' replacements');
        }
        if (w.docsMissing > 0) {
            w.nextTone = 'amber';
            return 'Waiting for ' + w.docsMissing + (w.docsMissing == 1 ? ' document' : ' documents');
        }
        w.nextTone = 'green';
        return 'Send to manager';
    }

    private static WorkItem item(ApplicationForm app, Id me, Datetime now) {
        WorkItem w = new WorkItem();
        w.id = app.Id;
        w.name = app.Name;
        String first = app.Primary_Applicant__r?.FirstName;
        String last = app.Primary_Applicant__r?.LastName;
        w.applicant = ((first == null ? '' : first) + ' ' + (last == null ? '' : last)).trim();
        w.product = OptimaLosI18n.productName(app.Product_Name__c, app.Product__r?.Name_ES__c);
        w.status = app.Status__c;
        w.amount = app.Requested_Amount__c;
        w.termMonths = app.Term_Months__c;
        w.ownerName = app.Owner?.Name;
        w.mine = app.OwnerId == me;
        w.queueOwned = app.OwnerId != null && app.OwnerId.getSObjectType() == Group.SObjectType;
        w.submittedDate = app.Submitted_Date__c;
        w.lastChanged = app.LastModifiedDate;
        w.hoursWaiting = app.Submitted_Date__c == null ? null
            : Decimal.valueOf(now.getTime() - app.Submitted_Date__c.getTime()).divide(3600000, 1);
        return w;
    }

    private static List<TaskItem> tasks(Id me) {
        List<TaskItem> result = new List<TaskItem>();
        Date horizon = Date.today().addDays(7);
        for (Task t : [
            SELECT Id, Subject, ActivityDate, Priority, WhatId, What.Name, WhoId, Who.Name
            FROM Task
            WHERE OwnerId = :me AND IsClosed = false AND (ActivityDate = NULL OR ActivityDate <= :horizon)
            WITH USER_MODE
            ORDER BY ActivityDate ASC NULLS LAST, CreatedDate ASC
            LIMIT 8
        ]) {
            TaskItem i = new TaskItem();
            i.id = t.Id;
            i.subject = String.isBlank(t.Subject) ? 'Task' : t.Subject;
            i.dueDate = t.ActivityDate;
            i.priority = t.Priority;
            i.relatedId = t.WhatId != null ? t.WhatId : t.WhoId;
            i.relatedName = t.WhatId != null ? t.What.Name : t.Who?.Name;
            result.add(i);
        }
        return result;
    }
}