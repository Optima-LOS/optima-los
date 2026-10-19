public with sharing class GetLoanApplicationDetailsAction {

    public class Request {
        @InvocableVariable(label='Loan Application' description='Application number (for example AF-00001001) or record Id.' required=true)
        public String loanApplicationId;
    }

    public class Response {
        @InvocableVariable(label='Application Details')
        public String applicationDetails;
    }

    @InvocableMethod(
        label='Get Loan Application Details'
        description='Returns the details of one loan application, including missing documents and a record link.'
        category='Optima Loan Assistant'
    )
    public static List<Response> run(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request request : requests) {
            Response response = new Response();
            try {
                response.applicationDetails = LoanAgentService.formatDetails(
                    LoanAgentService.findApplication(request.loanApplicationId)
                );
            } catch (Exception e) {
                response.applicationDetails = e.getMessage();
            }
            responses.add(response);
        }
        return responses;
    }
}