/**
 * Agent action (Opti), step 2 of registering from the chat: checks the code the customer received by
 * email and, when it is correct, creates the application (same as the website). Can also resend the code.
 */
public with sharing class OptimaVerifyRegistrationAction {

    public class Request {
        @InvocableVariable(label='Verification Key' description='The key returned by Send Optima Registration Code.' required=true)
        public String verificationKey;
        @InvocableVariable(label='Code' description='The code the customer typed. Leave empty when resending.')
        public String code;
        @InvocableVariable(label='Resend' description='True to email a new code instead of verifying.')
        public Boolean resend;
        @InvocableVariable(label='Language' description='en for English, es for Spanish.')
        public String language;
        @InvocableVariable(label='Phone Call ID' description='Only on a phone call: the Call ID from the [Phone call] note at the start of the conversation. Leave empty in chat.')
        public String phoneCallId;
    }

    public class Response {
        @InvocableVariable(label='Success' description='True when the application was created.')
        public Boolean success;
        @InvocableVariable(label='Message' description='Application number and continue link, or what to do next.')
        public String message;
    }

    @InvocableMethod(label='Verify Optima Registration Code' description='Verifies the email code the customer typed and creates their Optima application, or resends the code.')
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
        Savepoint sp = Database.setSavepoint();
        try {
            if (r.resend == true) {
                OptimaPortalModels.OtpChallenge challenge = OptimaOtpService.resendOtp(r.verificationKey);
                res.message = l == 'es'
                    ? 'Enviamos un nuevo código a ' + challenge.maskedEmail + '.'
                    : 'We sent a new code to ' + challenge.maskedEmail + '.';
                return res;
            }
            String code = r.code == null ? '' : r.code.replaceAll('\\D', '');
            OptimaPortalModels.OtpVerifyResult result = OptimaOtpService.verifyRegistration(r.verificationKey, code);
            if (result.success == true) {
                res.success = true;
                res.message = OptimaRegisterApplicantAction.created(
                    result.registration, l, OptimaPhoneApplicationText.cleanCallSid(r.phoneCallId)
                );
                return res;
            }
            res.message = OptimaRegisterApplicantAction.errorText(result.errorCode, l);
            if (result.attemptsRemaining != null && result.errorCode == OptimaPortalException.INVALID_CODE) {
                res.message += l == 'es'
                    ? ' Intentos restantes: ' + result.attemptsRemaining + '.'
                    : ' Attempts left: ' + result.attemptsRemaining + '.';
            }
        } catch (OptimaPortalException e) {
            Database.rollback(sp);
            res.message = OptimaRegisterApplicantAction.errorText(e.getMessage(), l);
        } catch (Exception e) {
            Database.rollback(sp);
            res.message = OptimaRegisterApplicantAction.errorText(null, l);
        }
        return res;
    }
}