/** optimaDE version for OptiLoanAgent: same name and inputs as the force-app action. Deploy only to optimaDE. */
public with sharing class GetApplicationStatusAction {

    public class Request {
        @InvocableVariable(label='Loan Application' description='Application number (for example AF-00000041) or record Id.' required=true)
        public String loanApplicationId;
    }

    public class Response {
        @InvocableVariable(label='Status Summary' description='Status summary as text.')
        public String statusSummary;
    }

    @InvocableMethod(label='Get Loan Application Status' description='Returns the status, submission date and document progress of one loan application.' category='Optima Loan Assistant')
    public static List<Response> run(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request q : requests) {
            Response r = new Response();
            try {
                r.statusSummary = OptimaDeLoanService.formatStatus(OptimaDeLoanService.findApplication(q.loanApplicationId));
            } catch (Exception e) {
                r.statusSummary = e.getMessage();
            }
            responses.add(r);
        }
        return responses;
    }
}
