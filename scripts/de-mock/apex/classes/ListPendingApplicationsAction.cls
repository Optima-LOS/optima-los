/** optimaDE version for OptiLoanAgent: same name and inputs as the force-app action. Deploy only to optimaDE. */
public with sharing class ListPendingApplicationsAction {

    public class Request {
        @InvocableVariable(label='Reviewer Id' description='Not used in the demo org; leave blank.')
        public String reviewerId;
    }

    public class Response {
        @InvocableVariable(label='Pending Applications' description='One line per pending application.')
        public String pendingApplications;
    }

    @InvocableMethod(label='List Pending Review Applications' description='Lists applications waiting for a reviewer: Submitted, Under Review or Pending Manager Approval.' category='Optima Loan Assistant')
    public static List<Response> run(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request q : requests) {
            Response r = new Response();
            try {
                r.pendingApplications = OptimaDeLoanService.formatList(OptimaDeLoanService.pendingApplications(), 'No applications are waiting for review.');
            } catch (Exception e) {
                r.pendingApplications = 'Could not list pending applications: ' + e.getMessage();
            }
            responses.add(r);
        }
        return responses;
    }
}
