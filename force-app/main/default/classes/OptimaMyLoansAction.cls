/**
 * Agent actions (Olivia): the verified customer's own loans, accounts and applications (Get My Optima Loans), and the
 * details of one of them (Get Optima Loan Details). The customer is identified only by the verificationKey of a
 * verified email code (OptimaLoanOtpService.verifiedCustomer); without one, the customer is asked to verify first.
 */
public with sharing class OptimaMyLoansAction {

    public class Request {
        @InvocableVariable(label='Verification Key' description='The verificationKey from Send Optima Loan Verification Code, after Verify Optima Loan Code succeeded.')
        public String verificationKey;
        @InvocableVariable(label='Language' description='en for English, es for Spanish. Use the language the customer writes in.')
        public String language;
    }

    public class Response {
        @InvocableVariable(label='Message' description='The customer\'s loans, accounts and applications, or what to do first.')
        public String message;
        @InvocableVariable(label='Needs Verification' description='True when the customer is not verified (or the verification is over an hour old): ask for their email and DUI and send a code first.')
        public Boolean needsVerification;
    }

    @InvocableMethod(label='Get My Optima Loans' description='Lists the verified customer\'s Optima loans and accounts (balance, next payment) and their loan applications (status, amounts).')
    public static List<Response> run(List<Request> requests) {
        List<Response> out = new List<Response>();
        for (Request r : requests) {
            out.add(answer(r.verificationKey, OptimaProductAgentService.language(r.language), null, false));
        }
        return out;
    }

    /** Shared by both loan actions. */
    public static Response answer(String verificationKey, String l, String reference, Boolean details) {
        Response res = new Response();
        res.needsVerification = false;
        try {
            Id customerId = OptimaLoanOtpService.verifiedCustomer(verificationKey);
            res.message = details
                ? OptimaCustomerLoanService.loanDetails(customerId, reference, l)
                : OptimaCustomerLoanService.myLoans(customerId, l);
        } catch (OptimaCustomerLoanService.NotVerifiedException e) {
            res.needsVerification = true;
            res.message = l == 'es'
                ? 'El cliente no está verificado (o la verificación tiene más de una hora). Pídale su correo y su número de DUI y use Send Optima Loan Verification Code.'
                : 'The customer is not verified (or the verification is over an hour old). Ask for their email and DUI number and use Send Optima Loan Verification Code.';
        } catch (Exception e) {
            res.message = l == 'es'
                ? 'No pude consultar los créditos en este momento. El cliente puede llamar al (503) 2121-0606.'
                : 'I could not look up the loans right now. The customer can call (503) 2121-0606.';
        }
        return res;
    }
}