/** optimaDE version for OptiLoanAgent: same name and inputs as the force-app action. Deploy only to optimaDE. */
public with sharing class SearchLoanApplicationsAction {

    public class Request {
        @InvocableVariable(label='Search Query' description='Application number, applicant name, product name or status.')
        public String searchQuery;
    }

    public class Response {
        @InvocableVariable(label='Loan Applications' description='One line per matching application.')
        public String loanApplications;
    }

    @InvocableMethod(label='Search Loan Applications' description='Searches loan applications by application number, applicant name, product or status.' category='Optima Loan Assistant')
    public static List<Response> run(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request q : requests) {
            Response r = new Response();
            try {
                r.loanApplications = OptimaDeLoanService.formatList(OptimaDeLoanService.searchApplications(q.searchQuery), 'No loan applications match "' + q.searchQuery + '".');
            } catch (Exception e) {
                r.loanApplications = 'Search failed: ' + e.getMessage();
            }
            responses.add(r);
        }
        return responses;
    }
}
