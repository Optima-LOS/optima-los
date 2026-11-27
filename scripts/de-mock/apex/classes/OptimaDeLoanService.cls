/**
 * Developer Edition (optimaDE) version of the Optima loan logic for the OptiLoanAgent Employee agent in Slack.
 * Works on the mock objects copied from optimapartnerorg (ApplicationForm__c, Applicant__c,
 * DocumentChecklistItem__c, Application_Review__c), because the DE has no Financial Services Cloud.
 * Mirrors LoanAgentService, LoanReviewService and OptimaHomeController (work queue) in force-app.
 * Owners and reviewers are stored as names (Owner_Name__c, Officer_Reviewed_By__c ...), not user lookups.
 * Deploy ONLY to optimaDE (scripts/de-mock/README.md), never to optimapartnerorg.
 */
public with sharing class OptimaDeLoanService {

    public static final Integer MAX_RESULTS = 10;
    public static final Integer WAITING_HOURS = 48;
    public static final String OFFICER_PERMISSION = 'Loan_Officer_Review';
    public static final String MANAGER_PERMISSION = 'Loan_Manager_Decision';
    public static final List<String> PENDING_STATUSES = new List<String>{ 'Submitted', 'Under Review', 'Pending Manager Approval' };
    private static final Set<String> IN_REVIEW = new Set<String>{
        'Submitted', 'Under Review', 'More Information Required', 'Pending Manager Approval'
    };
    private static final Set<String> OFFICER_STATUSES = new Set<String>{ 'Submitted', 'Under Review' };
    private static final String OFFICER_STAGE = 'Loan Officer';
    private static final String MANAGER_STAGE = 'Loan Manager';
    private static final String PENDING_MANAGER = 'Pending Manager Approval';
    private static final String MORE_INFO = 'More Information Required';
    private static final String WAITING_APPLICANT = 'More Information Required';
    @TestVisible private static final String LEAD_DISQUALIFIED_STATUS = 'Closed - Not Converted';

    private static final String APP_FIELDS =
        'Id, Name, Status__c, Product_Name__c, Product_Type__c, Requested_Amount__c, Term_Months__c, Channel__c, '
        + 'Current_Step__c, Registration_Date__c, Submitted_Date__c, Owner_Name__c, Owner_Is_Queue__c, LastModifiedDate, '
        + 'Primary_Applicant__r.FirstName__c, Primary_Applicant__r.LastName__c, Officer_Comments__c, Officer_Reviewed_By__c, '
        + 'Officer_Reviewed_Date__c, Manager_Comments__c, Manager_Reviewed_By__c, Manager_Reviewed_Date__c, Rejection_Reason__c, '
        + 'Information_Requested__c, Approved_Amount__c, Lead__c';

    public class LoanException extends Exception {}

    public class Outcome {
        public Boolean success;
        public String message;
        Outcome(Boolean success, String message) {
            this.success = success;
            this.message = message;
        }
    }

    // ---------- Who am I (owners are names copied from optimapartnerorg) ----------

    @TestVisible
    private static Set<String> myNames() {
        String first = UserInfo.getFirstName() == null ? '' : UserInfo.getFirstName();
        String last = UserInfo.getLastName() == null ? '' : UserInfo.getLastName();
        return new Set<String>{ UserInfo.getName(), (first + ' ' + last).trim(), (last + ' ' + first).trim() };
    }

    @TestVisible
    private static String myName() {
        // Name as used in optimapartnerorg ("First Last").
        String first = UserInfo.getFirstName() == null ? '' : UserInfo.getFirstName();
        return (first + ' ' + UserInfo.getLastName()).trim();
    }

    // ---------- Queries ----------

    public static ApplicationForm__c findApplication(String idOrNumber) {
        if (String.isBlank(idOrNumber)) {
            throw new LoanException('Provide an application number to look up.');
        }
        String key = normalizeNumber(idOrNumber.trim());
        List<ApplicationForm__c> apps;
        Id recordId = toApplicationId(key);
        if (recordId != null) {
            apps = query('Id = :recordId', new Map<String, Object>{ 'recordId' => recordId });
        } else {
            apps = query('Name = :key', new Map<String, Object>{ 'key' => key });
        }
        if (apps.isEmpty()) {
            throw new LoanException('No loan application "' + idOrNumber.trim() + '" was found, or you do not have access to it.');
        }
        return apps[0];
    }

    /** "AF0006", "af 6", "6" -> "AF-00000006"; anything else unchanged. */
    @TestVisible
    private static String normalizeNumber(String key) {
        Matcher m = Pattern.compile('(?i)^(?:AF)?[\\s-]*0*(\\d{1,8})$').matcher(key);
        return m.matches() ? 'AF-' + m.group(1).leftPad(8, '0') : key;
    }

    public static List<ApplicationForm__c> searchApplications(String searchQuery) {
        Map<String, Object> binds = new Map<String, Object>();
        String whereClause = null;
        if (String.isNotBlank(searchQuery)) {
            String raw = searchQuery.trim();
            List<String> parts = raw.split('\\s+');
            binds.putAll(new Map<String, Object>{
                'raw' => raw, 'num' => normalizeNumber(raw), 'term' => '%' + raw + '%',
                'first' => parts[0] + '%', 'last' => parts[parts.size() - 1] + '%'
            });
            whereClause = '(Name LIKE :term OR Name = :num OR Product_Name__c LIKE :term OR Status__c = :raw'
                + ' OR Primary_Applicant__r.FirstName__c LIKE :term OR Primary_Applicant__r.LastName__c LIKE :term'
                + ' OR (Primary_Applicant__r.FirstName__c LIKE :first AND Primary_Applicant__r.LastName__c LIKE :last))';
        }
        return query(whereClause, binds);
    }

    public static List<ApplicationForm__c> pendingApplications() {
        return query('Status__c IN :statuses', new Map<String, Object>{ 'statuses' => PENDING_STATUSES });
    }

    private static List<ApplicationForm__c> query(String whereClause, Map<String, Object> binds) {
        String soql = 'SELECT ' + APP_FIELDS + ' FROM ApplicationForm__c'
            + (String.isBlank(whereClause) ? '' : ' WHERE ' + whereClause)
            + ' ORDER BY LastModifiedDate DESC LIMIT ' + MAX_RESULTS;
        return Database.queryWithBinds(soql, binds, AccessLevel.USER_MODE);
    }

    public static List<DocumentChecklistItem__c> documents(Id applicationId) {
        return [
            SELECT Id, Name, Status__c, IsRequired__c, Comments__c, ValidatedBy__c, Sort_Order__c
            FROM DocumentChecklistItem__c
            WHERE Parent_Application__c = :applicationId
            WITH USER_MODE
            ORDER BY Sort_Order__c ASC NULLS LAST, Name
        ];
    }

    public static List<DocumentChecklistItem__c> missingDocuments(Id applicationId) {
        List<DocumentChecklistItem__c> missing = new List<DocumentChecklistItem__c>();
        for (DocumentChecklistItem__c doc : documents(applicationId)) {
            if (doc.IsRequired__c && (doc.Status__c == 'New' || doc.Status__c == 'Rejected' || doc.Status__c == null)) {
                missing.add(doc);
            }
        }
        return missing;
    }

    // ---------- Formatting ----------

    public static String formatList(List<ApplicationForm__c> apps, String emptyMessage) {
        if (apps.isEmpty()) {
            return emptyMessage;
        }
        List<String> lines = new List<String>();
        for (ApplicationForm__c app : apps) {
            lines.add(String.join(new List<String>{
                app.Name, dash(app.Status__c), applicantName(app), dash(app.Product_Name__c), 'Requested ' + amount(app.Requested_Amount__c)
            }, ' | '));
        }
        if (apps.size() == MAX_RESULTS) {
            lines.add('Showing the ' + MAX_RESULTS + ' most recently updated. Refine the search to narrow results.');
        }
        return String.join(lines, '\n');
    }

    public static String formatDetails(ApplicationForm__c app) {
        List<String> lines = new List<String>{
            'Application: ' + app.Name,
            'Status: ' + dash(app.Status__c),
            'Applicant: ' + applicantName(app),
            'Product: ' + dash(app.Product_Name__c) + (app.Product_Type__c == null ? '' : ' (' + app.Product_Type__c + ')'),
            'Requested amount: ' + amount(app.Requested_Amount__c),
            'Term: ' + (app.Term_Months__c == null ? '-' : app.Term_Months__c.intValue() + ' months'),
            'Channel: ' + dash(app.Channel__c),
            'Current step: ' + dash(app.Current_Step__c),
            'Registered: ' + dt(app.Registration_Date__c),
            'Submitted: ' + dt(app.Submitted_Date__c),
            'Owner: ' + dash(app.Owner_Name__c) + (app.Owner_Is_Queue__c ? ' (queue)' : ''),
            documentsLine(app.Id),
            'Missing documents: ' + formatMissing(missingDocuments(app.Id))
        };
        if (app.Officer_Reviewed_Date__c != null) {
            lines.add('Loan Officer decision: ' + dash(app.Officer_Reviewed_By__c) + ' on ' + dt(app.Officer_Reviewed_Date__c)
                + ' - ' + dash(app.Officer_Comments__c));
        }
        if (app.Manager_Reviewed_Date__c != null) {
            lines.add('Loan Manager decision: ' + dash(app.Manager_Reviewed_By__c) + ' on ' + dt(app.Manager_Reviewed_Date__c)
                + ' - ' + dash(app.Manager_Comments__c));
        }
        if (String.isNotBlank(app.Information_Requested__c)) {
            lines.add('Information requested: ' + app.Information_Requested__c);
        }
        if (String.isNotBlank(app.Rejection_Reason__c)) {
            lines.add('Rejection reason: ' + app.Rejection_Reason__c);
        }
        if (app.Approved_Amount__c != null) {
            lines.add('Approved amount: ' + amount(app.Approved_Amount__c));
        }
        lines.add('Record: ' + URL.getOrgDomainUrl().toExternalForm() + '/' + app.Id);
        return String.join(lines, '\n');
    }

    public static String formatStatus(ApplicationForm__c app) {
        return String.join(new List<String>{
            app.Name + ' is ' + dash(app.Status__c) + '.',
            'Submitted: ' + dt(app.Submitted_Date__c),
            documentsLine(app.Id),
            'Missing documents: ' + formatMissing(missingDocuments(app.Id))
        }, '\n');
    }

    public static String nextSteps(ApplicationForm__c app) {
        String step;
        switch on app.Status__c {
            when 'Registered' { step = 'Waiting for the applicant to open the secure link and complete the application.'; }
            when 'In Progress' { step = 'The applicant is completing the application. No reviewer action until it is submitted.'; }
            when 'Submitted' { step = 'Ready for Loan Officer review. The Loan Officer can approve it for manager review, reject it with a reason, or request more information.'; }
            when 'Under Review' { step = 'Loan Officer review is in progress. Next decision: approve for manager review, reject with a reason, or request more information.'; }
            when 'More Information Required' { step = 'Waiting for the applicant to provide the requested information and resubmit.'; }
            when 'Pending Manager Approval' { step = 'Approved by the Loan Officer and waiting for the Loan Manager\'s final decision: approve, reject with a reason, or request more information.'; }
            when 'Approved' { step = 'Final approval is recorded. No further review action is needed.'; }
            when 'Rejected' { step = 'The application is rejected and closed. No further review action is possible.'; }
            when else { step = 'No defined next step for status "' + dash(app.Status__c) + '".'; }
        }
        List<DocumentChecklistItem__c> missing = missingDocuments(app.Id);
        if (!missing.isEmpty() && app.Status__c != 'Approved' && app.Status__c != 'Rejected') {
            step += '\nOutstanding required documents: ' + formatMissing(missing);
        }
        return app.Name + ' (' + dash(app.Status__c) + ')\n' + step;
    }

    public static String formatMissing(List<DocumentChecklistItem__c> docs) {
        if (docs.isEmpty()) {
            return 'None';
        }
        List<String> names = new List<String>();
        for (DocumentChecklistItem__c doc : docs) {
            String text = doc.Name + ' (' + (doc.Status__c == 'Rejected' ? 'Rejected' : 'Pending') + ')';
            if (doc.Status__c == 'Rejected' && String.isNotBlank(doc.Comments__c)) {
                text += ' - ' + doc.Comments__c;
            }
            names.add(text);
        }
        return String.join(names, '; ');
    }

    private static String documentsLine(Id applicationId) {
        Integer required = 0;
        Integer uploaded = 0;
        for (DocumentChecklistItem__c doc : documents(applicationId)) {
            if (doc.IsRequired__c) {
                required++;
                if (doc.Status__c == 'Pending' || doc.Status__c == 'Accepted') {
                    uploaded++;
                }
            }
        }
        return 'Documents: ' + uploaded + ' of ' + required + ' uploaded';
    }

    // ---------- Work queue (as OptimaHomeController + GetMyWorkQueueAction) ----------

    public static String workQueue(Boolean onlyOverdue) {
        Set<String> me = myNames();
        Datetime now = Datetime.now();
        List<String> mine = new List<String>();
        List<String> waiting = new List<String>();
        Integer myQueue = 0;
        Integer myOverdue = 0;
        Integer toVerify = 0;
        Integer reviewQueue = 0;
        Integer approvalQueue = 0;

        Map<Id, ApplicationForm__c> apps = new Map<Id, ApplicationForm__c>([
            SELECT Id, Name, Status__c, Product_Name__c, Requested_Amount__c, Owner_Name__c, Owner_Is_Queue__c, Submitted_Date__c,
                Primary_Applicant__r.FirstName__c, Primary_Applicant__r.LastName__c
            FROM ApplicationForm__c
            WHERE Status__c IN :IN_REVIEW
            WITH USER_MODE
            ORDER BY Submitted_Date__c ASC NULLS LAST
            LIMIT 200
        ]);
        Map<Id, Integer[]> docs = new Map<Id, Integer[]>(); // total, verified, toVerify, rejected, missing
        for (DocumentChecklistItem__c d : [
            SELECT Parent_Application__c, Status__c, IsRequired__c FROM DocumentChecklistItem__c
            WHERE Parent_Application__c IN :apps.keySet() WITH USER_MODE
        ]) {
            Integer[] c = docs.containsKey(d.Parent_Application__c) ? docs.get(d.Parent_Application__c) : new Integer[]{ 0, 0, 0, 0, 0 };
            if (d.IsRequired__c || d.Status__c != 'New') {
                c[0]++;
            }
            if (d.Status__c == 'Accepted') {
                c[1]++;
            } else if (d.Status__c == 'Pending') {
                c[2]++;
            } else if (d.Status__c == 'Rejected') {
                c[3]++;
            } else if (d.IsRequired__c) {
                c[4]++;
            }
            docs.put(d.Parent_Application__c, c);
        }
        for (ApplicationForm__c app : apps.values()) {
            Integer[] c = docs.containsKey(app.Id) ? docs.get(app.Id) : new Integer[]{ 0, 0, 0, 0, 0 };
            Decimal hours = app.Submitted_Date__c == null ? null
                : Decimal.valueOf(now.getTime() - app.Submitted_Date__c.getTime()).divide(3600000, 1);
            Boolean isMine = !app.Owner_Is_Queue__c && me.contains(app.Owner_Name__c);
            String line = workLine(app, c, hours);
            if (app.Status__c == WAITING_APPLICANT) {
                waiting.add('- ' + line + (isMine ? '' : ' · owner ' + dash(app.Owner_Name__c)));
            } else if (isMine) {
                Boolean overdue = hours != null && hours > WAITING_HOURS;
                if (!onlyOverdue || overdue) {
                    mine.add('- ' + line);
                }
                myQueue++;
                toVerify += c[2];
                if (overdue) {
                    myOverdue++;
                }
            } else if (app.Owner_Name__c == 'Loan Review') {
                reviewQueue++;
            } else if (app.Owner_Name__c == 'Manager Approval') {
                approvalQueue++;
            }
        }
        List<String> lines = new List<String>{
            'Your queue: ' + myQueue + (myQueue == 1 ? ' application' : ' applications') + ' · ' + myOverdue
                + ' overdue (over ' + WAITING_HOURS + 'h) · ' + toVerify + ' documents to verify.'
        };
        lines.addAll(mine);
        if (!waiting.isEmpty()) {
            lines.add('Waiting on applicants (' + waiting.size() + '):');
            lines.addAll(waiting);
        }
        lines.add('Unassigned: ' + reviewQueue + ' in Loan Review, ' + approvalQueue + ' waiting in Manager Approval.');
        Date horizon = Date.today().addDays(7);
        List<String> tasks = new List<String>();
        for (Task t : [
            SELECT Subject, ActivityDate, What.Name FROM Task
            WHERE OwnerId = :UserInfo.getUserId() AND IsClosed = false AND (ActivityDate = NULL OR ActivityDate <= :horizon)
            WITH USER_MODE ORDER BY ActivityDate ASC NULLS LAST LIMIT 8
        ]) {
            tasks.add('- ' + (String.isBlank(t.Subject) ? 'Task' : t.Subject) + (t.ActivityDate == null ? '' : ' (due ' + t.ActivityDate.format() + ')')
                + (t.What == null ? '' : ' · ' + t.What.Name));
        }
        if (!tasks.isEmpty()) {
            lines.add('Tasks due this week:');
            lines.addAll(tasks);
        }
        return String.join(lines, '\n');
    }

    private static String workLine(ApplicationForm__c app, Integer[] c, Decimal hours) {
        String next;
        if (app.Status__c == 'Submitted') {
            next = 'Start review';
        } else if (app.Status__c == WAITING_APPLICANT) {
            next = 'Waiting on applicant';
        } else if (app.Status__c == PENDING_MANAGER) {
            next = 'Manager decision';
        } else if (c[2] > 0) {
            next = 'Verify ' + c[2] + (c[2] == 1 ? ' document' : ' documents');
        } else if (c[3] > 0) {
            next = 'Ask for ' + c[3] + (c[3] == 1 ? ' replacement' : ' replacements');
        } else if (c[4] > 0) {
            next = 'Waiting for ' + c[4] + (c[4] == 1 ? ' document' : ' documents');
        } else {
            next = 'Send to manager';
        }
        String amt = app.Requested_Amount__c == null ? '' : ' · $' + app.Requested_Amount__c.setScale(0).format();
        String wait = hours == null ? '' : ' · waiting ' + (hours < 24 ? hours.intValue() + 'h' : (hours / 24).intValue() + 'd');
        String docText = c[0] > 0 ? ' · documents ' + c[1] + '/' + c[0] + ' verified' : '';
        String who = applicantName(app);
        return app.Name + ' · ' + (who == '-' ? 'Applicant' : who) + ' · ' + (app.Product_Name__c == null ? '' : app.Product_Name__c)
            + amt + ' · ' + app.Status__c + docText + wait + ' → next: ' + next;
    }

    // ---------- Decisions (as LoanReviewService) ----------

    public static Outcome approveForManagerReview(String key, String comments) {
        Savepoint sp = Database.setSavepoint();
        try {
            ApplicationForm__c app = load(key);
            if (!OFFICER_STATUSES.contains(app.Status__c)) {
                throw new LoanException(app.Name + ' is ' + app.Status__c
                    + '. Only Submitted or Under Review applications can be approved for manager review.');
            }
            requirePermission(OFFICER_STAGE);
            requireVerifiedDocuments(app);
            String previous = app.Status__c;
            app.Status__c = PENDING_MANAGER;
            app.Owner_Name__c = 'Manager Approval';
            app.Owner_Is_Queue__c = true;
            stamp(app, OFFICER_STAGE, comments);
            logReview(app, OFFICER_STAGE, 'Approved for Manager Review', previous, comments);
            save(app);
            return new Outcome(true, app.Name + ' approved for manager review. Status is now ' + PENDING_MANAGER
                + ' and it is waiting in the Manager Approval queue.');
        } catch (Exception e) {
            return fail(sp, e);
        }
    }

    public static Outcome reject(String key, String reason) {
        Savepoint sp = Database.setSavepoint();
        try {
            if (String.isBlank(reason)) {
                throw new LoanException('A rejection reason is required.');
            }
            ApplicationForm__c app = load(key);
            String stage = currentStage(app);
            requirePermission(stage);
            String previous = app.Status__c;
            app.Status__c = 'Rejected';
            app.Rejection_Reason__c = reason.trim();
            stamp(app, stage, reason);
            logReview(app, stage, 'Rejected', previous, reason);
            Boolean leadClosed = closeLead(app);
            save(app);
            return new Outcome(true, app.Name + ' rejected at the ' + stage + ' stage and closed.'
                + (leadClosed ? ' The Lead is now ' + LEAD_DISQUALIFIED_STATUS + '.' : ''));
        } catch (Exception e) {
            return fail(sp, e);
        }
    }

    public static Outcome requestMoreInformation(String key, String items) {
        Savepoint sp = Database.setSavepoint();
        try {
            if (String.isBlank(items)) {
                throw new LoanException('List the documents or corrections needed from the applicant.');
            }
            ApplicationForm__c app = load(key);
            String stage = currentStage(app);
            requirePermission(stage);
            String previous = app.Status__c;
            app.Status__c = MORE_INFO;
            app.Information_Requested__c = items.trim();
            stamp(app, stage, items);
            logReview(app, stage, 'More Information Requested', previous, items);
            save(app);
            return new Outcome(true, 'More information requested for ' + app.Name + '. Status is now ' + MORE_INFO
                + ' and the application stays open.');
        } catch (Exception e) {
            return fail(sp, e);
        }
    }

    public static Outcome finalApprove(String key, Decimal approvedAmount, String comments) {
        Savepoint sp = Database.setSavepoint();
        try {
            ApplicationForm__c app = load(key);
            if (app.Status__c != PENDING_MANAGER) {
                throw new LoanException(app.Name + ' is ' + app.Status__c
                    + '. Only applications Pending Manager Approval can be given final approval.');
            }
            requirePermission(MANAGER_STAGE);
            requireVerifiedDocuments(app);
            Decimal amt = approvedAmount != null ? approvedAmount : app.Requested_Amount__c;
            if (amt == null || amt <= 0) {
                throw new LoanException('Provide the approved loan amount.');
            }
            String previous = app.Status__c;
            app.Status__c = 'Approved';
            app.Approved_Amount__c = amt;
            stamp(app, MANAGER_STAGE, comments);
            logReview(app, MANAGER_STAGE, 'Final Approval', previous,
                'Approved amount ' + amount(amt) + (String.isBlank(comments) ? '' : '. ' + comments));
            save(app);
            return new Outcome(true, app.Name + ' approved for ' + amount(amt) + '.');
        } catch (Exception e) {
            return fail(sp, e);
        }
    }

    private static ApplicationForm__c load(String key) {
        Id visibleId = findApplication(key).Id; // throws if the user can't see it
        return [
            SELECT Id, Name, Status__c, Requested_Amount__c, Lead__c, Lead__r.IsConverted, Owner_Name__c, Owner_Is_Queue__c
            FROM ApplicationForm__c WHERE Id = :visibleId WITH SYSTEM_MODE FOR UPDATE
        ];
    }

    private static String currentStage(ApplicationForm__c app) {
        if (OFFICER_STATUSES.contains(app.Status__c)) {
            return OFFICER_STAGE;
        }
        if (app.Status__c == PENDING_MANAGER) {
            return MANAGER_STAGE;
        }
        throw new LoanException(app.Name + ' is ' + app.Status__c
            + '. Review decisions are only possible when it is Submitted, Under Review or ' + PENDING_MANAGER + '.');
    }

    private static void requireVerifiedDocuments(ApplicationForm__c app) {
        List<String> open = new List<String>();
        for (DocumentChecklistItem__c d : [
            SELECT Name, Status__c FROM DocumentChecklistItem__c
            WHERE Parent_Application__c = :app.Id AND IsRequired__c = true WITH SYSTEM_MODE
        ]) {
            if (d.Status__c != 'Accepted') {
                open.add(d.Name);
            }
        }
        if (!open.isEmpty()) {
            throw new LoanException(app.Name + ' cannot be approved until every required document is verified. Not verified: '
                + String.join(open, ', ') + '.');
        }
    }

    private static void requirePermission(String stage) {
        String permission = stage == OFFICER_STAGE ? OFFICER_PERMISSION : MANAGER_PERMISSION;
        if (!FeatureManagement.checkPermission(permission)) {
            throw new LoanException('You are not authorized to make ' + stage + ' decisions.');
        }
    }

    private static void stamp(ApplicationForm__c app, String stage, String comments) {
        String text = String.isBlank(comments) ? null : comments.trim();
        if (stage == OFFICER_STAGE) {
            app.Officer_Comments__c = text;
            app.Officer_Reviewed_By__c = myName();
            app.Officer_Reviewed_Date__c = Datetime.now();
        } else {
            app.Manager_Comments__c = text;
            app.Manager_Reviewed_By__c = myName();
            app.Manager_Reviewed_Date__c = Datetime.now();
        }
    }

    private static void save(ApplicationForm__c app) {
        Database.update(app, AccessLevel.SYSTEM_MODE);
    }

    private static void logReview(ApplicationForm__c app, String stage, String action, String previous, String comments) {
        Database.insert(new Application_Review__c(
            Application__c = app.Id, Review_Stage__c = stage, Action__c = action, Previous_Status__c = previous,
            New_Status__c = app.Status__c, Comments__c = String.isBlank(comments) ? null : comments.trim(),
            Reviewed_By__c = myName(), Reviewed_Date__c = Datetime.now()
        ), AccessLevel.SYSTEM_MODE);
    }

    private static Boolean closeLead(ApplicationForm__c app) {
        if (app.Lead__c == null || app.Lead__r.IsConverted) {
            return false;
        }
        Database.update(new Lead(Id = app.Lead__c, Status = LEAD_DISQUALIFIED_STATUS), AccessLevel.SYSTEM_MODE);
        return true;
    }

    private static Outcome fail(Savepoint sp, Exception e) {
        Database.rollback(sp);
        String reason = e instanceof LoanException ? e.getMessage() : 'Salesforce could not save the decision: ' + e.getMessage();
        return new Outcome(false, 'Not completed. ' + reason + ' No changes were made.');
    }

    // ---------- Helpers ----------

    public static String applicantName(ApplicationForm__c app) {
        if (app.Primary_Applicant__r == null) {
            return '-';
        }
        String name = ((app.Primary_Applicant__r.FirstName__c == null ? '' : app.Primary_Applicant__r.FirstName__c) + ' '
            + (app.Primary_Applicant__r.LastName__c == null ? '' : app.Primary_Applicant__r.LastName__c)).trim();
        return String.isBlank(name) ? '-' : name;
    }

    public static String amount(Decimal value) {
        return value == null ? '-' : value.setScale(2).format();
    }

    public static Decimal parseAmount(String value) {
        if (String.isBlank(value)) {
            return null;
        }
        try {
            return Decimal.valueOf(value.replaceAll('[^0-9.]', ''));
        } catch (Exception e) {
            return null;
        }
    }

    private static String dt(Datetime value) {
        return value == null ? '-' : value.format('yyyy-MM-dd HH:mm z');
    }

    private static String dash(String value) {
        return String.isBlank(value) ? '-' : value;
    }

    private static Id toApplicationId(String value) {
        try {
            Id candidate = Id.valueOf(value);
            return candidate.getSObjectType() == ApplicationForm__c.SObjectType ? candidate : null;
        } catch (Exception e) {
            return null;
        }
    }
}
