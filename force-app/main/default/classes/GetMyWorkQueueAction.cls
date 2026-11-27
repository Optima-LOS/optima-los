/**
 * Agent action: the signed-in reviewer's own work — their applications with document progress and
 * the next step, applicants who owe information, overdue items, team queues and today's tasks.
 * Runs as the user (with sharing), the same data as their Optima home dashboard.
 */
public with sharing class GetMyWorkQueueAction {

    public class Request {
        @InvocableVariable(label='Focus' description='Optional: "overdue" to list only overdue applications, or leave blank for the full queue.')
        public String focus;
    }

    public class Response {
        @InvocableVariable(label='My Work' description='The user\'s queue: one line per application with status, documents and next step, then waiting, team queues and tasks.')
        public String myWork;
    }

    @InvocableMethod(
        label='Get My Loan Work Queue'
        description='Returns the current user\'s own loan work: applications they own with document progress and the next step, applicants waiting to send information, overdue items, applications waiting in the Loan Review and Manager Approval queues, and tasks due.'
        category='Optima Loan Assistant'
    )
    public static List<Response> run(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request request : requests) {
            Response r = new Response();
            try {
                OptimaHomeController.Summary s = OptimaHomeController.getSummary();
                if (request != null && request.focus != null && request.focus.trim().toLowerCase() == 'overdue') {
                    onlyOverdue(s);
                }
                r.myWork = describe(s);
            } catch (Exception e) {
                r.myWork = 'Could not load your work queue: ' + e.getMessage();
            }
            responses.add(r);
        }
        return responses;
    }

    public static void onlyOverdue(OptimaHomeController.Summary s) {
        List<OptimaHomeController.WorkItem> overdue = new List<OptimaHomeController.WorkItem>();
        for (OptimaHomeController.WorkItem w : s.mine) {
            if (w.hoursWaiting != null && w.hoursWaiting > s.waitingHours) {
                overdue.add(w);
            }
        }
        s.mine = overdue;
    }

    /** Plain-text work queue; also used by Optima Copilot in Slack. */
    public static String describe(OptimaHomeController.Summary s) {
        List<String> lines = new List<String>();
        lines.add('Your queue: ' + s.myQueue + (s.myQueue == 1 ? ' application' : ' applications')
            + ' · ' + s.myOverdue + ' overdue (over ' + s.waitingHours + 'h) · ' + s.docsToVerify + ' documents to verify.');
        for (OptimaHomeController.WorkItem w : s.mine) {
            lines.add('- ' + line(w));
        }
        if (!s.waitingOnApplicant.isEmpty()) {
            lines.add('Waiting on applicants (' + s.waitingOnApplicant.size() + '):');
            for (OptimaHomeController.WorkItem w : s.waitingOnApplicant) {
                lines.add('- ' + line(w) + (w.mine ? '' : ' · owner ' + w.ownerName));
            }
        }
        Integer reviewQueue = 0;
        Integer approvalQueue = 0;
        for (OptimaHomeController.WorkItem w : s.team) {
            if (w.ownerName == 'Loan Review') {
                reviewQueue++;
            } else if (w.ownerName == 'Manager Approval') {
                approvalQueue++;
            }
        }
        lines.add('Unassigned: ' + reviewQueue + ' in Loan Review, ' + approvalQueue + ' waiting in Manager Approval.');
        if (!s.tasks.isEmpty()) {
            lines.add('Tasks due this week:');
            for (OptimaHomeController.TaskItem t : s.tasks) {
                lines.add('- ' + t.subject + (t.dueDate == null ? '' : ' (due ' + t.dueDate.format() + ')')
                    + (t.relatedName == null ? '' : ' · ' + t.relatedName));
            }
        }
        return String.join(lines, '\n');
    }

    private static String line(OptimaHomeController.WorkItem w) {
        String amount = w.amount == null ? '' : ' · $' + w.amount.setScale(0).format();
        String waiting = w.hoursWaiting == null ? '' : ' · waiting ' + (w.hoursWaiting < 24 ? w.hoursWaiting.intValue() + 'h' : (w.hoursWaiting / 24).intValue() + 'd');
        String docs = w.docsTotal > 0 ? ' · documents ' + w.docsVerified + '/' + w.docsTotal + ' verified' : '';
        return w.name + ' · ' + (String.isBlank(w.applicant) ? 'Applicant' : w.applicant) + ' · '
            + (w.product == null ? '' : w.product) + amount + ' · ' + w.status + docs + waiting
            + (w.nextAction == null ? '' : ' → next: ' + w.nextAction);
    }
}