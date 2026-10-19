/** Agent action: lists Optima products (optionally only loans or savings, business or personal). */
public with sharing class OptimaListProductsAction {

    public class Request {
        @InvocableVariable(label='Language' description='en for English, es for Spanish. Use the language the customer writes in.')
        public String language;
        @InvocableVariable(label='Product Type' description='Optional: Loan or Savings.')
        public String productType;
        @InvocableVariable(label='Category' description='Optional: Business or Personal.')
        public String category;
    }

    public class Response {
        @InvocableVariable(label='Products' description='Optima products with amounts, terms and starting rates.')
        public String products;
    }

    @InvocableMethod(label='List Optima Products' description='Lists the products Optima offers on its website, with amounts, terms and starting interest rates.')
    public static List<Response> run(List<Request> requests) {
        List<Response> out = new List<Response>();
        for (Request r : requests) {
            Response res = new Response();
            res.products = OptimaProductAgentService.listProducts(r.language, r.productType, r.category);
            out.add(res);
        }
        return out;
    }
}
