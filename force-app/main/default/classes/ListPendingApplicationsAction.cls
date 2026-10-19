public with sharing class ListPendingApplicationsAction {

    public class Request {
        @InvocableVariable(label='Reviewer Id' description='Optional Salesforce User Id. When given, only that owner\'s applications are listed.')
        public String reviewerId;
    }

    public class Response {
        @InvocableVariable(label='Pending Applications' description='One line per application awaiting review.')
        public String pendingApplications;
    }

    @InvocableMethod(
        label='List Pending Review Applications'
        description='Lists loan applications waiting on a reviewer: Submitted, Under Review or Pending Manager Approval.'
        category='Optima Loan Assistant'
    )
    public static List<Response> run(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request request : requests) {
            Response response = new Response();
            try {
                response.pendingApplications = LoanAgentService.formatList(
                    LoanAgentService.pendingApplications(request.reviewerId),
                    'There are no loan applications pending review.'
                );
            } catch (Exception e) {
                response.pendingApplications = 'Could not list pending applications: ' + e.getMessage();
            }
            responses.add(response);
        }
        return responses;
    }
}
