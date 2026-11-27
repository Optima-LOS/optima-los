/**
 * Read-only loan application lookups for the Optima Loan Assistant (Agentforce).
 * Queries run in user mode, so the agent only sees what its running user can see.
 * Identity numbers, contact details, date of birth and income are never returned.
 */
public with sharing class LoanAgentService {

    @TestVisible private static final Integer MAX_RESULTS = 10;

    // Statuses waiting on a reviewer. More Information Required waits on the applicant.
    public static final List<String> PENDING_STATUSES = new List<String>{
        'Submitted', 'Under Review', 'Pending Manager Approval'
    };
    // Document Checklist Item statuses that still need the applicant: not uploaded, or rejected.
    private static final List<String> MISSING_DOC_STATUSES = new List<String>{ 'New', 'Rejected' };

    private static final String APP_FIELDS =
        'Id, Name, Status__c, Product_Name__c, Product_Type__c, Requested_Amount__c, Term_Months__c, '
        + 'Channel__c, Current_Step__c, Registration_Date__c, Submitted_Date__c, '
        + ' Owner.Name, '
        + 'Primary_Applicant__r.FirstName, Primary_Applicant__r.LastName, '
        + 'Officer_Comments__c, Officer_Reviewed_By__r.Name, Officer_Reviewed_Date__c, '
        + 'Manager_Comments__c, Manager_Reviewed_By__r.Name, Manager_Reviewed_Date__c, '
        + 'Rejection_Reason__c, Information_Requested__c, Approved_Amount__c';

    public class LoanAgentException extends Exception {}

    // ---------- Queries ----------

    public static ApplicationForm findApplication(String idOrNumber) {
        if (String.isBlank(idOrNumber)) {
            throw new LoanAgentException('Provide an application number to look up.');
        }
        String key = idOrNumber.trim();
        Id recordId = toApplicationId(key);

        List<ApplicationForm> apps = recordId != null
            ? queryApplications('Id = :recordId', new Map<String, Object>{ 'recordId' => recordId })
            : queryApplications('Name = :key', new Map<String, Object>{ 'key' => key });

        if (apps.isEmpty()) {
            throw new LoanAgentException(
                'No loan application "' + key + '" was found, or you do not have access to it.'
            );
        }
        return apps[0];
    }

    public static List<ApplicationForm> searchApplications(String searchQuery) {
        return searchApplications(searchQuery, null);
    }

    /** Applications matching a name, number or product, optionally only in one status ("rejected for Maria"). */
    public static List<ApplicationForm> searchApplications(String searchQuery, String status) {
        Map<String, Object> binds = new Map<String, Object>();
        List<String> filters = new List<String>();
        if (String.isNotBlank(status)) {
            binds.put('status', status.trim());
            filters.add('Status__c = :status');
        }
        if (String.isNotBlank(searchQuery)) {
            String raw = searchQuery.trim();
            List<String> parts = raw.split('\\s+');
            binds.putAll(new Map<String, Object>{
                'raw' => raw,
                'term' => '%' + raw + '%',
                'first' => parts[0] + '%',
                'last' => parts[parts.size() - 1] + '%'
            });
            filters.add('(Name LIKE :term OR Product_Name__c LIKE :term OR Status__c = :raw'
                + ' OR Primary_Applicant__r.FirstName LIKE :term'
                + ' OR Primary_Applicant__r.LastName LIKE :term'
                + ' OR (Primary_Applicant__r.FirstName LIKE :first AND Primary_Applicant__r.LastName LIKE :last))');
        }
        return queryApplications(filters.isEmpty() ? null : String.join(filters, ' AND '), binds);
    }

    public static List<ApplicationForm> pendingApplications(String reviewerId) {
        Map<String, Object> binds = new Map<String, Object>{ 'statuses' => PENDING_STATUSES };
        String whereClause = 'Status__c IN :statuses';

        Id ownerId = toUserId(reviewerId);
        if (ownerId != null) {
            binds.put('ownerId', ownerId);
            whereClause += ' AND OwnerId = :ownerId';
        }
        return queryApplications(whereClause, binds);
    }

    // Callers load the application in user mode first; checklist item access follows the application.
    public static List<DocumentChecklistItem> missingDocuments(Id applicationId) {
        List<DocumentChecklistItem> missing = new List<DocumentChecklistItem>();
        for (DocumentChecklistItem doc : OptimaDocumentChecklistService.itemsForApplication(applicationId)) {
            if (doc.IsRequired && MISSING_DOC_STATUSES.contains(doc.Status)) {
                missing.add(doc);
            }
        }
        return missing;
    }

    private static List<ApplicationForm> queryApplications(String whereClause, Map<String, Object> binds) {
        String soql = 'SELECT ' + APP_FIELDS + ' FROM ApplicationForm'
            + (String.isBlank(whereClause) ? '' : ' WHERE ' + whereClause)
            + ' ORDER BY LastModifiedDate DESC LIMIT ' + MAX_RESULTS;
        return Database.queryWithBinds(soql, binds, AccessLevel.USER_MODE);
    }

    // ---------- Formatting ----------

    public static String formatList(List<ApplicationForm> apps, String emptyMessage) {
        if (apps.isEmpty()) {
            return emptyMessage;
        }
        List<String> lines = new List<String>();
        for (ApplicationForm app : apps) {
            lines.add(summaryLine(app));
        }
        if (apps.size() == MAX_RESULTS) {
            lines.add('Showing the ' + MAX_RESULTS + ' most recently updated. Refine the search to narrow results.');
        }
        return String.join(lines, '\n');
    }

    public static String summaryLine(ApplicationForm app) {
        return String.join(new List<String>{
            app.Name,
            valueOrDash(app.Status__c),
            applicantName(app),
            valueOrDash(app.Product_Name__c),
            'Requested ' + amount(app.Requested_Amount__c)
        }, ' | ');
    }

    public static String formatDetails(ApplicationForm app) {
        List<String> lines = new List<String>{
            'Application: ' + app.Name,
            'Status: ' + valueOrDash(app.Status__c),
            'Applicant: ' + applicantName(app),
            'Product: ' + valueOrDash(app.Product_Name__c)
                + (app.Product_Type__c == null ? '' : ' (' + app.Product_Type__c + ')'),
            'Requested amount: ' + amount(app.Requested_Amount__c),
            'Term: ' + (app.Term_Months__c == null ? '-' : app.Term_Months__c.intValue() + ' months'),
            'Channel: ' + valueOrDash(app.Channel__c),
            'Current step: ' + valueOrDash(app.Current_Step__c),
            'Registered: ' + dateTimeText(app.Registration_Date__c),
            'Submitted: ' + dateTimeText(app.Submitted_Date__c),
            'Owner: ' + (app.Owner == null ? '-' : app.Owner.Name),
            documentsLine(app),
            'Missing documents: ' + formatMissingDocuments(missingDocuments(app.Id))
        };
        if (app.Officer_Reviewed_Date__c != null) {
            lines.add('Loan Officer decision: ' + app.Officer_Reviewed_By__r?.Name + ' on '
                + dateTimeText(app.Officer_Reviewed_Date__c) + ' - ' + valueOrDash(app.Officer_Comments__c));
        }
        if (app.Manager_Reviewed_Date__c != null) {
            lines.add('Loan Manager decision: ' + app.Manager_Reviewed_By__r?.Name + ' on '
                + dateTimeText(app.Manager_Reviewed_Date__c) + ' - ' + valueOrDash(app.Manager_Comments__c));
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
        lines.add('Record: ' + recordUrl(app.Id));
        return String.join(lines, '\n');
    }

    public static String formatStatus(ApplicationForm app) {
        return String.join(new List<String>{
            app.Name + ' is ' + valueOrDash(app.Status__c) + '.',
            'Submitted: ' + dateTimeText(app.Submitted_Date__c),
            documentsLine(app),
            'Missing documents: ' + formatMissingDocuments(missingDocuments(app.Id))
        }, '\n');
    }

    // Next steps are fixed per status; the agent must not invent its own.
    public static String nextSteps(ApplicationForm app) {
        List<DocumentChecklistItem> missing = missingDocuments(app.Id);
        String step;
        switch on app.Status__c {
            when 'Registered' {
                step = 'Waiting for the applicant to open the secure link and complete the application.';
            }
            when 'In Progress' {
                step = 'The applicant is completing the application. No reviewer action until it is submitted.';
            }
            when 'Submitted' {
                step = 'Ready for Loan Officer review. The Loan Officer can approve it for manager review, '
                    + 'reject it with a reason, or request more information.';
            }
            when 'Under Review' {
                step = 'Loan Officer review is in progress. Next decision: approve for manager review, '
                    + 'reject with a reason, or request more information.';
            }
            when 'More Information Required' {
                step = 'Waiting for the applicant to provide the requested information and resubmit. '
                    + 'The application stays open and returns to review after resubmission.';
            }
            when 'Pending Manager Approval' {
                step = 'Approved by the Loan Officer and waiting for the Loan Manager\'s final decision: '
                    + 'approve, reject with a reason, or request more information.';
            }
            when 'Approved' {
                step = 'Final approval is recorded. No further review action is needed.';
            }
            when 'Rejected' {
                step = 'The application is rejected and closed. No further review action is possible.';
            }
            when else {
                step = 'No defined next step for status "' + valueOrDash(app.Status__c) + '".';
            }
        }
        if (!missing.isEmpty() && app.Status__c != 'Approved' && app.Status__c != 'Rejected') {
            step += '\nOutstanding required documents: ' + formatMissingDocuments(missing);
        }
        return app.Name + ' (' + valueOrDash(app.Status__c) + ')\n' + step;
    }

    public static String formatMissingDocuments(List<DocumentChecklistItem> docs) {
        if (docs.isEmpty()) {
            return 'None';
        }
        List<String> names = new List<String>();
        for (DocumentChecklistItem doc : docs) {
            String text = doc.Name + ' (' + (doc.Status == 'Rejected' ? 'Rejected' : 'Pending') + ')';
            if (doc.Status == 'Rejected' && String.isNotBlank(doc.Comments)) {
                text += ' - ' + doc.Comments;
            }
            names.add(text);
        }
        return String.join(names, '; ');
    }

    /** Each required document of one application, and whether the documentation is complete (all verified). */
    public static String formatDocuments(ApplicationForm app) {
        List<String> lines = new List<String>();
        Integer required = 0;
        Integer verified = 0;
        Integer waiting = 0;
        Integer missing = 0;
        for (DocumentChecklistItem doc : OptimaDocumentChecklistService.itemsForApplication(app.Id)) {
            if (!doc.IsRequired) {
                continue;
            }
            required++;
            String state;
            if (doc.Status == 'Accepted') {
                verified++;
                state = 'Verified' + (doc.ValidatedBy == null ? '' : ' by ' + doc.ValidatedBy.Name);
            } else if (doc.Status == 'Pending') {
                waiting++;
                state = 'Uploaded, waiting for verification';
            } else if (doc.Status == 'Rejected') {
                missing++;
                state = 'Rejected' + (String.isBlank(doc.Comments) ? '' : ' - ' + doc.Comments);
            } else {
                missing++;
                state = 'Not uploaded';
            }
            lines.add('- ' + doc.Name + ': ' + state);
        }
        if (required == 0) {
            return app.Name + ' has no required documents.';
        }
        String headline;
        if (verified == required) {
            headline = ':white_check_mark: Documentation for ' + app.Name + ' is complete: all ' + required
                + ' required documents are verified.';
        } else {
            List<String> open = new List<String>();
            if (waiting > 0) {
                open.add(waiting + ' waiting for verification');
            }
            if (missing > 0) {
                open.add(missing + ' still needed from the applicant');
            }
            headline = 'Documentation for ' + app.Name + ' is not complete: ' + verified + ' of ' + required
                + ' required documents verified, ' + String.join(open, ', ') + '.';
        }
        return headline + '\n' + String.join(lines, '\n');
    }

    // ---------- Helpers ----------

    private static String documentsLine(ApplicationForm app) {
        Integer required = 0;
        Integer uploaded = 0;
        for (DocumentChecklistItem doc : OptimaDocumentChecklistService.itemsForApplication(app.Id)) {
            if (!doc.IsRequired) {
                continue;
            }
            required++;
            if (doc.Status == 'Pending' || doc.Status == 'Accepted') {
                uploaded++;
            }
        }
        return 'Documents: ' + uploaded + ' of ' + required + ' uploaded';
    }

    public static String applicantName(ApplicationForm app) {
        if (app.Primary_Applicant__r == null) {
            return '-';
        }
        String name = String.join(new List<String>{
            app.Primary_Applicant__r.FirstName == null ? '' : app.Primary_Applicant__r.FirstName,
            app.Primary_Applicant__r.LastName == null ? '' : app.Primary_Applicant__r.LastName
        }, ' ').trim();
        return String.isBlank(name) ? '-' : name;
    }

    public static String amount(Decimal value) {
        return value == null ? '-' : value.setScale(2).format();
    }

    private static String dateTimeText(Datetime value) {
        return value == null ? '-' : value.format('yyyy-MM-dd HH:mm z');
    }

    private static String valueOrDash(String value) {
        return String.isBlank(value) ? '-' : value;
    }

    public static String recordUrl(Id recordId) {
        return URL.getOrgDomainUrl().toExternalForm() + '/' + recordId;
    }

    private static Id toApplicationId(String value) {
        return toIdOfType(value, ApplicationForm.SObjectType);
    }

    private static Id toUserId(String value) {
        return toIdOfType(value, User.SObjectType);
    }

    private static Id toIdOfType(String value, SObjectType expected) {
        if (String.isBlank(value)) {
            return null;
        }
        try {
            Id candidate = Id.valueOf(value.trim());
            return candidate.getSObjectType() == expected ? candidate : null;
        } catch (Exception e) {
            return null;
        }
    }
}