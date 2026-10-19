/** Agent action: full details of one Optima product, including the documents needed to apply. */
public with sharing class OptimaProductDetailsAction {

    public class Request {
        @InvocableVariable(label='Product Name' description='Product name in English or Spanish, e.g. Seasonal Loan or Crédito de temporada.' required=true)
        public String productName;
        @InvocableVariable(label='Language' description='en for English, es for Spanish. Use the language the customer writes in.')
        public String language;
    }

    public class Response {
        @InvocableVariable(label='Details' description='Description, benefits, requirements, limits, starting rate and documents to apply.')
        public String details;
    }

    @InvocableMethod(label='Get Optima Product Details' description='Returns the description, benefits, requirements, amount and term limits, starting rate and required documents of an Optima product.')
    public static List<Response> run(List<Request> requests) {
        List<Response> out = new List<Response>();
        for (Request r : requests) {
            Response res = new Response();
            res.details = OptimaProductAgentService.productDetails(r.productName, r.language);
            out.add(res);
        }
        return out;
    }
}
