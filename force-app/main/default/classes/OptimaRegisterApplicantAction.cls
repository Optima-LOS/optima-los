/**
 * Agent action (Opti), step 1 of registering from the chat: validates the customer's details and
 * emails a verification code, exactly like the website. Nothing is created until the code is
 * verified with OptimaVerifyRegistrationAction. The agent must collect consent and get an explicit
 * confirmation before calling this action.
 */
public with sharing class OptimaRegisterApplicantAction {

    public static final String SITE_URL = 'https://ksquaresolutionsllc-a.my.site.com/OptimaPoC';
    public static final String APPLICATION_PATH = '/applicationform';
    public static final String EXISTING_CUSTOMER_PATH = '/existingcustomer';

    // Failures the chat cannot recover from: the message also offers the website registration.
    private static final Set<String> DEAD_ENDS = new Set<String>{
        OptimaPortalException.OTP_SEND_FAILED, OptimaPortalException.TOO_MANY_ATTEMPTS,
        OptimaPortalException.RESEND_LIMIT, OptimaPortalException.INVALID_LINK, OptimaPortalException.INVALID_PRODUCT
    };

    public class Request {
        @InvocableVariable(label='Product Name' description='Optima product the customer wants, in English or Spanish.' required=true)
        public String productName;
        @InvocableVariable(label='First Name' required=true)
        public String firstName;
        @InvocableVariable(label='Last Name' required=true)
        public String lastName;
        @InvocableVariable(label='Email' required=true)
        public String email;
        @InvocableVariable(label='Mobile Phone' description='Salvadoran phone number: 8 digits starting with 2, 6 or 7, with or without +503.' required=true)
        public String mobilePhone;
        @InvocableVariable(label='Privacy Consent' description='True only if the customer explicitly agreed to the data processing consent.' required=true)
        public Boolean privacyConsent;
        @InvocableVariable(label='Language' description='en for English, es for Spanish.')
        public String language;
    }

    public class Response {
        @InvocableVariable(label='Code Sent')
        public Boolean codeSent;
        @InvocableVariable(label='Verification Key' description='Internal key for the verify step. Never show it to the customer.')
        public String verificationKey;
        @InvocableVariable(label='Message' description='What to tell the customer.')
        public String message;
    }

    @InvocableMethod(label='Send Optima Registration Code' description='Validates the customer details and emails them a verification code. Call only after the customer confirmed their details and agreed to the consent.')
    public static List<Response> run(List<Request> requests) {
        List<Response> out = new List<Response>();
        for (Request r : requests) {
            out.add(start(r));
        }
        return out;
    }

    private static Response start(Request r) {
        String l = OptimaProductAgentService.language(r.language);
        Response res = new Response();
        res.codeSent = false;
        Product2 product = OptimaProductAgentService.find(r.productName);
        if (product == null) {
            res.message = l == 'es'
                ? 'No encontré ese producto. Pide al cliente que elija uno de los productos de Optima.'
                : 'I could not find that product. Ask the customer to choose one of Optima\'s products.';
            return res;
        }
        Savepoint sp = Database.setSavepoint();
        try {
            String payload = JSON.serialize(new Map<String, Object>{
                'productCode' => product.ProductCode,
                'firstName' => r.firstName,
                'lastName' => r.lastName,
                'email' => r.email,
                'mobilePhone' => r.mobilePhone,
                'privacyConsent' => r.privacyConsent == true,
                'language' => l,
                'siteUrl' => SITE_URL,
                'applicationPath' => APPLICATION_PATH
            });
            OptimaPortalModels.OtpChallenge challenge = OptimaOtpService.startRegistration(payload);
            if (challenge.otpRequired != true) {
                // Email verification is switched off in the portal settings: the application already exists.
                res.message = createdText(challenge.registration, l);
                return res;
            }
            res.codeSent = true;
            res.verificationKey = challenge.verificationKey;
            res.message = l == 'es'
                ? 'Enviamos un código de ' + challenge.codeLength + ' dígitos a ' + challenge.maskedEmail
                    + '. Pide al cliente que escriba el código aquí para crear su solicitud.'
                : 'We sent a ' + challenge.codeLength + '-digit code to ' + challenge.maskedEmail
                    + '. Ask the customer to type the code here to create their application.';
        } catch (OptimaPortalException e) {
            Database.rollback(sp);
            res.message = errorText(e.getMessage(), l);
        } catch (Exception e) {
            Database.rollback(sp);
            res.message = errorText(null, l);
        }
        return res;
    }

    /** Success text shared by both steps: application number, continue link and resume link. */
    public static String createdText(OptimaPortalModels.RegistrationResult result, String l) {
        String link = OptimaTokenService.buildApplicationUrl(result.accessToken, l, SITE_URL, APPLICATION_PATH);
        if (l == 'es') {
            return 'Solicitud creada. Número de solicitud: ' + result.applicationNumber + '. '
                + (result.emailSent == true ? 'Enviamos un correo a ' + result.maskedEmail + ' con el número y el enlace. ' : '')
                + 'Continúa tu solicitud aquí: ' + link
                + ' (allí completarás tus datos personales, el monto y el plazo, y subirás tus documentos). '
                + 'Si cierras la página, puedes retomarla en ' + SITE_URL + '/resumeapplication';
        }
        return 'Application created. Application number: ' + result.applicationNumber + '. '
            + (result.emailSent == true ? 'We emailed ' + result.maskedEmail + ' with the number and the link. ' : '')
            + 'Continue your application here: ' + link
            + ' (you will complete your personal details, amount and term, and upload your documents). '
            + 'If you close the page you can pick it up again at ' + SITE_URL + '/resumeapplication';
    }

    public static String errorText(String code, String l) {
        Map<String, List<String>> text = new Map<String, List<String>>{
            OptimaPortalException.INVALID_EMAIL => new List<String>{ 'That email address is not valid. Ask for it again.', 'Ese correo no es válido. Pídelo de nuevo.' },
            OptimaPortalException.INVALID_PHONE => new List<String>{ 'That phone number is not valid: it must be a Salvadoran number with 8 digits starting with 2, 6 or 7. Ask for it again.', 'Ese teléfono no es válido: debe ser un número de El Salvador de 8 dígitos que empiece con 2, 6 o 7. Pídelo de nuevo.' },
            OptimaPortalException.CONSENT_REQUIRED => new List<String>{ 'The customer must agree to the data processing consent before registering.', 'El cliente debe aceptar el consentimiento de tratamiento de datos antes de registrarse.' },
            OptimaPortalException.REQUIRED_FIELDS => new List<String>{ 'Some details are missing: product, first name, last name, email and phone are all required.', 'Faltan datos: producto, nombre, apellido, correo y teléfono son obligatorios.' },
            OptimaPortalException.INVALID_PRODUCT => new List<String>{ 'That product is not available for online applications.', 'Ese producto no está disponible para solicitud en línea.' },
            OptimaPortalException.OTP_SEND_FAILED => new List<String>{ 'We could not send the verification code right now. Please try again later.', 'No pudimos enviar el código de verificación en este momento. Inténtalo más tarde.' },
            OptimaPortalException.INVALID_CODE => new List<String>{ 'That code is not correct.', 'Ese código no es correcto.' },
            OptimaPortalException.CODE_EXPIRED => new List<String>{ 'That code has expired. Offer to send a new one.', 'Ese código venció. Ofrece enviar uno nuevo.' },
            OptimaPortalException.TOO_MANY_ATTEMPTS => new List<String>{ 'Too many wrong codes. Start the registration again.', 'Demasiados intentos. Inicia el registro de nuevo.' },
            OptimaPortalException.RESEND_LIMIT => new List<String>{ 'No more codes can be sent. Start the registration again.', 'Ya no se pueden enviar más códigos. Inicia el registro de nuevo.' },
            OptimaPortalException.RESEND_TOO_SOON => new List<String>{ 'Please wait a moment before asking for a new code.', 'Espera un momento antes de pedir un nuevo código.' },
            OptimaPortalException.INVALID_LINK => new List<String>{ 'This verification is no longer valid. Start the registration again.', 'Esta verificación ya no es válida. Inicia el registro de nuevo.' },
            OptimaPortalException.EXISTING_CUSTOMER => new List<String>{
                'This email already belongs to an Optima customer. They can apply as an existing customer with their email and ID number here: ' + SITE_URL + EXISTING_CUSTOMER_PATH,
                'Este correo ya pertenece a un cliente de Optima. Puede solicitar como cliente existente con su correo y número de documento aquí: ' + SITE_URL + EXISTING_CUSTOMER_PATH
            }
        };
        List<String> pair = code == null ? null : text.get(code);
        if (pair == null) {
            return l == 'es'
                ? 'No pude completar el registro. También puedes registrarte aquí: ' + SITE_URL + '/registration'
                : 'I could not complete the registration. You can also register here: ' + SITE_URL + '/registration';
        }
        String message = l == 'es' ? pair[1] : pair[0];
        // When the chat cannot finish, always offer the website registration as well.
        if (DEAD_ENDS.contains(code)) {
            message += l == 'es'
                ? ' También puedes registrarte aquí: ' + SITE_URL + '/registration'
                : ' You can also register here: ' + SITE_URL + '/registration';
        }
        return message;
    }
}