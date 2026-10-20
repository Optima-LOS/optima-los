/**
 * Backs the optimaHomeDashboard component on the Optima LOS home page: pipeline by stage,
 * the officer's workload, applications waiting too long and the latest submissions.
 * Runs with the user's sharing, so everyone sees the applications they have access to.
 */
public with sharing class OptimaHomeController {

    public static final Integer WAITING_HOURS = 48;
    private static final List<String> STAGES = new List<String>{
        'Registered', 'In Progress', 'Submitted', 'Under Review', 'More Information Required',
        'Pending Manager Approval', 'Approved', 'Rejected'
    };
    private static final Set<String> IN_REVIEW = new Set<String>{
        'Submitted', 'Under Review', 'More Information Required', 'Pending Manager Approval'
    };

    public class Summary {
        @AuraEnabled public String firstName;
        @AuraEnabled public Integer inReview = 0;
        @AuraEnabled public Decimal inReviewAmount = 0;
        @AuraEnabled public Integer mine = 0;
        @AuraEnabled public Integer waiting = 0;
        @AuraEnabled public Integer pendingApproval = 0;
        @AuraEnabled public Integer approvedThisMonth = 0;
        @AuraEnabled public Decimal approvedAmountThisMonth = 0;
        @AuraEnabled public Integer rejectedThisMonth = 0;
        @AuraEnabled public Decimal avgDecisionDays;
        @AuraEnabled public Integer waitingHours = WAITING_HOURS;
        @AuraEnabled public List<StageCount> stages = new List<StageCount>();
        @AuraEnabled public List<AppRow> attention = new List<AppRow>();
        @AuraEnabled public List<AppRow> latest = new List<AppRow>();
    }

    public class StageCount {
        @AuraEnabled public String stage;
        @AuraEnabled public Integer count;
    }

    public class AppRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String applicant;
        @AuraEnabled public String product;
        @AuraEnabled public String status;
        @AuraEnabled public Decimal amount;
        @AuraEnabled public String ownerName;
        @AuraEnabled public Boolean mine;
        @AuraEnabled public Datetime submittedDate;
        @AuraEnabled public Decimal hoursWaiting;
    }

    @AuraEnabled
    public static Summary getSummary() {
        Summary s = new Summary();
        s.firstName = UserInfo.getFirstName();
        Id me = UserInfo.getUserId();
        Datetime now = Datetime.now();
        Datetime waitingSince = now.addHours(-WAITING_HOURS);
        Date monthStart = Date.today().toStartOfMonth();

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
                s.inReview += n;
                Decimal amount = (Decimal) ar.get('amount');
                s.inReviewAmount += amount == null ? 0 : amount;
            }
            if (status == 'Pending Manager Approval') {
                s.pendingApproval = n;
            }
        }
        for (String stage : STAGES) {
            StageCount sc = new StageCount();
            sc.stage = stage;
            sc.count = byStage.containsKey(stage) ? byStage.get(stage) : 0;
            s.stages.add(sc);
        }

        s.mine = [SELECT COUNT() FROM ApplicationForm WHERE OwnerId = :me AND Status__c IN :IN_REVIEW WITH USER_MODE];
        s.waiting = [
            SELECT COUNT() FROM ApplicationForm
            WHERE Status__c IN :IN_REVIEW AND Submitted_Date__c != NULL AND Submitted_Date__c < :waitingSince
            WITH USER_MODE
        ];

        // Decisions this month and average time from submission to final decision (last 90 days).
        Datetime since90 = now.addDays(-90);
        Decimal totalDays = 0;
        Integer decided = 0;
        for (ApplicationForm app : [
            SELECT Status__c, Approved_Amount__c, Requested_Amount__c, Submitted_Date__c, Manager_Reviewed_Date__c, LastModifiedDate
            FROM ApplicationForm
            WHERE Status__c IN ('Approved', 'Rejected') AND LastModifiedDate >= :since90
            WITH USER_MODE
            LIMIT 2000
        ]) {
            Datetime decidedAt = app.Manager_Reviewed_Date__c != null ? app.Manager_Reviewed_Date__c : app.LastModifiedDate;
            if (decidedAt.date() >= monthStart) {
                if (app.Status__c == 'Approved') {
                    s.approvedThisMonth++;
                    Decimal amount = app.Approved_Amount__c != null ? app.Approved_Amount__c : app.Requested_Amount__c;
                    s.approvedAmountThisMonth += amount == null ? 0 : amount;
                } else {
                    s.rejectedThisMonth++;
                }
            }
            if (app.Submitted_Date__c != null && decidedAt > app.Submitted_Date__c) {
                totalDays += Decimal.valueOf(decidedAt.getTime() - app.Submitted_Date__c.getTime()) / 86400000;
                decided++;
            }
        }
        s.avgDecisionDays = decided == 0 ? null : (totalDays / decided).setScale(1);

        // Oldest waiting first.
        for (ApplicationForm app : [
            SELECT Id, Name, Status__c, Product_Name__c, Requested_Amount__c, OwnerId, Owner.Name, Submitted_Date__c,
                Primary_Applicant__r.FirstName, Primary_Applicant__r.LastName
            FROM ApplicationForm
            WHERE Status__c IN :IN_REVIEW
            WITH USER_MODE
            ORDER BY Submitted_Date__c ASC NULLS LAST
            LIMIT 6
        ]) {
            s.attention.add(row(app, me, now));
        }
        for (ApplicationForm app : [
            SELECT Id, Name, Status__c, Product_Name__c, Requested_Amount__c, OwnerId, Owner.Name, Submitted_Date__c,
                Primary_Applicant__r.FirstName, Primary_Applicant__r.LastName
            FROM ApplicationForm
            WHERE Submitted_Date__c != NULL
            WITH USER_MODE
            ORDER BY Submitted_Date__c DESC
            LIMIT 5
        ]) {
            s.latest.add(row(app, me, now));
        }
        return s;
    }

    private static AppRow row(ApplicationForm app, Id me, Datetime now) {
        AppRow r = new AppRow();
        r.id = app.Id;
        r.name = app.Name;
        String first = app.Primary_Applicant__r?.FirstName;
        String last = app.Primary_Applicant__r?.LastName;
        r.applicant = ((first == null ? '' : first) + ' ' + (last == null ? '' : last)).trim();
        r.product = app.Product_Name__c;
        r.status = app.Status__c;
        r.amount = app.Requested_Amount__c;
        r.ownerName = app.Owner?.Name;
        r.mine = app.OwnerId == me;
        r.submittedDate = app.Submitted_Date__c;
        r.hoursWaiting = app.Submitted_Date__c == null ? null
            : Decimal.valueOf(now.getTime() - app.Submitted_Date__c.getTime()).divide(3600000, 1);
        return r;
    }
}
