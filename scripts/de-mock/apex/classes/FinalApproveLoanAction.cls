/** optimaDE version for OptiLoanAgent: same name and inputs as the force-app action. Deploy only to optimaDE. */
public with sharing class FinalApproveLoanAction {

    public class Request {
        @InvocableVariable(label='Loan Application' description='Application number (for example AF-00000041) or record Id.' required=true)
        public String loanApplicationId;
        @InvocableVariable(label='Approved Amount' description='Approved loan amount. Leave blank to approve the requested amount.')
        public String approvedAmount;
        @InvocableVariable(label='Comments' description='Loan Manager comments.')
        public String comments;
    }

    public class Response {
        @InvocableVariable(label='Success' description='True only when Salesforce saved the decision.')
        public Boolean success;
        @InvocableVariable(label='Result' description='Message to show the user exactly as returned.')
        public String result;
    }

    @InvocableMethod(label='Final Approve Loan Application' description='Loan Manager decision: approves an application Pending Manager Approval and records the approved amount.' category='Optima Loan Assistant')
    public static List<Response> run(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request q : requests) {
            Response r = new Response();
            Decimal amount = OptimaDeLoanService.parseAmount(q.approvedAmount);
            if (String.isNotBlank(q.approvedAmount) && amount == null) {
                r.success = false;
                r.result = 'Not completed. "' + q.approvedAmount + '" is not a valid amount. No changes were made.';
            } else {
                OptimaDeLoanService.Outcome o = OptimaDeLoanService.finalApprove(q.loanApplicationId, amount, q.comments);
                r.success = o.success;
                r.result = o.message;
            }
            responses.add(r);
        }
        return responses;
    }
}
