/**
 * Small client for the Twilio REST calls Optima needs: read a call, place a call, send a text.
 * callout:Optima_Twilio_API points at https://api.twilio.com and signs in with Basic auth built by the
 * Optima_Twilio_Credential external credential (AccountSid + AuthToken in its principal), so no secret sits here.
 */
public with sharing class OptimaTwilioClient {
    private static final String BASE = 'callout:Optima_Twilio_API/2010-04-01/Accounts/';
    /**
     * Basic auth, filled in by Salesforce at send time from the Optima_Twilio_Credential principal (AccountSid, AuthToken).
     * Needs "Allow Formulas in HTTP Header" on the Optima_Twilio_API named credential. (The external credential's own
     * custom header was not sent on callouts in this org, so the header is set here.)
     */
    @TestVisible
    private static final String AUTH_HEADER =
        '{!\'Basic \' & BASE64ENCODE(BLOB($Credential.Optima_Twilio_Credential.AccountSid & \':\' & $Credential.Optima_Twilio_Credential.AuthToken))}';
    private static final Integer TIMEOUT_MS = 20000;
    /** Twilio call statuses that mean the call is over. */
    private static final Set<String> FINISHED = new Set<String>{ 'completed', 'busy', 'failed', 'no-answer', 'canceled' };

    public class TwilioException extends Exception {
    }

    public class CallInfo {
        public String status;
        public Integer durationSeconds = 0;
        public String fromNumber;
        public String toNumber;
        /** inbound, outbound-api or outbound-dial */
        public String direction;

        public Boolean finished() {
            return FINISHED.contains(status);
        }

        /** The customer's side of the call: From when they called in, To when Optima started the call. */
        public String customerNumber() {
            return direction != null && direction.startsWithIgnoreCase('outbound') ? toNumber : fromNumber;
        }

        /** The Optima (Twilio) side of the call. */
        public String optimaNumber() {
            return direction != null && direction.startsWithIgnoreCase('outbound') ? fromNumber : toNumber;
        }
    }

    /** GET /Accounts/{sid}/Calls/{callSid}.json */
    public static CallInfo getCall(String accountSid, String callSid) {
        Map<String, Object> body = send('GET', accountPath(accountSid) + '/Calls/' + EncodingUtil.urlEncode(callSid, 'UTF-8') + '.json', null);
        CallInfo info = new CallInfo();
        info.status = body.get('status') == null ? null : String.valueOf(body.get('status'));
        String duration = body.get('duration') == null ? '' : String.valueOf(body.get('duration'));
        info.durationSeconds = duration.isNumeric() ? Integer.valueOf(duration) : 0;
        info.fromNumber = body.get('from') == null ? null : String.valueOf(body.get('from'));
        info.toNumber = body.get('to') == null ? null : String.valueOf(body.get('to'));
        info.direction = body.get('direction') == null ? null : String.valueOf(body.get('direction'));
        return info;
    }

    /**
     * POST /Accounts/{sid}/Calls.json: rings toNumber from fromNumber for up to ringSeconds and runs twiml when it is
     * answered (the same kind of call as the console's "Start a call"). Returns the new call's id (CA...).
     */
    public static String placeCall(String accountSid, String toNumber, String fromNumber, String twiml, Integer ringSeconds) {
        if (String.isBlank(toNumber) || String.isBlank(fromNumber)) {
            throw new TwilioException('A call needs both a To and a From number');
        }
        String form = 'To=' + encode(toNumber) + '&From=' + encode(fromNumber) + '&Twiml=' + encode(twiml) + '&Timeout=' + ringSeconds;
        Map<String, Object> body = send('POST', accountPath(accountSid) + '/Calls.json', form);
        return body.get('sid') == null ? null : String.valueOf(body.get('sid'));
    }

    /** POST /Accounts/{sid}/Messages.json. Returns Twilio's message id (SM...). */
    public static String sendSms(String accountSid, String toNumber, String fromNumber, String text) {
        if (String.isBlank(toNumber) || String.isBlank(fromNumber)) {
            throw new TwilioException('A text message needs both a To and a From number');
        }
        String form = 'To=' + encode(toNumber) + '&From=' + encode(fromNumber) + '&Body=' + encode(text);
        Map<String, Object> body = send('POST', accountPath(accountSid) + '/Messages.json', form);
        return body.get('sid') == null ? null : String.valueOf(body.get('sid'));
    }

    /** GET /Accounts/{sid}/Recordings/{recordingSid}.mp3: the audio of a <Record> on a call. */
    public static Blob recording(String accountSid, String recordingSid) {
        HttpRequest req = new HttpRequest();
        req.setMethod('GET');
        req.setEndpoint(accountPath(accountSid) + '/Recordings/' + EncodingUtil.urlEncode(recordingSid.trim(), 'UTF-8') + '.mp3');
        req.setTimeout(TIMEOUT_MS);
        req.setHeader('Authorization', AUTH_HEADER);
        HttpResponse res;
        try {
            res = new Http().send(req);
        } catch (Exception e) {
            throw new TwilioException('Twilio recording download failed: ' + e.getMessage(), e);
        }
        if (res.getStatusCode() != 200) {
            throw new TwilioException('Twilio recording ' + res.getStatusCode());
        }
        return res.getBodyAsBlob();
    }

    private static String accountPath(String accountSid) {
        if (String.isBlank(accountSid)) {
            throw new TwilioException('Twilio_Account_Sid__c is not set in Optima Phone Setting');
        }
        return BASE + EncodingUtil.urlEncode(accountSid.trim(), 'UTF-8');
    }

    private static String encode(String value) {
        return EncodingUtil.urlEncode(value == null ? '' : value.trim(), 'UTF-8');
    }

    private static Map<String, Object> send(String method, String endpoint, String form) {
        HttpRequest req = new HttpRequest();
        req.setMethod(method);
        req.setEndpoint(endpoint);
        req.setTimeout(TIMEOUT_MS);
        req.setHeader('Accept', 'application/json');
        req.setHeader('Authorization', AUTH_HEADER);
        if (form != null) {
            req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
            req.setBody(form);
        }
        HttpResponse res;
        try {
            res = new Http().send(req);
        } catch (Exception e) {
            throw new TwilioException('Twilio request failed: ' + e.getMessage(), e);
        }
        Map<String, Object> body = parse(res.getBody());
        if (res.getStatusCode() < 200 || res.getStatusCode() >= 300) {
            Object message = body.get('message');
            throw new TwilioException(
                'Twilio ' + res.getStatusCode() + ': ' + (message == null ? String.valueOf(res.getBody()).abbreviate(200) : String.valueOf(message))
            );
        }
        return body;
    }

    private static Map<String, Object> parse(String text) {
        try {
            Object parsed = String.isBlank(text) ? null : JSON.deserializeUntyped(text);
            return parsed instanceof Map<String, Object> ? (Map<String, Object>) parsed : new Map<String, Object>();
        } catch (Exception e) {
            return new Map<String, Object>();
        }
    }
}