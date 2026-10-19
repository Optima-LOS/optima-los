public with sharing class RejectLoanApplicationAction {

    public class Request {
        @InvocableVariable(label='Loan Application' description='Application number (for example AF-00001001) or record Id.' required=true)
        public String loanApplicationId;

        @InvocableVariable(label='Rejection Reason' description='Why the application is rejected. Required.' required=true)
        public String rejectionReason;
    }

    public class Response {
        @InvocableVariable(label='Success' description='True only when Salesforce saved the decision.')
        public Boolean success;

        @InvocableVariable(label='Result' description='Message to show the user exactly as returned.')
        public String result;
    }

    @InvocableMethod(
        label='Reject Loan Application'
        description='Rejects a loan application at its current review stage, closes it and disqualifies the Lead. A rejection reason is required.'
        category='Optima Loan Assistant'
    )
    public static List<Response> run(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request request : requests) {
            LoanReviewService.Outcome outcome = LoanReviewService.reject(request.loanApplicationId, request.rejectionReason);
            Response response = new Response();
            response.success = outcome.success;
            response.result = outcome.message;
            responses.add(response);
        }
        return responses;
    }
}