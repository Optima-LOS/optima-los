/** optimaDE version for OptiLoanAgent: same name and inputs as the force-app action. Deploy only to optimaDE. */
public with sharing class RejectLoanApplicationAction {

    public class Request {
        @InvocableVariable(label='Loan Application' description='Application number (for example AF-00000041) or record Id.' required=true)
        public String loanApplicationId;
        @InvocableVariable(label='Rejection Reason' description='Reason for rejection, as stated by the user.' required=true)
        public String rejectionReason;
    }

    public class Response {
        @InvocableVariable(label='Success' description='True only when Salesforce saved the decision.')
        public Boolean success;
        @InvocableVariable(label='Result' description='Message to show the user exactly as returned.')
        public String result;
    }

    @InvocableMethod(label='Reject Loan Application' description='Rejects the application at the current review stage (Loan Officer or Loan Manager) with a reason and closes it.' category='Optima Loan Assistant')
    public static List<Response> run(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request q : requests) {
            Response r = new Response();
            OptimaDeLoanService.Outcome o = OptimaDeLoanService.reject(q.loanApplicationId, q.rejectionReason);
            r.success = o.success;
            r.result = o.message;
            responses.add(r);
        }
        return responses;
    }
}
