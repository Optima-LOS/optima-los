/** Agent action (Olivia): details of one of the verified customer's loans, accounts or applications. See OptimaMyLoansAction. */
public with sharing class OptimaLoanDetailsAction {

    public class Request {
        @InvocableVariable(label='Verification Key' description='The verificationKey from Send Optima Loan Verification Code, after Verify Optima Loan Code succeeded.')
        public String verificationKey;
        @InvocableVariable(label='Reference' description='Which loan or application: the application number (e.g. AF-00000048), the last 4 digits of the account number, or the loan name, as the customer gave it.')
        public String reference;
        @InvocableVariable(label='Language' description='en for English, es for Spanish. Use the language the customer writes in.')
        public String language;
    }

    @InvocableMethod(label='Get Optima Loan Details' description='Details of one of the verified customer\'s loans or applications: status, amounts, balance, next payment, missing documents or information requested.')
    public static List<OptimaMyLoansAction.Response> run(List<Request> requests) {
        List<OptimaMyLoansAction.Response> out = new List<OptimaMyLoansAction.Response>();
        for (Request r : requests) {
            out.add(OptimaMyLoansAction.answer(r.verificationKey, OptimaProductAgentService.language(r.language), r.reference, true));
        }
        return out;
    }
}