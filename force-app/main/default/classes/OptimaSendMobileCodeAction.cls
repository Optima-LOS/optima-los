/**
 * Agent action (Olivia): after the email check, texts a code to the mobile number Optima has on file for the
 * customer, before sensitive answers (payoff, payment history, arrears and fees). See OptimaStepUpService.
 */
public with sharing class OptimaSendMobileCodeAction {

    public class Request {
        @InvocableVariable(label='Verification Key' description='The verificationKey from Send Optima Loan Verification Code, after Verify Optima Loan Code succeeded.' required=true)
        public String verificationKey;
        @InvocableVariable(label='Language' description='en for English, es for Spanish. Use the language the customer writes in.')
        public String language;
    }

    public class Response {
        @InvocableVariable(label='Message' description='What to tell the customer.')
        public String message;
        @InvocableVariable(label='Mobile Verification Key' description='Internal key to pass to Verify Optima Mobile Code and, once verified, to the sensitive loan actions. Never show it.')
        public String mobileVerificationKey;
    }

    @InvocableMethod(label='Send Optima Mobile Code' description='Texts a verification code to the mobile number on file for a customer already verified by email, before payoff amount, payment history, or arrears and fees.')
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
        try {
            OptimaStepUpService.Challenge c = OptimaStepUpService.start(r.verificationKey, l);
            res.mobileVerificationKey = c.mobileKey;
            Boolean demo = c.channel == OptimaSmsService.CHANNEL_DEMO;
            Boolean whatsapp = c.channel == OptimaSmsService.CHANNEL_WHATSAPP;
            // 2Factor without an approved template reads the code in a phone call instead of a text.
            Boolean call = c.channel == OptimaSmsService.CHANNEL_VOICE
                || (c.channel == OptimaSmsService.CHANNEL_TWOFACTOR
                    && String.isBlank(OptimaSmsService.settings().Two_Factor_Template__c));
            if (l == 'es') {
                res.message = (demo
                    ? 'Modo de prueba: enviamos por correo el código que se enviaría al celular terminado en ' + c.phoneEnding
                    : 'Enviamos un código de ' + c.codeLength + ' dígitos por ' + (whatsapp ? 'WhatsApp' : (call ? 'llamada telefónica' : 'mensaje de texto'))
                        + ' al celular registrado terminado en ' + c.phoneEnding)
                    + '. Vence en ' + c.expiresInMinutes + ' minutos. Pida al cliente que lo escriba aquí.';
            } else {
                res.message = (demo
                    ? 'Test mode: we emailed the code that would be texted to the mobile ending in ' + c.phoneEnding
                    : 'We sent a ' + c.codeLength + '-digit code by ' + (whatsapp ? 'WhatsApp' : (call ? 'phone call' : 'text message'))
                        + ' to the registered mobile ending in ' + c.phoneEnding)
                    + '. It expires in ' + c.expiresInMinutes + ' minutes. Ask the customer to type it here.';
            }
        } catch (OptimaPortalException e) {
            res.message = OptimaVerifyMobileCodeAction.errorText(e.getMessage(), l);
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Mobile code not sent: ' + e.getMessage());
            res.message = OptimaVerifyMobileCodeAction.errorText(null, l);
        }
        return res;
    }
}