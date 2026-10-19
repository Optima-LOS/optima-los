/** Agent action: estimated monthly payment for an Optima loan at its starting rate. */
public with sharing class OptimaEstimatePaymentAction {

    public class Request {
        @InvocableVariable(label='Product Name' description='Loan name in English or Spanish.' required=true)
        public String productName;
        @InvocableVariable(label='Amount' description='Loan amount in USD.' required=true)
        public Decimal amount;
        @InvocableVariable(label='Term Months' description='Loan term in months.' required=true)
        public Integer termMonths;
        @InvocableVariable(label='Language' description='en for English, es for Spanish. Use the language the customer writes in.')
        public String language;
    }

    public class Response {
        @InvocableVariable(label='Estimate' description='Estimated monthly payment, or why it cannot be calculated.')
        public String estimate;
    }

    @InvocableMethod(label='Estimate Optima Loan Payment' description='Estimates the fixed monthly payment of an Optima loan for an amount and term, using the product starting rate.')
    public static List<Response> run(List<Request> requests) {
        List<Response> out = new List<Response>();
        for (Request r : requests) {
            Response res = new Response();
            res.estimate = OptimaProductAgentService.estimatePayment(r.productName, r.amount, r.termMonths, r.language);
            out.add(res);
        }
        return out;
    }
}
