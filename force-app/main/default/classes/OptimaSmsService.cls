/**
 * Sends Olivia's mobile verification code as a text message: through Twilio (SMS or WhatsApp, Twilio named
 * credential) or through 2Factor.in (channel 2Factor: Indian numbers only, 2Factor's own registered OTP message with
 * our code; the API key lives only in the TwoFactor named credential). No key or token appears in code or settings. The channel, sender number and Twilio
 * Account SID come from Optima_Sms_Setting__mdt.Default. Channel Demo sends nothing here: OptimaStepUpService then
 * emails the code instead, for testing without a phone.
 */
public without sharing class OptimaSmsService {

    public static final String CHANNEL_SMS = 'SMS';
    public static final String CHANNEL_WHATSAPP = 'WhatsApp';
    public static final String CHANNEL_DEMO = 'Demo';
    public static final String CHANNEL_TWOFACTOR = '2Factor';
    public static final String CHANNEL_VOICE = 'Voice';
    private static final Integer DEFAULT_STEP_UP_MINUTES = 10;

    public class SmsException extends Exception {}

    @TestVisible
    static Optima_Sms_Setting__mdt settingsCache;

    public static Optima_Sms_Setting__mdt settings() {
        if (settingsCache == null) {
            settingsCache = Optima_Sms_Setting__mdt.getInstance('Default');
            if (settingsCache == null) {
                settingsCache = new Optima_Sms_Setting__mdt(Channel__c = CHANNEL_DEMO);
            }
        }
        return settingsCache;
    }

    /** SMS, WhatsApp, Voice, 2Factor or Demo (anything else counts as Demo). */
    public static String channel() {
        String c = settings().Channel__c;
        if (c == CHANNEL_SMS) {
            return CHANNEL_SMS;
        }
        if (c == CHANNEL_TWOFACTOR) {
            return CHANNEL_TWOFACTOR;
        }
        if (c == CHANNEL_VOICE) {
            return CHANNEL_VOICE;
        }
        return c == CHANNEL_WHATSAPP ? CHANNEL_WHATSAPP : CHANNEL_DEMO;
    }

    public static Integer stepUpMinutes() {
        Decimal m = settings().Step_Up_Minutes__c;
        return m == null || m < 1 ? DEFAULT_STEP_UP_MINUTES : m.intValue();
    }

    /**
     * Sends a verification code: with 2Factor, the code in 2Factor's registered OTP message (or a 2Factor voice
     * call); with Voice, a Twilio phone call that reads the code; otherwise the body (which contains the code) as a
     * Twilio SMS or WhatsApp message. Throws SmsException when it cannot be sent.
     */
    public static void sendCode(String toE164, String code, String body) {
        sendCode(toE164, code, body, 'en');
    }

    public static void sendCode(String toE164, String code, String body, String language) {
        String ch = channel();
        if (ch == CHANNEL_TWOFACTOR) {
            sendTwoFactor(toE164, code);
        } else if (ch == CHANNEL_VOICE) {
            call(toE164, code, language);
        } else {
            send(toE164, body);
        }
    }

    /**
     * Twilio phone call that reads the code twice, digit by digit (Twilio text-to-speech, in English or Spanish).
     * Works for any country the Twilio account may call; a trial account can only call verified numbers, after
     * Twilio's trial announcement.
     */
    public static void call(String toE164, String code, String language) {
        Optima_Sms_Setting__mdt s = settings();
        if (String.isBlank(s.Account_Sid__c) || String.isBlank(s.From_Number__c) || String.isBlank(toE164)
            || !Pattern.matches('\\d{4,9}', code == null ? '' : code)) {
            throw new SmsException('Twilio account, caller number, recipient or code missing');
        }
        HttpRequest req = new HttpRequest();
        req.setEndpoint('callout:Twilio/2010-04-01/Accounts/' + EncodingUtil.urlEncode(s.Account_Sid__c.trim(), 'UTF-8') + '/Calls.json');
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
        req.setBody('To=' + enc(toE164) + '&From=' + enc(s.From_Number__c.trim()) + '&Twiml=' + enc(callScript(code, language)));
        req.setTimeout(20000);
        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() < 200 || res.getStatusCode() >= 300) {
            String detail = res.getBody() == null ? '' : res.getBody().left(500);
            System.debug(LoggingLevel.ERROR, 'Twilio call failed ' + res.getStatusCode() + ': ' + detail);
            throw new SmsException('Twilio returned ' + res.getStatusCode());
        }
    }

    /** TwiML that reads the code twice, digit by digit, with pauses. */
    @TestVisible
    private static String callScript(String code, String language) {
        Boolean es = language != null && language.trim().toLowerCase().startsWith('es');
        List<String> digits = new List<String>();
        for (Integer i = 0; i < code.length(); i++) {
            digits.add(code.substring(i, i + 1));
        }
        String spoken = String.join(digits, ', ');
        String lang = es ? 'es-MX' : 'en-US';
        String intro = es ? 'Hola. Le llama Optima. Su código de verificación es:' : 'Hello. This is Optima. Your verification code is:';
        String again = es ? 'Repito, su código es:' : 'Again, your code is:';
        String bye = es ? 'No comparta este código con nadie. Adiós.' : 'Do not share this code with anyone. Goodbye.';
        return '<Response>'
            + '<Pause length="1"/>'
            + '<Say voice="alice" language="' + lang + '">' + intro + ' ' + spoken + '.</Say>'
            + '<Pause length="1"/>'
            + '<Say voice="alice" language="' + lang + '">' + again + ' ' + spoken + '.</Say>'
            + '<Say voice="alice" language="' + lang + '">' + bye + '</Say>'
            + '</Response>';
    }

    /** Sends one text through Twilio. Throws SmsException when Twilio is not configured or does not accept it. */
    public static void send(String toE164, String body) {
        Optima_Sms_Setting__mdt s = settings();
        String ch = channel();
        if (ch == CHANNEL_DEMO || ch == CHANNEL_TWOFACTOR || ch == CHANNEL_VOICE) {
            throw new SmsException('Channel ' + ch + ': no Twilio text message is sent');
        }
        if (String.isBlank(s.Account_Sid__c) || String.isBlank(s.From_Number__c) || String.isBlank(toE164)) {
            throw new SmsException('Twilio account, sender number or recipient missing');
        }
        String prefix = ch == CHANNEL_WHATSAPP ? 'whatsapp:' : '';
        HttpRequest req = new HttpRequest();
        req.setEndpoint('callout:Twilio/2010-04-01/Accounts/' + EncodingUtil.urlEncode(s.Account_Sid__c.trim(), 'UTF-8') + '/Messages.json');
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
        req.setBody('To=' + enc(prefix + toE164) + '&From=' + enc(prefix + s.From_Number__c.trim()) + '&Body=' + enc(body));
        req.setTimeout(20000);
        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() < 200 || res.getStatusCode() >= 300) {
            String detail = res.getBody() == null ? '' : res.getBody().left(500);
            System.debug(LoggingLevel.ERROR, 'Twilio send failed ' + res.getStatusCode() + ': ' + detail);
            throw new SmsException('Twilio returned ' + res.getStatusCode());
        }
    }

    /** 2Factor.in OTP: GET {2Factor URL incl. API key}/SMS/{91XXXXXXXXXX}/{code}[/{template}]. Indian mobiles only. */
    private static void sendTwoFactor(String toE164, String code) {
        String digits = toE164 == null ? '' : toE164.replaceAll('\\D', '');
        if (!(digits.length() == 12 && digits.startsWith('91')) || !Pattern.matches('\\d{4,9}', code == null ? '' : code)) {
            throw new SmsException('2Factor sends codes to Indian mobile numbers only');
        }
        HttpRequest req = new HttpRequest();
        // With an approved OTP template 2Factor sends an SMS; without one it reads the code in a voice call.
        String template = settings().Two_Factor_Template__c;
        req.setEndpoint('callout:TwoFactor/SMS/' + digits + '/' + code
            + (String.isBlank(template) ? '' : '/' + EncodingUtil.urlEncode(template.trim(), 'UTF-8')));
        req.setMethod('GET');
        req.setTimeout(20000);
        HttpResponse res = new Http().send(req);
        String body = res.getBody() == null ? '' : res.getBody();
        if (res.getStatusCode() != 200 || !body.contains('"Success"')) {
            System.debug(LoggingLevel.ERROR, '2Factor send failed ' + res.getStatusCode() + ': ' + body.left(500));
            throw new SmsException('2Factor returned ' + res.getStatusCode());
        }
    }

    /**
     * A phone number in international format (+ and digits), or null. Numbers without a country code are taken as
     * El Salvador (+503) when they have 8 digits.
     */
    public static String normalizePhone(String raw) {
        if (String.isBlank(raw)) {
            return null;
        }
        String trimmed = raw.trim();
        String digits = trimmed.replaceAll('\\D', '');
        if (trimmed.startsWith('+') || trimmed.startsWith('00')) {
            digits = trimmed.startsWith('00') ? digits.substring(2) : digits;
            return digits.length() >= 8 && digits.length() <= 15 ? '+' + digits : null;
        }
        if (digits.length() == 8) {
            return '+503' + digits;
        }
        if (digits.length() == 11 && digits.startsWith('503')) {
            return '+' + digits;
        }
        return digits.length() >= 10 && digits.length() <= 15 ? '+' + digits : null;
    }

    /** Last 4 digits only, e.g. "ending in 8477". */
    public static String lastFour(String phone) {
        String digits = phone == null ? '' : phone.replaceAll('\\D', '');
        return digits.length() >= 4 ? digits.right(4) : '';
    }

    private static String enc(String value) {
        return EncodingUtil.urlEncode(value == null ? '' : value, 'UTF-8');
    }
}