public with sharing class RequestMoreInformationAction {

    public class Request {
        @InvocableVariable(label='Loan Application' description='Application number (for example AF-00001001) or record Id.' required=true)
        public String loanApplicationId;

        @InvocableVariable(label='Requested Items' description='Documents or corrections the applicant must provide. Required.' required=true)
        public String requestedItems;
    }

    public class Response {
        @InvocableVariable(label='Success' description='True only when Salesforce saved the decision.')
        public Boolean success;

        @InvocableVariable(label='Result' description='Message to show the user exactly as returned.')
        public String result;
    }

    @InvocableMethod(
        label='Request More Information'
        description='Sets the application to More Information Required and records the documents or corrections needed from the applicant.'
        category='Optima Loan Assistant'
    )
    public static List<Response> run(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request request : requests) {
            LoanReviewService.Outcome outcome = LoanReviewService.requestMoreInformation(request.loanApplicationId, request.requestedItems);
            Response response = new Response();
            response.success = outcome.success;
            response.result = outcome.message;
            responses.add(response);
        }
        return responses;
    }
}