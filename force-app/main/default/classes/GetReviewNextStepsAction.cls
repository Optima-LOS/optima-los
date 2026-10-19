public with sharing class GetReviewNextStepsAction {

    public class Request {
        @InvocableVariable(label='Loan Application' description='Application number (for example AF-00001001) or record Id.' required=true)
        public String loanApplicationId;
    }

    public class Response {
        @InvocableVariable(label='Next Steps')
        public String nextSteps;
    }

    @InvocableMethod(
        label='Get Loan Review Next Steps'
        description='Returns the defined next review step for a loan application based on its status and outstanding documents.'
        category='Optima Loan Assistant'
    )
    public static List<Response> run(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request request : requests) {
            Response response = new Response();
            try {
                response.nextSteps = LoanAgentService.nextSteps(
                    LoanAgentService.findApplication(request.loanApplicationId)
                );
            } catch (Exception e) {
                response.nextSteps = e.getMessage();
            }
            responses.add(response);
        }
        return responses;
    }
}