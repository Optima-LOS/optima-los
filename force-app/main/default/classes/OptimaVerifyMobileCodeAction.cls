/** Agent action (Olivia): checks the code texted to the customer's mobile, or sends a new one. See OptimaStepUpService. */
public with sharing class OptimaVerifyMobileCodeAction {

    public class Request {
        @InvocableVariable(label='Mobile Verification Key' description='The mobileVerificationKey returned by Send Optima Mobile Code. Never ask the customer for it.' required=true)
        public String mobileVerificationKey;
        @InvocableVariable(label='Code' description='The code the customer typed from the text message. Leave empty when resending.')
        public String code;
        @InvocableVariable(label='Resend' description='True to send a new code instead of verifying.')
        public Boolean resend;
        @InvocableVariable(label='Language' description='en for English, es for Spanish. Use the language the customer writes in.')
        public String language;
    }

    public class Response {
        @InvocableVariable(label='Success' description='True when the mobile code is verified and the sensitive loan actions can be used.')
        public Boolean success = false;
        @InvocableVariable(label='Message' description='What to tell the customer, or what to do next.')
        public String message;
    }

    @InvocableMethod(label='Verify Optima Mobile Code' description='Checks the code the customer received by text message on their registered mobile, or sends a new one when resend is true.')
    public static List<Response> run(List<Request> requests) {
        List<Response> out = new List<Response>();
        for (Request r : requests) {
            out.add(check(r));
        }
        return out;
    }

    private static Response check(Request r) {
        String l = OptimaProductAgentService.language(r.language);
        Response res = new Response();
        try {
            if (r.resend == true) {
                OptimaStepUpService.Challenge c = OptimaStepUpService.resend(r.mobileVerificationKey);
                res.message = l == 'es'
                    ? 'Enviamos un código nuevo al celular terminado en ' + c.phoneEnding + '. Pida al cliente que lo escriba aquí.'
                    : 'We sent a new code to the mobile ending in ' + c.phoneEnding + '. Ask the customer to type it here.';
                return res;
            }
            OptimaStepUpService.Result result = OptimaStepUpService.verify(r.mobileVerificationKey, r.code);
            res.success = result.success;
            if (result.success) {
                res.message = l == 'es'
                    ? 'Celular verificado. Ya puede responder sobre el monto para cancelar, el historial de pagos y los montos vencidos durante ' + OptimaSmsService.stepUpMinutes() + ' minutos.'
                    : 'Mobile verified. You can now answer about the payoff amount, payment history and overdue amounts for ' + OptimaSmsService.stepUpMinutes() + ' minutes.';
            } else {
                res.message = errorText(result.errorCode, l)
                    + (result.attemptsRemaining != null && result.attemptsRemaining > 0
                        ? (l == 'es' ? ' Intentos restantes: ' : ' Attempts left: ') + result.attemptsRemaining + '.'
                        : '');
            }
        } catch (OptimaPortalException e) {
            res.message = errorText(e.getMessage(), l);
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Mobile code check failed: ' + e.getMessage());
            res.message = errorText(null, l);
        }
        return res;
    }

    public static String errorText(String code, String l) {
        Map<String, List<String>> text = new Map<String, List<String>>{
            OptimaStepUpService.NOT_VERIFIED => new List<String>{
                'The customer must first confirm who they are with the email code (email and DUI). Do that first.',
                'El cliente debe confirmar primero su identidad con el código por correo (correo y DUI). Haga eso primero.' },
            OptimaStepUpService.NO_MOBILE => new List<String>{
                'There is no mobile number on file for this customer, so this information cannot be shown in the chat. They can visit a branch or call (503) 2121-0606.',
                'No hay un celular registrado para este cliente, así que esta información no se puede mostrar en el chat. Puede visitar una agencia o llamar al (503) 2121-0606.' },
            OptimaStepUpService.SEND_FAILED => new List<String>{
                'The text message could not be sent right now. The customer can try again later or call (503) 2121-0606.',
                'No se pudo enviar el mensaje de texto ahora. El cliente puede intentarlo más tarde o llamar al (503) 2121-0606.' },
            OptimaStepUpService.HOURLY_LIMIT => new List<String>{
                'Too many mobile codes were requested in the last hour. The customer can try again later or call (503) 2121-0606.',
                'Se pidieron demasiados códigos al celular en la última hora. El cliente puede intentarlo más tarde o llamar al (503) 2121-0606.' },
            OptimaPortalException.INVALID_CODE => new List<String>{
                'That code is not correct. Ask the customer to check the text message and type it again.',
                'Ese código no es correcto. Pida al cliente que revise el mensaje de texto y lo escriba de nuevo.' },
            OptimaPortalException.CODE_EXPIRED => new List<String>{
                'That mobile code has expired or is no longer valid. Offer to send a new one.',
                'Ese código del celular venció o ya no es válido. Ofrezca enviar uno nuevo.' },
            OptimaPortalException.TOO_MANY_ATTEMPTS => new List<String>{
                'Too many wrong codes. Send a new mobile code to start over.',
                'Demasiados intentos. Envíe un nuevo código al celular para empezar otra vez.' },
            OptimaPortalException.RESEND_LIMIT => new List<String>{
                'No more codes can be sent for this request. Send a new mobile code later or call (503) 2121-0606.',
                'Ya no se pueden enviar más códigos para esta solicitud. Intente más tarde o llame al (503) 2121-0606.' },
            OptimaPortalException.RESEND_TOO_SOON => new List<String>{
                'Please wait a moment before asking for a new code.',
                'Espere un momento antes de pedir un nuevo código.' }
        };
        List<String> pair = code == null ? null : text.get(code);
        if (pair == null) {
            return l == 'es'
                ? 'No pude completar la verificación del celular ahora. El cliente puede llamar al (503) 2121-0606.'
                : 'I could not complete the mobile check right now. The customer can call (503) 2121-0606.';
        }
        return l == 'es' ? pair[1] : pair[0];
    }
}