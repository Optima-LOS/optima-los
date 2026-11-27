/**
 * Twilio's voice webhook for "Opti on the phone". Runs on the Optima_Poc site as the guest user.
 * Twilio posts here when a call starts and every time the caller speaks; each reply is TwiML that tells
 * Twilio what to say next and where to send the caller's next words.
 *
 *   POST /optima/phone/start                                call starts: language menu (when on) or greet + listen
 *   POST /optima/phone/lang                                 the caller picked a language: greet + listen
 *   POST /optima/phone/turn/{lang}/{sessionId}/{seq}/{miss} the caller spoke: ask Opti, read the answer, listen again
 *   POST /optima/phone/dialed/{lang}                        a transfer to a staff phone ended
 *   POST /optima/phone/hold/{lang}                          warm transfer: what the caller hears while on hold
 *   POST /optima/phone/unqueued/{lang}                      warm transfer: the caller left the hold queue
 *
 * {lang} is "en" or "es". The conversation state travels in the path (never the query string), so Twilio's
 * signature check only has to cover the URL plus the posted fields. Every request must carry a valid
 * X-Twilio-Signature. The older turn/{sessionId}/{seq}/{miss} and dialed addresses still work (default language).
 * The start and lang steps are also recorded for the post-call feedback survey (see OptimaPhoneCallLog).
 * When a caller asks for a person: with Callback_Request__c on, Olivia promises a callback and Salesforce emails
 * Callback_Email__c (nothing is dialled); otherwise the call is transferred (Warm_Transfer__c / Transfer_Number__c).
 */
@RestResource(urlMapping='/optima/phone/*')
global with sharing class OptimaPhoneCallResource {
    private static final String ROOT = '/optima/phone';
    private static final Integer MAX_MISSES = 2;
    /** Warm transfer: how long the staff phone rings, and how long the caller waits on hold before giving up. */
    @TestVisible
    private static final Integer STAFF_RING_SECONDS = 30;
    @TestVisible
    private static final Integer HOLD_SECONDS = 45;
    private static final String MENU_HINTS = 'English, Spanish, Español, Inglés, one, two, uno, dos';
    @TestVisible
    private static final Set<String> PERSON_WORDS = new Set<String>{
        'asesor', 'asesora', 'agente', 'humano', 'representante', 'operador', 'operadora', 'ejecutivo', 'ejecutiva',
        'advisor', 'agent', 'human', 'representative', 'operator'
    };
    // "persona" alone is too common ("préstamo para personas"), so only these word pairs count.
    private static final Set<String> PERSON_PAIRS = new Set<String>{ 'una persona', 'alguien real', 'a person', 'real person' };

    @HttpPost
    global static void handle() {
        RestRequest req = RestContext.request;
        RestResponse res = RestContext.response;
        Optima_Phone_Setting__c setting = Optima_Phone_Setting__c.getOrgDefaults();
        Map<String, String> params = formParams(req);
        String route = String.valueOf(req.requestURI).substringAfter(ROOT + '/').removeEnd('/');

        if (!isFromTwilio(req, route, params, setting)) {
            res.statusCode = 403;
            res.addHeader('Content-Type', 'text/plain');
            res.responseBody = Blob.valueOf('Forbidden');
            return;
        }
        String xml;
        try {
            if (route.startsWith('turn/')) {
                xml = turn(route, params, setting);
            } else if (route.startsWith('voice/')) {
                xml = voice(route, params, setting);
            } else if (route == 'lang') {
                xml = chooseLanguage(params, setting);
            } else if (route == 'dialed' || route.startsWith('dialed/')) {
                xml = dialed(route, params, setting);
            } else if (route.startsWith('hold/')) {
                xml = hold(route, params, setting);
            } else if (route.startsWith('unqueued/')) {
                xml = unqueued(route, params, setting);
            } else {
                xml = start(setting);
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Optima phone ' + route + ': ' + e.getTypeName() + ': ' + e.getMessage());
            Lang lang = new Lang(routeLanguage(route, setting), setting);
            xml = lang.twiml().say(lang.say.unavailable).hangUp().toXml();
        }
        recordCallStep(route, params, setting);
        res.statusCode = 200;
        res.addHeader('Content-Type', 'text/xml');
        res.responseBody = Blob.valueOf(xml);
    }

    // ---------- call steps ----------

    private static String start(Optima_Phone_Setting__c setting) {
        if (setting.Language_Menu__c == true) {
            Lang en = new Lang('en', setting);
            Lang es = new Lang('es', setting);
            return en.twiml()
                .choose(baseUrl(setting) + ROOT + '/lang', MENU_HINTS, new List<List<String>>{
                    new List<String>{ en.voice, en.language, en.say.menu },
                    new List<String>{ es.voice, es.language, es.say.menu }
                })
                .toXml();
        }
        Lang lang = new Lang(defaultKey(setting), setting);
        String greeting = String.isNotBlank(setting.Greeting__c) ? setting.Greeting__c : lang.say.greeting;
        return open(lang, greeting, setting);
    }

    private static String chooseLanguage(Map<String, String> params, Optima_Phone_Setting__c setting) {
        String key = pickLanguage(params.get('Digits'), params.get('SpeechResult'));
        Lang lang = new Lang(key == null ? defaultKey(setting) : key, setting);
        return open(lang, lang.say.askHow, setting);
    }

    /** Starts the conversation with the agent, then speaks the first sentence and listens. */
    private static String open(Lang lang, String firstSentence, Optima_Phone_Setting__c setting) {
        OptimaPhoneAgentClient.Reply reply = OptimaPhoneAgentClient.startSession(setting.Agent_Id__c, setting.Agent_Language__c);
        return lang.twiml().listen(firstSentence, turnUrl(setting, lang.key, reply.sessionId, 1, 0)).toXml();
    }

    private static String turn(String route, Map<String, String> params, Optima_Phone_Setting__c setting) {
        // turn/{lang}/{sessionId}/{seq}/{misses}[/{email being confirmed}], or the older turn/{sessionId}/{seq}/{misses}
        List<String> parts = route.split('/');
        Integer offset = parts.size() >= 5 ? 1 : 0;
        Lang lang = new Lang(offset == 1 ? parts[1] : defaultKey(setting), setting);
        String sessionId = parts[1 + offset];
        Integer seq = Integer.valueOf(parts[2 + offset]);
        Integer misses = Integer.valueOf(parts[3 + offset]);
        String pendingEmail = offset == 1 && parts.size() >= 6 ? decodeEmail(parts[5]) : null;
        String heard = params.get('SpeechResult') == null ? '' : params.get('SpeechResult').trim();

        if (String.isBlank(heard)) {
            if (misses + 1 >= MAX_MISSES) {
                OptimaPhoneAgentClient.endSession(sessionId);
                return lang.twiml().say(lang.say.goodbye).hangUp().toXml();
            }
            return lang.twiml().listen(lang.say.didNotHear, turnUrl(setting, lang.key, sessionId, seq, misses + 1, pendingEmail)).toXml();
        }
        return respond(lang, sessionId, seq, pendingEmail, heard, params, setting);
    }

    /**
     * voice/{lang}/{sessionId}/{seq}: the caller's email answer, recorded instead of recognised by Twilio. Whisper
     * writes it out, then it goes through the same steps as a spoken turn (email read-back first). When it can't be
     * transcribed, the caller is asked again with Twilio's own recognition, so the call never gets stuck.
     */
    private static String voice(String route, Map<String, String> params, Optima_Phone_Setting__c setting) {
        List<String> parts = route.split('/');
        Lang lang = new Lang(parts[1], setting);
        String sessionId = parts[2];
        Integer seq = Integer.valueOf(parts[3]);
        String heard = OptimaPhoneWhisper.transcribe(params.get('RecordingSid'), lang.key);
        if (String.isBlank(heard)) {
            return lang.twiml().listen(lang.say.didNotHear, turnUrl(setting, lang.key, sessionId, seq, 0)).toXml();
        }
        return respond(lang, sessionId, seq, null, heard, params, setting);
    }

    /** What happens with the caller's words: transfer, email read-back, or a turn with Opti. */
    private static String respond(
        Lang lang, String sessionId, Integer seq, String pendingEmail, String heard, Map<String, String> params, Optima_Phone_Setting__c setting
    ) {
        if (asksForPerson(heard)) {
            return transfer(lang, sessionId, seq, setting, params, heard);
        }
        // Email read-back, done here rather than by Opti so it can't be skipped: a dictated address is spelled back
        // first, and Opti only gets it once the caller has said yes.
        String heardEmail = OptimaPhoneEmailHearing.fromSpeechSafe(heard);
        if (heardEmail != null && heardEmail != pendingEmail) {
            return lang.twiml().listen(readBack(heardEmail, lang.key), turnUrl(setting, lang.key, sessionId, seq, 0, heardEmail)).toXml();
        }
        String message = heard;
        if (pendingEmail != null) {
            message = isYes(heard)
                ? (lang.key == 'es'
                    ? 'Mi correo es ' + pendingEmail + ' (lo confirmé cuando me lo leyeron).'
                    : 'My email is ' + pendingEmail + ' (I confirmed it when it was read back to me).')
                : heard + ' [The email read back to the caller was ' + pendingEmail + ' and they did NOT confirm it.]';
        }
        OptimaPhoneAgentClient.Reply reply;
        try {
            reply = OptimaPhoneAgentClient.sendMessage(sessionId, seq, (seq == 1 ? phoneNote(params) : '') + message);
        } catch (OptimaPhoneAgentClient.AgentException e) {
            System.debug(LoggingLevel.ERROR, 'Optima phone: Opti did not answer: ' + e.getMessage());
            return lang.twiml().listen(lang.say.problem, turnUrl(setting, lang.key, sessionId, seq + 1, 0)).toXml();
        }
        if (reply.escalate) {
            return transfer(lang, sessionId, seq + 1, setting, params, heard);
        }
        String answer = String.isBlank(reply.text) ? lang.say.didNotHear : reply.text;
        // Whisper_Email__c: recording is blocked on a Twilio trial account, so this is off until the account is upgraded.
        if (setting.Whisper_Email__c == true && asksForEmail(answer) && OptimaPhoneWhisper.available()) {
            // The email answer is recorded and transcribed by Whisper (see voice()).
            return lang.twiml().say(answer).record(voiceUrl(setting, lang.key, sessionId, seq + 1)).toXml();
        }
        return lang.twiml().listen(answer, turnUrl(setting, lang.key, sessionId, seq + 1, 0)).toXml();
    }

    /**
     * True when Opti is asking the caller for their email ("Please say your email…", "What is your email
     * address?"), not when it only mentions one ("We sent a code to your email").
     */
    @TestVisible
    private static Boolean asksForEmail(String text) {
        String t = text == null ? '' : text.toLowerCase();
        Boolean mentions = t.contains('email') || t.contains('e-mail') || t.contains('correo');
        Boolean aboutCode = t.contains('code') || t.contains('código') || t.contains('codigo')
            || t.contains(' sent ') || t.contains('enviamos') || t.contains('emailed');
        Boolean asks = t.contains('your email') || t.contains('email address') || t.contains('tu correo') || t.contains('su correo')
            || t.contains('correo electrónico');
        return mentions && asks && !aboutCode;
    }

    private static String voiceUrl(Optima_Phone_Setting__c setting, String langKey, String sessionId, Integer seq) {
        return baseUrl(setting) + ROOT + '/voice/' + langKey + '/' + EncodingUtil.urlEncode(sessionId, 'UTF-8') + '/' + seq;
    }

    private static String transfer(
        Lang lang, String sessionId, Integer seq, Optima_Phone_Setting__c setting, Map<String, String> params, String heard
    ) {
        if (setting.Callback_Request__c == true && String.isNotBlank(setting.Callback_Email__c)) {
            return callback(lang, sessionId, seq, setting, params, heard);
        }
        if (String.isBlank(setting.Transfer_Number__c)) {
            return lang.twiml().listen(lang.say.noAdvisor, turnUrl(setting, lang.key, sessionId, seq, 0)).toXml();
        }
        if (setting.Warm_Transfer__c == true) {
            return warmTransfer(lang, sessionId, seq, setting, params);
        }
        OptimaPhoneAgentClient.endSession(sessionId);
        return lang.twiml().say(lang.say.connecting)
            .dial(setting.Transfer_Number__c, baseUrl(setting) + ROOT + '/dialed/' + lang.key)
            .toXml();
    }

    /**
     * Callback request (Callback_Request__c on, with a Callback_Email__c): nothing is dialled, so it works on a Twilio
     * trial account. Olivia tells the caller an advisor will call them back on this number and ends the call;
     * OptimaPhoneCallLog then emails Callback_Email__c with the number and what the caller said. When the caller's
     * number is hidden, Olivia keeps helping instead of promising a callback. The Opti conversation is closed before
     * the request is recorded, so no callout follows it.
     */
    private static String callback(
        Lang lang, String sessionId, Integer seq, Optima_Phone_Setting__c setting, Map<String, String> params, String heard
    ) {
        if (callerNumber(params) == null) {
            return lang.twiml().listen(lang.say.noAdvisor, turnUrl(setting, lang.key, sessionId, seq, 0)).toXml();
        }
        OptimaPhoneAgentClient.endSession(sessionId);
        if (!OptimaPhoneCallLog.publishCallback(params, lang.key, heard)) {
            return lang.twiml().say(lang.say.noAnswer).hangUp().toXml();
        }
        return lang.twiml().say(lang.say.callback).hangUp().toXml();
    }

    /**
     * Warm transfer (Warm_Transfer__c on): the caller waits on hold in a private queue while Twilio rings the staff
     * phone as a brand-new call showing the Optima number; when staff answer they hear a short note and are joined
     * to the caller. Unlike a Dial inside the call, a new call is allowed on a Twilio trial account (it is the same
     * kind of call as the console's "Start a call"). If the staff call can't be placed, Olivia keeps helping.
     */
    private static String warmTransfer(Lang lang, String sessionId, Integer seq, Optima_Phone_Setting__c setting, Map<String, String> params) {
        String queue = queueName(params.get('CallSid'));
        String fromNumber = optimaNumber(params);
        if (fromNumber == null && String.isNotBlank(setting.Sms_From_Number__c)) {
            fromNumber = setting.Sms_From_Number__c.trim();
        }
        try {
            if (queue == null) {
                throw new OptimaTwilioClient.TwilioException('The request has no CallSid');
            }
            String staffTwiml = lang.twiml().say(lang.say.staffWhisper).joinQueue(queue).say(lang.say.staffGone).toXml().substringAfter('?>');
            OptimaTwilioClient.placeCall(setting.Twilio_Account_Sid__c, setting.Transfer_Number__c.trim(), fromNumber, staffTwiml, STAFF_RING_SECONDS);
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Optima phone: staff call not placed: ' + e.getMessage());
            return lang.twiml().listen(lang.say.noAdvisor, turnUrl(setting, lang.key, sessionId, seq, 0)).toXml();
        }
        OptimaPhoneAgentClient.endSession(sessionId);
        String base = baseUrl(setting) + ROOT;
        return lang.twiml().say(lang.say.connecting).enqueue(queue, base + '/hold/' + lang.key, base + '/unqueued/' + lang.key).toXml();
    }

    /** Warm transfer, while on hold (Twilio asks again each time the reply finishes): reassure, then give up after HOLD_SECONDS. */
    private static String hold(String route, Map<String, String> params, Optima_Phone_Setting__c setting) {
        Lang lang = new Lang(routeLanguage(route, setting), setting);
        String queueTime = params.get('QueueTime');
        Integer waited = String.isNotBlank(queueTime) && queueTime.isNumeric() ? Integer.valueOf(queueTime) : 0;
        if (waited >= HOLD_SECONDS) {
            return lang.twiml().leave().toXml();
        }
        return lang.twiml().say(waited < 5 ? lang.say.holdFirst : lang.say.holdStill).pause(8).toXml();
    }

    /** Warm transfer: the caller left the hold queue. bridged = they talked to staff; leave/error = nobody answered. */
    private static String unqueued(String route, Map<String, String> params, Optima_Phone_Setting__c setting) {
        Lang lang = new Lang(routeLanguage(route, setting), setting);
        String result = params.get('QueueResult');
        if (result == 'hangup') {
            return lang.twiml().toXml(); // the caller already hung up
        }
        Boolean talked = result == 'bridged' || result == 'bridging-in-process';
        return lang.twiml().say(talked ? lang.say.thanks : lang.say.noAnswer).hangUp().toXml();
    }

    private static String dialed(String route, Map<String, String> params, Optima_Phone_Setting__c setting) {
        Lang lang = new Lang(routeLanguage(route, setting), setting);
        Boolean talked = params.get('DialCallStatus') == 'completed';
        return lang.twiml().say(talked ? lang.say.thanks : lang.say.noAnswer).hangUp().toXml();
    }

    /** The private hold queue for one call: optima-{CallSid}. Null when Twilio sent no CallSid. */
    @TestVisible
    private static String queueName(String callSid) {
        return String.isBlank(callSid) ? null : 'optima-' + callSid.trim();
    }

    /**
     * The Optima (Twilio) number on this call: "To" when the customer called in, "From" when the call was started
     * from the Twilio console (outbound). The staff phone sees it as the caller ID on a warm transfer.
     */
    @TestVisible
    private static String optimaNumber(Map<String, String> params) {
        String direction = params.get('Direction');
        String value = direction != null && direction.startsWithIgnoreCase('outbound') ? params.get('From') : params.get('To');
        return String.isBlank(value) || !value.trim().startsWith('+') ? null : value.trim();
    }

    // ---------- helpers ----------

    /**
     * Put in front of the caller's first words so Opti knows this conversation is a phone call: it then reads the
     * email back, asks for the code by voice and passes the Call ID to the registration actions, which text the
     * application link to this call's number (see OptimaPhoneApplicationText). Empty when Twilio sent no CallSid.
     */
    @TestVisible
    private static String phoneNote(Map<String, String> params) {
        String callSid = OptimaPhoneApplicationText.cleanCallSid(params.get('CallSid'));
        if (callSid == null) {
            return '';
        }
        String caller = callerNumber(params);
        return '[Phone call. Call ID: ' + callSid + (caller == null ? '' : '. Caller number: ' + caller) + '] ';
    }

    /** The customer's number on this call: "From" when they called in, "To" when the call was started from Twilio. */
    @TestVisible
    private static String callerNumber(Map<String, String> params) {
        String direction = params.get('Direction');
        String value = direction != null && direction.startsWithIgnoreCase('outbound') ? params.get('To') : params.get('From');
        return String.isBlank(value) || !value.trim().startsWith('+') ? null : value.trim();
    }

    /**
     * Feeds the call log behind the post-call feedback survey (OptimaPhoneCallLog; only when Survey_Enabled__c
     * is on). Runs after the reply is built and never throws, so it cannot affect the call.
     */
    private static void recordCallStep(String route, Map<String, String> params, Optima_Phone_Setting__c setting) {
        if (route == 'lang') {
            String key = pickLanguage(params.get('Digits'), params.get('SpeechResult'));
            OptimaPhoneCallLog.publish(OptimaPhoneCallLog.STEP_LANGUAGE, params, key == null ? defaultKey(setting) : key);
        } else if (
            !route.startsWith('turn/') && !route.startsWith('voice/') && route != 'dialed' && !route.startsWith('dialed/') && !route.startsWith('hold/') && !route.startsWith('unqueued/')
        ) {
            OptimaPhoneCallLog.publish(OptimaPhoneCallLog.STEP_STARTED, params, defaultKey(setting));
        }
    }

    /** "en" or "es" from a key press (1 or 2) or a spoken word; null when the caller chose nothing clear. */
    @TestVisible
    private static String pickLanguage(String digits, String speech) {
        if (digits == '1') {
            return 'en';
        }
        if (digits == '2') {
            return 'es';
        }
        String said = String.isBlank(speech) ? '' : stripAccents(speech.toLowerCase());
        Set<String> words = new Set<String>(said.split('[^a-z0-9]+'));
        if (said.contains('english') || said.contains('ingles') || words.contains('one') || words.contains('uno') || words.contains('1')) {
            return 'en';
        }
        if (said.contains('espanol') || said.contains('spanish') || words.contains('two') || words.contains('dos') || words.contains('2')) {
            return 'es';
        }
        return null;
    }

    private static String stripAccents(String text) {
        return text.replace('á', 'a').replace('é', 'e').replace('í', 'i').replace('ó', 'o').replace('ú', 'u').replace('ñ', 'n');
    }

    @TestVisible
    private static Boolean asksForPerson(String heard) {
        List<String> words = heard.toLowerCase().split('[^\\p{L}]+');
        for (Integer i = 0; i < words.size(); i++) {
            if (PERSON_WORDS.contains(words[i])) {
                return true;
            }
            if (i > 0 && PERSON_PAIRS.contains(words[i - 1] + ' ' + words[i])) {
                return true;
            }
        }
        return false;
    }

    private static String defaultLanguage(Optima_Phone_Setting__c setting) {
        return String.isBlank(setting.Language__c) ? 'es-MX' : setting.Language__c;
    }

    private static String defaultKey(Optima_Phone_Setting__c setting) {
        return keyOf(defaultLanguage(setting));
    }

    private static String keyOf(String languageCode) {
        return languageCode.toLowerCase().startsWith('es') ? 'es' : 'en';
    }

    /** The language in turn/{lang}/… or dialed/{lang}; the default language otherwise. */
    private static String routeLanguage(String route, Optima_Phone_Setting__c setting) {
        List<String> parts = route.split('/');
        if (parts.size() >= 2 && (parts[1] == 'en' || parts[1] == 'es')) {
            return parts[1];
        }
        return defaultKey(setting);
    }

    private static String turnUrl(Optima_Phone_Setting__c setting, String langKey, String sessionId, Integer seq, Integer misses) {
        return turnUrl(setting, langKey, sessionId, seq, misses, null);
    }

    /** With pendingEmail: the address just read back, kept in the path until the caller answers. */
    private static String turnUrl(
        Optima_Phone_Setting__c setting, String langKey, String sessionId, Integer seq, Integer misses, String pendingEmail
    ) {
        return baseUrl(setting) + ROOT + '/turn/' + langKey + '/' + EncodingUtil.urlEncode(sessionId, 'UTF-8') + '/' + seq + '/' + misses
            + (pendingEmail == null ? '' : '/' + encodeEmail(pendingEmail));
    }

    /** URL-safe base64 without padding, so the address fits in one path segment. */
    @TestVisible
    private static String encodeEmail(String email) {
        return EncodingUtil.base64Encode(Blob.valueOf(email)).replace('+', '-').replace('/', '_').replace('=', '');
    }

    @TestVisible
    private static String decodeEmail(String segment) {
        try {
            String b64 = EncodingUtil.urlDecode(segment, 'UTF-8').replace('-', '+').replace('_', '/');
            while (Math.mod(b64.length(), 4) != 0) {
                b64 += '=';
            }
            return EncodingUtil.base64Decode(b64).toString();
        } catch (Exception e) {
            return null;
        }
    }

    /**
     * The address spoken so it can be checked: the name part letter by letter (where mishearings happen), the
     * provider as words. "jhon.smith@gmail.com" -> "j h o n dot s m i t h, at gmail dot com".
     */
    @TestVisible
    private static String readBack(String email, String langKey) {
        Boolean es = langKey == 'es';
        String localPart = email.substringBefore('@');
        List<String> letters = new List<String>();
        for (Integer i = 0; i < localPart.length(); i++) {
            String c = localPart.substring(i, i + 1);
            letters.add(c == '.' ? (es ? 'punto' : 'dot') : c == '_' ? (es ? 'guion bajo' : 'underscore') : c == '-' ? (es ? 'guion' : 'dash') : c);
        }
        String domain = email.substringAfter('@').replace('.', es ? ' punto ' : ' dot ').replace('-', es ? ' guion ' : ' dash ');
        return es
            ? 'Escuché: ' + String.join(letters, ' ') + ', arroba ' + domain + '. ¿Es correcto?'
            : 'I heard: ' + String.join(letters, ' ') + ', at ' + domain + '. Is that right?';
    }

    private static final Set<String> YES_WORDS = new Set<String>{
        'yes', 'yeah', 'yep', 'yup', 'correct', 'right', 'exactly', 'sure', 'ok', 'okay', 'perfect',
        'sí', 'si', 'correcto', 'exacto', 'claro', 'eso', 'perfecto'
    };
    private static final Set<String> NO_WORDS = new Set<String>{ 'no', 'not', 'wrong', 'incorrect', 'nope', 'incorrecto', 'mal' };

    /** True when the caller's answer is a plain yes ("yes", "that's right", "sí, correcto") with no "no" in it. */
    @TestVisible
    private static Boolean isYes(String heard) {
        Boolean yes = false;
        for (String word : heard.toLowerCase().replaceAll('[^\\p{L}\\s]', ' ').normalizeSpace().split(' ')) {
            if (NO_WORDS.contains(word)) {
                return false;
            }
            yes |= YES_WORDS.contains(word);
        }
        return yes;
    }

    /** The public address Twilio calls, up to and including /services/apexrest. */
    @TestVisible
    private static String baseUrl(Optima_Phone_Setting__c setting) {
        if (String.isNotBlank(setting.Public_Base_Url__c)) {
            return setting.Public_Base_Url__c.trim().removeEnd('/');
        }
        return String.valueOf(Site.getBaseUrl()).removeEnd('/') + '/services/apexrest';
    }

    /** Twilio posts form fields; read them from the body, or from params when Salesforce has already parsed them. */
    private static Map<String, String> formParams(RestRequest req) {
        String body = req.requestBody == null ? '' : req.requestBody.toString();
        if (String.isBlank(body)) {
            return req.params == null ? new Map<String, String>() : new Map<String, String>(req.params);
        }
        Map<String, String> params = new Map<String, String>();
        for (String pair : body.split('&')) {
            if (String.isBlank(pair)) {
                continue;
            }
            params.put(
                EncodingUtil.urlDecode(pair.substringBefore('='), 'UTF-8'),
                pair.contains('=') ? EncodingUtil.urlDecode(pair.substringAfter('='), 'UTF-8') : ''
            );
        }
        return params;
    }

    /**
     * Twilio signs every request: Base64(HMAC-SHA1(auth token, full URL + each posted field name and value,
     * sorted by name)). See https://www.twilio.com/docs/usage/security#validating-requests
     */
    private static Boolean isFromTwilio(RestRequest req, String route, Map<String, String> params, Optima_Phone_Setting__c setting) {
        if (setting.Allow_Unsigned_Calls__c == true) {
            System.debug(LoggingLevel.WARN, 'Optima phone: signature check is switched off (Allow_Unsigned_Calls__c)');
            return true;
        }
        String signature = header(req, 'X-Twilio-Signature');
        if (String.isBlank(setting.Twilio_Auth_Token__c) || String.isBlank(signature)) {
            return false;
        }
        String url = baseUrl(setting) + ROOT + '/' + route;
        return signature == sign(setting.Twilio_Auth_Token__c, url, params);
    }

    @TestVisible
    private static String sign(String authToken, String url, Map<String, String> params) {
        List<String> names = new List<String>(params.keySet());
        names.sort();
        String data = url;
        for (String name : names) {
            data += name + params.get(name);
        }
        return EncodingUtil.base64Encode(Crypto.generateMac('hmacSHA1', Blob.valueOf(data), Blob.valueOf(authToken)));
    }

    private static String header(RestRequest req, String name) {
        if (req.headers == null) {
            return null;
        }
        for (String key : req.headers.keySet()) {
            if (key.equalsIgnoreCase(name)) {
                return req.headers.get(key);
            }
        }
        return null;
    }

    /** One call language: the Twilio language code, the voice and the fixed phrases. */
    @TestVisible
    private class Lang {
        public String key;
        public String language;
        public String voice;
        public Phrases say;

        public Lang(String key, Optima_Phone_Setting__c setting) {
            this.key = key == 'en' ? 'en' : 'es';
            Boolean isDefault = this.key == OptimaPhoneCallResource.defaultKey(setting);
            this.language = isDefault ? OptimaPhoneCallResource.defaultLanguage(setting) : (this.key == 'en' ? 'en-US' : 'es-MX');
            String chosen = this.key == 'en' ? setting.Voice_English__c : setting.Voice_Spanish__c;
            if (String.isBlank(chosen) && isDefault) {
                chosen = setting.Voice__c; // the older single-voice setting
            }
            this.voice = String.isNotBlank(chosen) ? chosen : (this.key == 'en' ? 'Polly.Joanna-Neural' : 'Polly.Mia-Neural');
            this.say = new Phrases(this.key, setting.Assistant_Name__c);
        }

        public OptimaPhoneTwiml twiml() {
            return new OptimaPhoneTwiml(voice, language);
        }
    }

    /** What the caller hears when Opti isn't the one talking. */
    @TestVisible
    private class Phrases {
        public String greeting, menu, askHow, didNotHear, goodbye, problem, noAdvisor, connecting, thanks, noAnswer, unavailable;
        // callback request: an advisor will call the caller back (then the call ends)
        public String callback;
        // warm transfer: what the caller hears on hold, and what the staff member hears when they answer
        public String holdFirst, holdStill, staffWhisper, staffGone;

        public Phrases(String key, String assistantName) {
            Boolean named = String.isNotBlank(assistantName);
            String name = named ? assistantName.trim() : '';
            if (key == 'es') {
                String intro = named ? 'Hola, soy ' + name + ', tu asistente virtual de Optima.' : 'Hola, soy tu asistente virtual de Optima.';
                greeting = intro + ' ¿En qué te puedo ayudar hoy?';
                menu = intro + ' Para español, marque 2 o diga español.';
                askHow = '¡Perfecto! ¿En qué te puedo ayudar hoy?';
                didNotHear = 'Perdón, no te escuché bien. ¿Me lo repites, por favor?';
                goodbye = 'Parece que no hay nadie en la línea. Gracias por llamar a Optima. ¡Hasta pronto!';
                problem = 'Perdón, tuve un problema para responder. ¿Me repites tu pregunta?';
                noAdvisor = 'En este momento no hay asesores disponibles por teléfono, pero yo te puedo seguir ayudando. ¿Qué necesitas?';
                connecting = 'Con gusto. Te comunico con un asesor, un momento por favor.';
                callback = 'Con gusto. Ya pasé tu solicitud a un asesor y te llamará a este número en breve. Gracias por llamar a Optima. ¡Hasta pronto!';
                thanks = 'Gracias por llamar a Optima. ¡Hasta pronto!';
                noAnswer = 'Lo siento, no fue posible comunicarte con un asesor. Por favor llama más tarde. ¡Gracias!';
                unavailable = 'Lo sentimos, el asistente no está disponible en este momento. Por favor intenta más tarde.';
                holdFirst = 'Por favor no cuelgues mientras llamo a un asesor.';
                holdStill = 'Gracias por esperar. Te seguimos comunicando con un asesor.';
                staffWhisper = 'Cliente de Optima en espera. Te comunico ahora.';
                staffGone = 'El cliente ya no está en la línea. Hasta luego.';
            } else {
                String intro = named ? 'Hi, I\'m ' + name + ', your Optima virtual assistant.' : 'Hi, I\'m your Optima virtual assistant.';
                greeting = intro + ' How can I help you today?';
                menu = intro + ' For English, press 1 or say English.';
                askHow = 'Great! How can I help you today?';
                didNotHear = 'Sorry, I didn\'t catch that. Could you say it again, please?';
                goodbye = 'It seems nobody is on the line. Thank you for calling Optima. Goodbye!';
                problem = 'Sorry, I had a problem answering. Could you repeat your question?';
                noAdvisor = 'No advisors are available by phone right now, but I can keep helping you. What do you need?';
                connecting = 'Of course. Connecting you with an advisor, one moment please.';
                callback = 'Of course. I\'ve passed your request to an advisor, and they\'ll call you back at this number shortly. Thank you for calling Optima. Goodbye!';
                thanks = 'Thank you for calling Optima. Goodbye!';
                noAnswer = 'Sorry, we could not reach an advisor. Please call again later. Thank you!';
                unavailable = 'Sorry, the assistant is not available right now. Please try again later.';
                holdFirst = 'Please stay on the line while I call an advisor.';
                holdStill = 'Thank you for waiting. Still connecting you with an advisor.';
                staffWhisper = 'Optima customer waiting. Connecting you now.';
                staffGone = 'The customer is no longer on the line. Goodbye.';
            }
        }
    }
}