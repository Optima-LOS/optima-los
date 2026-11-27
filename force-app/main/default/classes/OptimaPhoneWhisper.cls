/**
 * Transcribes the caller's email answer with Groq Whisper. Twilio's built-in speech recognition handles short
 * phrases well but mangles dictated email addresses, so for that one answer the phone line records the caller
 * (TwiML <Record>), downloads the recording from Twilio and sends it to Whisper, primed with an email example.
 * Uses the same Groq key as the Slack voice clips (Optima_Copilot_Setting__c.Groq_Api_Key__c) and the Groq_API
 * remote site. Runs as the site guest user (Twilio webhook), hence without sharing for the settings.
 */
public without sharing class OptimaPhoneWhisper {
    private static final String GROQ_ENDPOINT = 'https://api.groq.com/openai/v1/audio/transcriptions';
    @TestVisible
    private static final String GROQ_MODEL = 'whisper-large-v3';
    private static final Integer GROQ_TIMEOUT_MS = 8000;

    /** True when a Groq key is set, so the email answer can be recorded and transcribed. */
    public static Boolean available() {
        return String.isNotBlank(groqKey());
    }

    /** The text of the recording, or null when there is no key, no recording or anything fails (never throws). */
    public static String transcribe(String recordingSid, String languageKey) {
        String key = groqKey();
        if (String.isBlank(key) || String.isBlank(recordingSid)) {
            return null;
        }
        try {
            Optima_Phone_Setting__c setting = Optima_Phone_Setting__c.getOrgDefaults();
            Blob audio;
            try {
                audio = OptimaTwilioClient.recording(setting.Twilio_Account_Sid__c, recordingSid);
            } catch (OptimaTwilioClient.TwilioException e) {
                // The file can take a moment to appear after the <Record> ends: one more try.
                audio = OptimaTwilioClient.recording(setting.Twilio_Account_Sid__c, recordingSid);
            }
            return whisper(key, audio, languageKey == 'es' ? 'es' : 'en');
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Optima phone Whisper: ' + e.getTypeName() + ': ' + e.getMessage());
            return null;
        }
    }

    private static String groqKey() {
        Optima_Copilot_Setting__c setting = Optima_Copilot_Setting__c.getOrgDefaults();
        return setting == null ? null : setting.Groq_Api_Key__c;
    }

    /** Words that steer Whisper towards writing an email address. */
    @TestVisible
    private static String prompt(String language) {
        return language == 'es'
            ? 'Correo electrónico dictado por teléfono, por ejemplo: juan perez arroba gmail punto com, jhonsmith@yopmail.com, j h o n arroba outlook punto com.'
            : 'Email address dictated on a phone call, for example: john smith at gmail dot com, jhonsmith@yopmail.com, j h o n at outlook dot com.';
    }

    private static String whisper(String key, Blob audio, String language) {
        String boundary = 'OptimaPhone' + String.valueOf(Math.abs(Crypto.getRandomLong()));
        String head = part(boundary, 'model', GROQ_MODEL)
            + part(boundary, 'response_format', 'json')
            + part(boundary, 'temperature', '0')
            + part(boundary, 'language', language)
            + part(boundary, 'prompt', prompt(language))
            + '--' + boundary + '\r\nContent-Disposition: form-data; name="file"; filename="answer.mp3"\r\n'
            + 'Content-Type: audio/mpeg\r\n\r\n';
        String tail = '\r\n--' + boundary + '--\r\n';
        // Apex cannot join Blobs; join them as hex.
        Blob body = EncodingUtil.convertFromHex(
            EncodingUtil.convertToHex(Blob.valueOf(head)) + EncodingUtil.convertToHex(audio) + EncodingUtil.convertToHex(Blob.valueOf(tail))
        );
        HttpRequest req = new HttpRequest();
        req.setEndpoint(GROQ_ENDPOINT);
        req.setMethod('POST');
        req.setHeader('Authorization', 'Bearer ' + key);
        req.setHeader('Content-Type', 'multipart/form-data; boundary=' + boundary);
        req.setBodyAsBlob(body);
        req.setTimeout(GROQ_TIMEOUT_MS);
        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() != 200) {
            System.debug(LoggingLevel.ERROR, 'Optima phone Whisper: Groq ' + res.getStatusCode() + ' ' + res.getBody().abbreviate(300));
            return null;
        }
        String text = (String) ((Map<String, Object>) JSON.deserializeUntyped(res.getBody())).get('text');
        System.debug(LoggingLevel.INFO, 'Optima phone Whisper heard: ' + text);
        return String.isBlank(text) ? null : text.normalizeSpace();
    }

    private static String part(String boundary, String name, String value) {
        return '--' + boundary + '\r\nContent-Disposition: form-data; name="' + name + '"\r\n\r\n' + value + '\r\n';
    }
}
