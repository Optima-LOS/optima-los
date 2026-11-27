/**
 * Agent action (Olivia), step 1 of a customer checking their own loans: emails a verification code when the email and
 * ID number (DUI) belong to the same Optima customer. The answer is the same whether or not they match, so nobody can
 * find out from the chat who is a customer. The verification key returned is passed to the next steps by the agent.
 */
public with sharing class OptimaSendLoanCodeAction {

    public class Request {
        @InvocableVariable(label='Email' description='The email address the customer gave Optima, exactly as they typed it.' required=true)
        public String email;
        @InvocableVariable(label='ID Number' description='The customer\'s DUI (ID document number), exactly as they typed it, e.g. 01234567-8.' required=true)
        public String idNumber;
        @InvocableVariable(label='Language' description='en for English, es for Spanish. Use the language the customer writes in.')
        public String language;
    }

    public class Response {
        @InvocableVariable(label='Message' description='What to tell the customer.')
        public String message;
        @InvocableVariable(label='Verification Key' description='Internal key to pass to Verify Optima Loan Code and, once verified, to the loan actions. Never show it.')
        public String verificationKey;
    }

    @InvocableMethod(label='Send Optima Loan Verification Code' description='Emails a verification code to a customer who wants to check their own loans or applications, after they give their email and ID number (DUI).')
    public static List<Response> run(List<Request> requests) {
        List<Response> out = new List<Response>();
        for (Request r : requests) {
            out.add(send(r));
        }
        return out;
    }

    private static Response send(Request r) {
        String l = OptimaProductAgentService.language(r.language);
        Response res = new Response();
        Savepoint sp = Database.setSavepoint();
        try {
            OptimaLoanOtpService.Challenge challenge = OptimaLoanOtpService.start(r.email, r.idNumber, l);
            res.verificationKey = challenge.verificationKey;
            res.message = l == 'es'
                ? 'Si el correo y el DUI coinciden con un cliente de Optima, enviamos un código de ' + challenge.codeLength
                    + ' dígitos a ' + challenge.maskedEmail + '. Vence en ' + challenge.expiresInMinutes
                    + ' minutos. Pida al cliente que escriba el código.'
                : 'If the email and DUI match an Optima customer, we sent a ' + challenge.codeLength + '-digit code to '
                    + challenge.maskedEmail + '. It expires in ' + challenge.expiresInMinutes
                    + ' minutes. Ask the customer to type the code.';
        } catch (OptimaPortalException e) {
            Database.rollback(sp);
            res.message = e.getMessage() == OptimaPortalException.REQUIRED_FIELDS
                ? (l == 'es' ? 'Se necesitan el correo y el número de DUI del cliente.' : 'Both the customer\'s email and DUI number are needed.')
                : OptimaVerifyLoanCodeAction.errorText(e.getMessage(), l);
        } catch (Exception e) {
            Database.rollback(sp);
            res.message = OptimaVerifyLoanCodeAction.errorText(null, l);
        }
        return res;
    }
}