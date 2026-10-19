public with sharing class GetApplicationStatusAction {

    public class Request {
        @InvocableVariable(label='Loan Application' description='Application number (for example AF-00001001) or record Id.' required=true)
        public String loanApplicationId;
    }

    public class Response {
        @InvocableVariable(label='Status Summary')
        public String statusSummary;
    }

    @InvocableMethod(
        label='Get Loan Application Status'
        description='Returns the current status, submission date and document progress of a loan application.'
        category='Optima Loan Assistant'
    )
    public static List<Response> run(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request request : requests) {
            Response response = new Response();
            try {
                response.statusSummary = LoanAgentService.formatStatus(
                    LoanAgentService.findApplication(request.loanApplicationId)
                );
            } catch (Exception e) {
                response.statusSummary = e.getMessage();
            }
            responses.add(response);
        }
        return responses;
    }
}