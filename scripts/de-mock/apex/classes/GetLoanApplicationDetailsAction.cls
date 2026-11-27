/** optimaDE version for OptiLoanAgent: same name and inputs as the force-app action. Deploy only to optimaDE. */
public with sharing class GetLoanApplicationDetailsAction {

    public class Request {
        @InvocableVariable(label='Loan Application' description='Application number (for example AF-00000041) or record Id.' required=true)
        public String loanApplicationId;
    }

    public class Response {
        @InvocableVariable(label='Application Details' description='Application details as text.')
        public String applicationDetails;
    }

    @InvocableMethod(label='Get Loan Application Details' description='Returns the details of one loan application: status, applicant, product, amount, documents, missing documents and review decisions.' category='Optima Loan Assistant')
    public static List<Response> run(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request q : requests) {
            Response r = new Response();
            try {
                r.applicationDetails = OptimaDeLoanService.formatDetails(OptimaDeLoanService.findApplication(q.loanApplicationId));
            } catch (Exception e) {
                r.applicationDetails = e.getMessage();
            }
            responses.add(r);
        }
        return responses;
    }
}
