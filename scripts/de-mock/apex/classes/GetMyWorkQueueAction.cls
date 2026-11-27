/** optimaDE version for OptiLoanAgent: same name and inputs as the force-app action. Deploy only to optimaDE. */
public with sharing class GetMyWorkQueueAction {

    public class Request {
        @InvocableVariable(label='Focus' description='Optional: "overdue" to list only overdue applications, or leave blank for the full queue.')
        public String focus;
    }

    public class Response {
        @InvocableVariable(label='My Work' description='The user\'s queue: one line per application with status, documents and next step, then waiting, team queues and tasks.')
        public String myWork;
    }

    @InvocableMethod(label='Get My Loan Work Queue' description='Returns the current user\'s own loan work: applications they own with document progress and the next step, applicants waiting to send information, overdue items, applications waiting in the Loan Review and Manager Approval queues, and tasks due.' category='Optima Loan Assistant')
    public static List<Response> run(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request q : requests) {
            Response r = new Response();
            try {
                r.myWork = OptimaDeLoanService.workQueue(q != null && q.focus != null && q.focus.trim().toLowerCase() == 'overdue');
            } catch (Exception e) {
                r.myWork = 'Could not load your work queue: ' + e.getMessage();
            }
            responses.add(r);
        }
        return responses;
    }
}
