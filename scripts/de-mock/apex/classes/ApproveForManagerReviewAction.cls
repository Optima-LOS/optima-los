/** optimaDE version for OptiLoanAgent: same name and inputs as the force-app action. Deploy only to optimaDE. */
public with sharing class ApproveForManagerReviewAction {

    public class Request {
        @InvocableVariable(label='Loan Application' description='Application number (for example AF-00000041) or record Id.' required=true)
        public String loanApplicationId;
        @InvocableVariable(label='Comments' description='Loan Officer review comments.')
        public String comments;
    }

    public class Response {
        @InvocableVariable(label='Success' description='True only when Salesforce saved the decision.')
        public Boolean success;
        @InvocableVariable(label='Result' description='Message to show the user exactly as returned.')
        public String result;
    }

    @InvocableMethod(label='Approve Loan Application for Manager Review' description='Loan Officer decision: moves a Submitted or Under Review application to Pending Manager Approval.' category='Optima Loan Assistant')
    public static List<Response> run(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request q : requests) {
            Response r = new Response();
            OptimaDeLoanService.Outcome o = OptimaDeLoanService.approveForManagerReview(q.loanApplicationId, q.comments);
            r.success = o.success;
            r.result = o.message;
            responses.add(r);
        }
        return responses;
    }
}
