/**
 * Agent action (Olivia), step 2 of a customer checking their own loans: checks the code they received by email, or
 * resends it. Once the code is right, the same verificationKey is what Get My Optima Loans and Get Optima Loan Details
 * accept as proof of who the customer is (for an hour).
 */
public with sharing class OptimaVerifyLoanCodeAction {

    public class Request {
        @InvocableVariable(label='Verification Key' description='The verificationKey returned by Send Optima Loan Verification Code.' required=true)
        public String verificationKey;
        @InvocableVariable(label='Code' description='The code the customer typed. Leave empty when resending.')
        public String code;
        @InvocableVariable(label='Resend' description='True to email a new code instead of verifying.')
        public Boolean resend;
        @InvocableVariable(label='Language' description='en for English, es for Spanish.')
        public String language;
    }

    public class Response {
        @InvocableVariable(label='Success' description='True when the customer is verified and their loans can be shown.')
        public Boolean success;
        @InvocableVariable(label='Message' description='What to tell the customer, or what to do next.')
        public String message;
    }

    @InvocableMethod(label='Verify Optima Loan Code' description='Checks the verification code the customer typed so they can see their own loans, or resends the code.')
    public static List<Response> run(List<Request> requests) {
        List<Response> out = new List<Response>();
        for (Request r : requests) {
            out.add(verify(r));
        }
        return out;
    }

    private static Response verify(Request r) {
        String l = OptimaProductAgentService.language(r.language);
        Response res = new Response();
        res.success = false;
        if (String.isBlank(r.verificationKey)) {
            res.message = l == 'es'
                ? 'Aún no se ha enviado un código. Pida al cliente su correo y su DUI y use Send Optima Loan Verification Code.'
                : 'No code has been sent yet. Ask the customer for their email and DUI and use Send Optima Loan Verification Code.';
            return res;
        }
        Savepoint sp = Database.setSavepoint();
        try {
            if (r.resend == true) {
                OptimaLoanOtpService.Challenge challenge = OptimaLoanOtpService.resend(r.verificationKey);
                res.message = l == 'es'
                    ? 'Si los datos coinciden, enviamos un nuevo código a ' + challenge.maskedEmail + '.'
                    : 'If the details match, we sent a new code to ' + challenge.maskedEmail + '.';
                return res;
            }
            String code = r.code == null ? '' : r.code.replaceAll('\\D', '');
            OptimaLoanOtpService.Result result = OptimaLoanOtpService.verify(r.verificationKey, code);
            if (result.success) {
                res.success = true;
                res.message = l == 'es'
                    ? 'Verificación correcta' + (String.isNotBlank(result.firstName) ? ', ' + result.firstName : '')
                        + '. Ahora use Get My Optima Loans (o Get Optima Loan Details) con el mismo verificationKey para responder su pregunta.'
                    : 'Verified' + (String.isNotBlank(result.firstName) ? ', ' + result.firstName : '')
                        + '. Now use Get My Optima Loans (or Get Optima Loan Details) with the same verificationKey to answer their question.';
                return res;
            }
            res.message = errorText(result.errorCode, l);
            if (result.errorCode == OptimaPortalException.INVALID_CODE && result.attemptsRemaining != null) {
                res.message += l == 'es'
                    ? ' Intentos restantes: ' + result.attemptsRemaining + '.'
                    : ' Attempts left: ' + result.attemptsRemaining + '.';
            }
        } catch (OptimaPortalException e) {
            Database.rollback(sp);
            res.message = errorText(e.getMessage(), l);
        } catch (Exception e) {
            Database.rollback(sp);
            res.message = errorText(null, l);
        }
        return res;
    }

    public static String errorText(String code, String l) {
        Map<String, List<String>> text = new Map<String, List<String>>{
            OptimaPortalException.INVALID_CODE => new List<String>{
                'That code is not correct. Ask the customer to check the email and type it again.',
                'Ese código no es correcto. Pida al cliente que revise el correo y lo escriba de nuevo.' },
            OptimaPortalException.CODE_EXPIRED => new List<String>{
                'That code has expired or is no longer valid. Offer to send a new one.',
                'Ese código venció o ya no es válido. Ofrezca enviar uno nuevo.' },
            OptimaPortalException.TOO_MANY_ATTEMPTS => new List<String>{
                'Too many wrong codes. Ask for the email and DUI again to start over.',
                'Demasiados intentos. Pida de nuevo el correo y el DUI para empezar otra vez.' },
            OptimaPortalException.RESEND_LIMIT => new List<String>{
                'No more codes can be sent. Ask for the email and DUI again to start over.',
                'Ya no se pueden enviar más códigos. Pida de nuevo el correo y el DUI para empezar otra vez.' },
            OptimaPortalException.RESEND_TOO_SOON => new List<String>{
                'Please wait a moment before asking for a new code.',
                'Espere un momento antes de pedir un nuevo código.' }
        };
        List<String> pair = code == null ? null : text.get(code);
        if (pair == null) {
            return l == 'es'
                ? 'No pude verificar al cliente en este momento. Puede llamar al (503) 2121-0606.'
                : 'I could not verify the customer right now. They can call (503) 2121-0606.';
        }
        return l == 'es' ? pair[1] : pair[0];
    }
}