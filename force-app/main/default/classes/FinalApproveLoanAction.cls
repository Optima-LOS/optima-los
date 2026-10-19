public with sharing class FinalApproveLoanAction {

    public class Request {
        @InvocableVariable(label='Loan Application' description='Application number (for example AF-00001001) or record Id.' required=true)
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

    @InvocableMethod(
        label='Final Approve Loan Application'
        description='Loan Manager decision: approves an application Pending Manager Approval, records the approved amount and converts the Lead to a customer Account.'
        category='Optima Loan Assistant'
    )
    public static List<Response> run(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request request : requests) {
            Response response = new Response();
            Decimal amount = parseAmount(request.approvedAmount);
            if (String.isNotBlank(request.approvedAmount) && amount == null) {
                response.success = false;
                response.result = 'Not completed. "' + request.approvedAmount
                    + '" is not a valid amount. No changes were made.';
            } else {
                LoanReviewService.Outcome outcome = LoanReviewService.finalApprove(
                    request.loanApplicationId, amount, request.comments);
                response.success = outcome.success;
                response.result = outcome.message;
            }
            responses.add(response);
        }
        return responses;
    }

    // Accepts "50000", "50,000.00" or "$50,000". Returns null when blank or unreadable.
    @TestVisible
    private static Decimal parseAmount(String value) {
        if (String.isBlank(value)) {
            return null;
        }
        try {
            return Decimal.valueOf(value.replaceAll('[^0-9.]', ''));
        } catch (Exception e) {
            return null;
        }
    }
}