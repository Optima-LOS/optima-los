/** optimaDE version for OptiLoanAgent: same name and inputs as the force-app action. Deploy only to optimaDE. */
public with sharing class GetReviewNextStepsAction {

    public class Request {
        @InvocableVariable(label='Loan Application' description='Application number (for example AF-00000041) or record Id.' required=true)
        public String loanApplicationId;
    }

    public class Response {
        @InvocableVariable(label='Next Steps' description='Next steps as text.')
        public String nextSteps;
    }

    @InvocableMethod(label='Get Loan Review Next Steps' description='Returns the fixed next step in the review process for one application, based on its status and documents.' category='Optima Loan Assistant')
    public static List<Response> run(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request q : requests) {
            Response r = new Response();
            try {
                r.nextSteps = OptimaDeLoanService.nextSteps(OptimaDeLoanService.findApplication(q.loanApplicationId));
            } catch (Exception e) {
                r.nextSteps = e.getMessage();
            }
            responses.add(r);
        }
        return responses;
    }
}
