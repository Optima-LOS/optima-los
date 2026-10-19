public with sharing class SearchLoanApplicationsAction {

    public class Request {
        @InvocableVariable(label='Search Query' description='Application number, applicant name, product name or status.')
        public String searchQuery;
    }

    public class Response {
        @InvocableVariable(label='Loan Applications' description='One line per matching application.')
        public String loanApplications;
    }

    @InvocableMethod(
        label='Search Loan Applications'
        description='Searches loan applications by application number, applicant name, product or status.'
        category='Optima Loan Assistant'
    )
    public static List<Response> run(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request request : requests) {
            Response response = new Response();
            try {
                response.loanApplications = LoanAgentService.formatList(
                    LoanAgentService.searchApplications(request.searchQuery),
                    'No loan applications match "' + request.searchQuery + '".'
                );
            } catch (Exception e) {
                response.loanApplications = 'Search failed: ' + e.getMessage();
            }
            responses.add(response);
        }
        return responses;
    }
}
