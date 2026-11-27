/** optimaDE version for OptiLoanAgent: same name and inputs as the force-app action. Deploy only to optimaDE. */
public with sharing class RequestMoreInformationAction {

    public class Request {
        @InvocableVariable(label='Loan Application' description='Application number (for example AF-00000041) or record Id.' required=true)
        public String loanApplicationId;
        @InvocableVariable(label='Requested Items' description='Documents or corrections needed, as stated by the user.' required=true)
        public String requestedItems;
    }

    public class Response {
        @InvocableVariable(label='Success' description='True only when Salesforce saved the decision.')
        public Boolean success;
        @InvocableVariable(label='Result' description='Message to show the user exactly as returned.')
        public String result;
    }

    @InvocableMethod(label='Request More Information' description='Sets the application to More Information Required and records the documents or corrections the applicant must provide.' category='Optima Loan Assistant')
    public static List<Response> run(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request q : requests) {
            Response r = new Response();
            OptimaDeLoanService.Outcome o = OptimaDeLoanService.requestMoreInformation(q.loanApplicationId, q.requestedItems);
            r.success = o.success;
            r.result = o.message;
            responses.add(r);
        }
        return responses;
    }
}
