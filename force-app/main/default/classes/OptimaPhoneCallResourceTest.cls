@IsTest
private class OptimaPhoneCallResourceTest {
    private static final String BASE = 'https://optima.example.com/site/services/apexrest';
    private static final String TOKEN = 'test-auth-token';

    private static Optima_Phone_Setting__c base(String transferNumber, String language) {
        return new Optima_Phone_Setting__c(
            SetupOwnerId = UserInfo.getOrganizationId(),
            Agent_Id__c = '0XxTEST',
            Public_Base_Url__c = BASE + '/',
            Twilio_Auth_Token__c = TOKEN,
            Transfer_Number__c = transferNumber,
            Language__c = language
        );
    }

    /** Saves the settings, then starts the test so the pretend Agent API callouts come after the DML. */
    private static void save(Optima_Phone_Setting__c setting) {
        insert setting;
        Test.startTest();
    }

    private static void settings(String transferNumber, String language) {
        save(base(transferNumber, language));
    }

    /** Posts the fields to the route the way Twilio does, signed with the test token. */
    private static String call(String route, Map<String, String> fields) {
        return call('/optima/phone/' + route, fields, OptimaPhoneCallResource.sign(TOKEN, BASE + '/optima/phone/' + route, fields));
    }

    private static String call(String requestUri, Map<String, String> fields, String signature) {
        RestRequest req = new RestRequest();
        req.requestURI = requestUri;
        req.httpMethod = 'POST';
        List<String> pairs = new List<String>();
        for (String name : fields.keySet()) {
            pairs.add(EncodingUtil.urlEncode(name, 'UTF-8') + '=' + EncodingUtil.urlEncode(fields.get(name), 'UTF-8'));
        }
        req.requestBody = Blob.valueOf(String.join(pairs, '&'));
        if (signature != null) {
            req.addHeader('X-Twilio-Signature', signature);
        }
        RestContext.request = req;
        RestContext.response = new RestResponse();
        OptimaPhoneCallResource.handle();
        return RestContext.response.responseBody == null ? '' : RestContext.response.responseBody.toString();
    }

    private static Map<String, String> spoke(String words) {
        return new Map<String, String>{ 'CallSid' => 'CA1', 'SpeechResult' => words, 'Confidence' => '0.9', 'msg' => 'Gather End' };
    }

    // ---------- start without the menu ----------

    @IsTest
    static void startGreetsInTheDefaultLanguageAndListens() {
        settings(null, null);
        OptimaPhoneAgentMock mock = new OptimaPhoneAgentMock('ok');
        Test.setMock(HttpCalloutMock.class, mock);

        String xml = call('start', new Map<String, String>{ 'CallSid' => 'CA1', 'From' => '+15550001111' });

        Assert.areEqual(200, RestContext.response.statusCode);
        Assert.isTrue(xml.contains('<Gather input="speech" language="es-MX"'), xml);
        Assert.isTrue(xml.contains('action="' + BASE + '/optima/phone/turn/es/s-123/1/0"'), xml);
        Assert.isTrue(xml.contains('<Say voice="Polly.Mia-Neural" language="es-MX">Hola, soy tu asistente virtual de Optima. ¿En qué te puedo ayudar hoy?</Say>'), xml);
        Assert.areEqual(1, mock.count('POST'));
    }

    @IsTest
    static void startUsesTheAssistantName() {
        Optima_Phone_Setting__c setting = base(null, 'en-US');
        setting.Assistant_Name__c = 'Olivia';
        save(setting);
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('ok'));

        String xml = call('start', new Map<String, String>{ 'CallSid' => 'CA1' });

        Assert.isTrue(xml.contains('<Say voice="Polly.Joanna-Neural" language="en-US">Hi, I&apos;m Olivia, your Optima virtual assistant. How can I help you today?</Say>'), xml);
        Assert.isTrue(xml.contains('/turn/en/s-123/1/0'), xml);
    }

    @IsTest
    static void startUsesTheSettingGreetingWhenSet() {
        Optima_Phone_Setting__c setting = base(null, null);
        setting.Greeting__c = 'Bienvenido a Optima.';
        save(setting);
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('ok'));

        Assert.isTrue(call('start', new Map<String, String>{ 'CallSid' => 'CA1' }).contains('Bienvenido a Optima.'));
    }

    @IsTest
    static void startWorksWithTheFullServicesPath() {
        settings(null, null);
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('ok'));
        Map<String, String> fields = new Map<String, String>{ 'CallSid' => 'CA1' };

        String xml = call('/services/apexrest/optima/phone/start', fields, OptimaPhoneCallResource.sign(TOKEN, BASE + '/optima/phone/start', fields));

        Assert.isTrue(xml.contains('/turn/es/s-123/1/0'), xml);
    }

    @IsTest
    static void startFailureApologisesAndHangsUp() {
        settings(null, null);
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('error'));

        String xml = call('start', new Map<String, String>{ 'CallSid' => 'CA1' });

        Assert.isTrue(xml.contains('no está disponible'), xml);
        Assert.isTrue(xml.contains('<Hangup/>'), xml);
    }

    // ---------- language menu ----------

    @IsTest
    static void menuIntroducesTheAssistantInBothLanguages() {
        Optima_Phone_Setting__c setting = base(null, 'es-MX');
        setting.Language_Menu__c = true;
        setting.Assistant_Name__c = 'Olivia';
        save(setting);
        OptimaPhoneAgentMock mock = new OptimaPhoneAgentMock('ok');
        Test.setMock(HttpCalloutMock.class, mock);

        String xml = call('start', new Map<String, String>{ 'CallSid' => 'CA1' });

        Assert.isTrue(xml.contains('<Gather input="dtmf speech" numDigits="1"'), xml);
        Assert.isTrue(xml.contains('action="' + BASE + '/optima/phone/lang"'), xml);
        Assert.isTrue(xml.contains('<Say voice="Polly.Joanna-Neural" language="en-US">Hi, I&apos;m Olivia, your Optima virtual assistant. For English, press 1 or say English.</Say>'), xml);
        Assert.isTrue(xml.contains('<Say voice="Polly.Mia-Neural" language="es-MX">Hola, soy Olivia, tu asistente virtual de Optima. Para español, marque 2 o diga español.</Say>'), xml);
        Assert.areEqual(0, mock.requests.size(), 'No conversation with Opti until a language is chosen');
    }

    @IsTest
    static void pressingOneContinuesInEnglish() {
        Optima_Phone_Setting__c setting = base(null, 'es-MX');
        setting.Language_Menu__c = true;
        save(setting);
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('ok'));

        String xml = call('lang', new Map<String, String>{ 'CallSid' => 'CA1', 'Digits' => '1' });

        Assert.isTrue(xml.contains('<Gather input="speech" language="en-US"'), xml);
        Assert.isTrue(xml.contains('<Say voice="Polly.Joanna-Neural" language="en-US">Great! How can I help you today?</Say>'), xml);
        Assert.isTrue(xml.contains('/turn/en/s-123/1/0'), xml);
    }

    @IsTest
    static void sayingEspanolContinuesInSpanish() {
        Optima_Phone_Setting__c setting = base(null, 'en-US');
        setting.Language_Menu__c = true;
        save(setting);
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('ok'));

        String xml = call('lang', new Map<String, String>{ 'CallSid' => 'CA1', 'SpeechResult' => 'Español.' });

        Assert.isTrue(xml.contains('<Say voice="Polly.Mia-Neural" language="es-MX">¡Perfecto! ¿En qué te puedo ayudar hoy?</Say>'), xml);
        Assert.isTrue(xml.contains('/turn/es/s-123/1/0'), xml);
    }

    @IsTest
    static void noChoiceUsesTheDefaultLanguage() {
        Optima_Phone_Setting__c setting = base(null, 'es-MX');
        setting.Language_Menu__c = true;
        save(setting);
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('ok'));

        Assert.isTrue(call('lang', new Map<String, String>{ 'CallSid' => 'CA1' }).contains('/turn/es/s-123/1/0'));
    }

    @IsTest
    static void perLanguageVoicesWin() {
        Optima_Phone_Setting__c setting = base(null, 'en-US');
        setting.Language_Menu__c = true;
        setting.Voice__c = 'Polly.Old-Voice';
        setting.Voice_Spanish__c = 'Polly.Lupe-Neural';
        save(setting);
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('ok'));

        String xml = call('start', new Map<String, String>{ 'CallSid' => 'CA1' });

        Assert.isTrue(xml.contains('voice="Polly.Old-Voice" language="en-US"'), 'Old single voice still used for the default language: ' + xml);
        Assert.isTrue(xml.contains('voice="Polly.Lupe-Neural" language="es-MX"'), xml);
    }

    @IsTest
    static void picksLanguageFromKeysAndWords() {
        Assert.areEqual('en', OptimaPhoneCallResource.pickLanguage('1', null));
        Assert.areEqual('es', OptimaPhoneCallResource.pickLanguage('2', null));
        Assert.areEqual('en', OptimaPhoneCallResource.pickLanguage(null, 'English please'));
        Assert.areEqual('en', OptimaPhoneCallResource.pickLanguage(null, 'Inglés'));
        Assert.areEqual('es', OptimaPhoneCallResource.pickLanguage(null, 'Espanol'));
        Assert.areEqual('es', OptimaPhoneCallResource.pickLanguage(null, 'Spanish'));
        Assert.areEqual('es', OptimaPhoneCallResource.pickLanguage(null, 'dos'));
        Assert.isNull(OptimaPhoneCallResource.pickLanguage(null, 'hello'));
        Assert.isNull(OptimaPhoneCallResource.pickLanguage('9', ''));
    }

    // ---------- turns ----------

    @IsTest
    static void turnAsksOptiAndListensAgain() {
        settings(null, 'en-US');
        OptimaPhoneAgentMock mock = new OptimaPhoneAgentMock('ok');
        Test.setMock(HttpCalloutMock.class, mock);

        String xml = call('turn/es/s-123/1/0', spoke('¿Qué préstamos tienen?'));

        Assert.isTrue(xml.contains('<Say voice="Polly.Mia-Neural" language="es-MX">Tenemos: Préstamo personal. Tarjeta de crédito.</Say>'), xml);
        Assert.isTrue(xml.contains('/optima/phone/turn/es/s-123/2/0'), xml);
        Assert.isTrue(mock.requests[0].getBody().contains('¿Qué préstamos tienen?'));
    }

    @IsTest
    static void firstTurnTellsOptiItIsAPhoneCall() {
        settings(null, 'en-US');
        OptimaPhoneAgentMock mock = new OptimaPhoneAgentMock('ok');
        Test.setMock(HttpCalloutMock.class, mock);
        Map<String, String> fields = spoke('I want to apply for a loan');
        fields.put('CallSid', 'CA0123456789abcdef0123456789abcdef');
        fields.put('From', '+919876543210');
        fields.put('Direction', 'inbound');

        call('turn/en/s-123/1/0', fields);
        call('turn/en/s-123/2/0', fields);

        Assert.isTrue(
            mock.requests[0].getBody().contains(
                '[Phone call. Call ID: CA0123456789abcdef0123456789abcdef. Caller number: +919876543210] I want to apply for a loan'
            ),
            mock.requests[0].getBody()
        );
        Assert.isFalse(mock.requests[1].getBody().contains('[Phone call'), 'Only the first message carries the note');
    }

    @IsTest
    static void dictatedEmailIsReadBackBeforeOptiGetsIt() {
        settings(null, 'en-US');
        OptimaPhoneAgentMock mock = new OptimaPhoneAgentMock('ok');
        Test.setMock(HttpCalloutMock.class, mock);

        String xml = call('turn/en/s-123/3/0', spoke('j h o n smith at the rate yop mail dot com'));
        Assert.areEqual(0, mock.requests.size(), 'Opti is not asked until the caller confirms');
        Assert.isTrue(xml.contains('I heard: j h o n s m i t h, at yopmail dot com. Is that right?'), xml);
        String pending = OptimaPhoneCallResource.encodeEmail('jhonsmith@yopmail.com');
        Assert.isTrue(xml.contains('/turn/en/s-123/3/0/' + pending), xml);

        call('turn/en/s-123/3/0/' + pending, spoke('yes that is right'));
        Assert.isTrue(mock.requests[0].getBody().contains('My email is jhonsmith@yopmail.com'), mock.requests[0].getBody());

        call('turn/en/s-123/4/0/' + pending, spoke('no'));
        Assert.isTrue(mock.requests[1].getBody().contains('did NOT confirm'), mock.requests[1].getBody());
    }

    @IsTest
    static void readBackHelpers() {
        Assert.areEqual('jhon.smith@gmail.com', OptimaPhoneCallResource.decodeEmail(OptimaPhoneCallResource.encodeEmail('jhon.smith@gmail.com')));
        Assert.isNull(OptimaPhoneCallResource.decodeEmail('%%%'));
        Assert.areEqual('Escuché: a n a guion bajo 1, arroba empresa punto com. ¿Es correcto?', OptimaPhoneCallResource.readBack('ana_1@empresa.com', 'es'));
        Assert.isTrue(OptimaPhoneCallResource.isYes('Yes, correct.'));
        Assert.isTrue(OptimaPhoneCallResource.isYes('sí'));
        Assert.isFalse(OptimaPhoneCallResource.isYes('no, that is not right'));
        Assert.isFalse(OptimaPhoneCallResource.isYes('j h o n'));
    }

    private static void groqKey() {
        insert new Optima_Copilot_Setting__c(SetupOwnerId = UserInfo.getOrganizationId(), Groq_Api_Key__c = 'test-groq-key');
    }

    @IsTest
    static void emailQuestionIsRecordedForWhisper() {
        groqKey();
        Optima_Phone_Setting__c setting = base(null, 'en-US');
        setting.Whisper_Email__c = true;
        save(setting);
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('askEmail'));

        String xml = call('turn/en/s-123/2/0', spoke('I want a loan'));

        Assert.isTrue(xml.contains('Please say your email slowly'), xml);
        Assert.isTrue(xml.contains('<Record action="' + BASE + '/optima/phone/voice/en/s-123/3"'), xml);
        Assert.isFalse(xml.contains('<Gather'), 'The email answer is recorded, not recognised by Twilio');
    }

    @IsTest
    static void withoutAGroqKeyTheEmailIsHeardByTwilio() {
        Optima_Phone_Setting__c setting = base(null, 'en-US');
        setting.Whisper_Email__c = true;
        save(setting);
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('askEmail'));

        String xml = call('turn/en/s-123/2/0', spoke('I want a loan'));

        Assert.isTrue(xml.contains('<Gather'), xml);
        Assert.isFalse(xml.contains('<Record'), xml);
    }

    @IsTest
    static void whisperSwitchedOffKeepsTwilioRecognition() {
        groqKey();
        settings(null, 'en-US');
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('askEmail'));

        String xml = call('turn/en/s-123/2/0', spoke('I want a loan'));

        Assert.isTrue(xml.contains('<Gather'), 'Trial accounts block recording, so it is off by default: ' + xml);
        Assert.isFalse(xml.contains('<Record'), xml);
    }

    @IsTest
    static void recordedEmailIsTranscribedAndReadBack() {
        groqKey();
        Optima_Phone_Setting__c setting = base(null, 'en-US');
        setting.Twilio_Account_Sid__c = 'AC123';
        save(setting);
        OptimaPhoneAgentMock mock = new OptimaPhoneAgentMock('ok');
        mock.twilio = new OptimaTwilioMock();
        Test.setMock(HttpCalloutMock.class, mock);

        String xml = call('voice/en/s-123/3', new Map<String, String>{ 'CallSid' => 'CA1', 'RecordingSid' => 'RE1', 'RecordingDuration' => '4' });

        Assert.areEqual(1, mock.groqCalls);
        Assert.areEqual(0, mock.requests.size(), 'Opti is not asked until the caller confirms the email');
        Assert.isTrue(xml.contains('I heard: j h o n s m i t h, at yopmail dot com. Is that right?'), xml);
        Assert.isTrue(xml.contains('/turn/en/s-123/3/0/' + OptimaPhoneCallResource.encodeEmail('jhonsmith@yopmail.com')), xml);
    }

    @IsTest
    static void whenWhisperFailsTheCallerIsAskedAgain() {
        groqKey();
        Optima_Phone_Setting__c setting = base(null, 'en-US');
        setting.Twilio_Account_Sid__c = 'AC123';
        save(setting);
        OptimaPhoneAgentMock mock = new OptimaPhoneAgentMock('ok');
        mock.twilio = new OptimaTwilioMock();
        mock.groqStatus = 500;
        Test.setMock(HttpCalloutMock.class, mock);

        String xml = call('voice/en/s-123/3', new Map<String, String>{ 'CallSid' => 'CA1', 'RecordingSid' => 'RE1' });

        Assert.isTrue(xml.contains('<Gather'), xml);
        Assert.isTrue(xml.contains('/turn/en/s-123/3/0"'), xml);
    }

    @IsTest
    static void spotsEmailQuestions() {
        Assert.isTrue(OptimaPhoneCallResource.asksForEmail('Please say your email slowly, for example john smith at gmail dot com.'));
        Assert.isTrue(OptimaPhoneCallResource.asksForEmail('What is your email address, John?'));
        Assert.isTrue(OptimaPhoneCallResource.asksForEmail('¿Cuál es tu correo electrónico?'));
        Assert.isFalse(OptimaPhoneCallResource.asksForEmail('We sent a 6-digit code to your email jh*@yopmail.com.'));
        Assert.isFalse(OptimaPhoneCallResource.asksForEmail('Which loan are you interested in?'));
    }

    @IsTest
    static void callerNumberDependsOnWhoStartedTheCall() {
        Assert.areEqual('+919876543210', OptimaPhoneCallResource.callerNumber(
            new Map<String, String>{ 'Direction' => 'inbound', 'From' => '+919876543210', 'To' => '+17372508034' }));
        Assert.areEqual('+919876543210', OptimaPhoneCallResource.callerNumber(
            new Map<String, String>{ 'Direction' => 'outbound-api', 'From' => '+17372508034', 'To' => '+919876543210' }));
        Assert.isNull(OptimaPhoneCallResource.callerNumber(new Map<String, String>{ 'From' => 'client:anonymous' }));
    }

    @IsTest
    static void olderTurnAddressStillWorks() {
        settings(null, null);
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('ok'));

        String xml = call('turn/s-123/1/0', spoke('hola'));

        Assert.isTrue(xml.contains('/turn/es/s-123/2/0'), xml);
    }

    @IsTest
    static void turnWorksWhenSalesforceParsedTheFields() {
        settings(null, null);
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('ok'));
        Map<String, String> fields = spoke('hola');
        RestRequest req = new RestRequest();
        req.requestURI = '/optima/phone/turn/es/s-123/1/0';
        req.httpMethod = 'POST';
        for (String name : fields.keySet()) {
            req.addParameter(name, fields.get(name));
        }
        req.addHeader('X-Twilio-Signature', OptimaPhoneCallResource.sign(TOKEN, BASE + '/optima/phone/turn/es/s-123/1/0', fields));
        RestContext.request = req;
        RestContext.response = new RestResponse();

        OptimaPhoneCallResource.handle();

        Assert.areEqual(200, RestContext.response.statusCode);
        Assert.isTrue(RestContext.response.responseBody.toString().contains('/turn/es/s-123/2/0'));
    }

    @IsTest
    static void silenceAsksAgainThenSaysGoodbye() {
        settings(null, null);
        OptimaPhoneAgentMock mock = new OptimaPhoneAgentMock('ok');
        Test.setMock(HttpCalloutMock.class, mock);

        String first = call('turn/es/s-123/1/0', spoke(''));
        Assert.isTrue(first.contains('no te escuché'), first);
        Assert.isTrue(first.contains('/turn/es/s-123/1/1'), first);

        String second = call('turn/es/s-123/1/1', spoke(''));
        Assert.isTrue(second.contains('<Hangup/>'), second);
        Assert.areEqual(1, mock.count('DELETE'));
    }

    @IsTest
    static void englishTurnUsesEnglishPhrases() {
        settings(null, null);

        String xml = call('turn/en/s-123/1/0', spoke(''));

        Assert.isTrue(xml.contains('language="en-US"'), xml);
        Assert.isTrue(xml.contains('catch that'), xml);
        Assert.isTrue(xml.contains('/turn/en/s-123/1/1'), xml);
    }

    @IsTest
    static void askingForAPersonTransfersTheCall() {
        settings('+15551234567', null);
        OptimaPhoneAgentMock mock = new OptimaPhoneAgentMock('ok');
        Test.setMock(HttpCalloutMock.class, mock);

        String xml = call('turn/en/s-123/2/0', spoke('I want to talk to an agent'));

        Assert.isTrue(xml.contains('>+15551234567</Dial>'), xml);
        Assert.isTrue(xml.contains('action="' + BASE + '/optima/phone/dialed/en"'), xml);
        Assert.isTrue(xml.contains('Connecting you with an advisor'), xml);
        Assert.areEqual(1, mock.count('DELETE'));
        Assert.areEqual(0, mock.count('POST'));
    }

    @IsTest
    static void askingForAPersonWithoutATransferNumberKeepsHelping() {
        settings(null, null);
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('ok'));

        String xml = call('turn/es/s-123/2/0', spoke('Necesito hablar con una persona'));

        Assert.isTrue(xml.contains('no hay asesores'), xml);
        Assert.isFalse(xml.contains('<Dial'), xml);
        Assert.isTrue(xml.contains('/turn/es/s-123/2/0'), xml);
    }

    @IsTest
    static void optiEscalationTransfersTheCall() {
        settings('+15551234567', null);
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('escalate'));

        Assert.isTrue(call('turn/es/s-123/1/0', spoke('tengo un problema con mi cuenta')).contains('<Dial'));
    }

    @IsTest
    static void optiErrorApologisesAndKeepsListening() {
        settings(null, null);
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('error'));

        String xml = call('turn/es/s-123/1/0', spoke('hola'));

        Assert.isTrue(xml.contains('tuve un problema'), xml);
        Assert.isTrue(xml.contains('/turn/es/s-123/2/0'), xml);
    }

    @IsTest
    static void emptyOptiAnswerAsksAgain() {
        settings(null, null);
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('empty'));

        Assert.isTrue(call('turn/es/s-123/1/0', spoke('hola')).contains('no te escuché'));
    }

    @IsTest
    static void dialedEndsTheCallInTheCallLanguage() {
        settings('+15551234567', null);

        String talked = call('dialed/en', new Map<String, String>{ 'CallSid' => 'CA1', 'DialCallStatus' => 'completed' });
        Assert.isTrue(talked.contains('Thank you for calling Optima'), talked);
        Assert.isTrue(talked.contains('<Hangup/>'), talked);

        String missed = call('dialed', new Map<String, String>{ 'CallSid' => 'CA1', 'DialCallStatus' => 'no-answer' });
        Assert.isTrue(missed.contains('no fue posible'), missed);
    }

    @IsTest
    static void brokenPathApologisesInTheCallLanguage() {
        settings(null, null);

        String xml = call('turn/en/s-123/not-a-number/0', spoke('hola'));

        Assert.isTrue(xml.contains('not available'), xml);
        Assert.isTrue(xml.contains('<Hangup/>'), xml);
    }

    // ---------- security ----------

    @IsTest
    static void rejectsRequestsNotSignedByTwilio() {
        settings(null, null);
        Map<String, String> fields = new Map<String, String>{ 'CallSid' => 'CA1' };

        call('/optima/phone/start', fields, 'wrong-signature');
        Assert.areEqual(403, RestContext.response.statusCode);

        call('/optima/phone/start', fields, null);
        Assert.areEqual(403, RestContext.response.statusCode);
    }

    @IsTest
    static void rejectsEverythingUntilTheTokenIsPasted() {
        Optima_Phone_Setting__c setting = base(null, null);
        setting.Twilio_Auth_Token__c = null;
        save(setting);

        call('start', new Map<String, String>{ 'CallSid' => 'CA1' });

        Assert.areEqual(403, RestContext.response.statusCode);
    }

    @IsTest
    static void unsignedCallsPassOnlyWhenSwitchedOn() {
        Optima_Phone_Setting__c setting = base(null, null);
        setting.Allow_Unsigned_Calls__c = true;
        save(setting);
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('ok'));

        call('/optima/phone/start', new Map<String, String>{ 'CallSid' => 'CA1' }, null);

        Assert.areEqual(200, RestContext.response.statusCode);
    }

    @IsTest
    static void signatureSortsFieldNamesLikeTwilio() {
        // Twilio sorts by exact character order, so capitals come before lower case ("msg" goes last).
        Map<String, String> fields = new Map<String, String>{ 'msg' => 'Gather End', 'Zeta' => '2', 'Apple' => '1' };
        String data = 'https://x.test/hook' + 'Apple1' + 'Zeta2' + 'msgGather End';
        String expected = EncodingUtil.base64Encode(Crypto.generateMac('hmacSHA1', Blob.valueOf(data), Blob.valueOf(TOKEN)));

        Assert.areEqual(expected, OptimaPhoneCallResource.sign(TOKEN, 'https://x.test/hook', fields));
    }

    @IsTest
    static void spotsRequestsForAPerson() {
        Assert.isTrue(OptimaPhoneCallResource.asksForPerson('Quiero hablar con un ASESOR, por favor'));
        Assert.isTrue(OptimaPhoneCallResource.asksForPerson('I want a person'));
        Assert.isFalse(OptimaPhoneCallResource.asksForPerson('Quiero un préstamo personal'));
        Assert.isFalse(OptimaPhoneCallResource.asksForPerson('¿Tienen préstamos para personas jubiladas?'));
    }

    // ---------- warm transfer ----------

    /** Warm transfer on, a staff number, and pretend Agent API + Twilio REST answers. */
    private static OptimaPhoneAgentMock warm(Integer staffCallStatus) {
        Optima_Phone_Setting__c setting = base('+919999900000', 'en-US');
        setting.Warm_Transfer__c = true;
        setting.Twilio_Account_Sid__c = 'ACtest';
        save(setting);
        OptimaPhoneAgentMock mock = new OptimaPhoneAgentMock('ok');
        mock.twilio = new OptimaTwilioMock();
        mock.twilio.placeCallStatusCode = staffCallStatus;
        Test.setMock(HttpCalloutMock.class, mock);
        return mock;
    }

    /** An incoming call where the caller asks for an agent. */
    private static Map<String, String> askedForAgent() {
        Map<String, String> fields = spoke('I want to talk to an agent');
        fields.put('CallSid', 'CA9');
        fields.put('Direction', 'inbound');
        fields.put('From', '+919999911111');
        fields.put('To', '+17372508034');
        return fields;
    }

    @IsTest
    static void warmTransferHoldsTheCallerAndCallsTheStaffPhone() {
        OptimaPhoneAgentMock mock = warm(201);

        String xml = call('turn/en/s-123/2/0', askedForAgent());

        Assert.isTrue(xml.contains('Connecting you with an advisor'), xml);
        Assert.isTrue(
            xml.contains('<Enqueue method="POST" waitUrlMethod="POST" waitUrl="' + BASE + '/optima/phone/hold/en" action="' + BASE + '/optima/phone/unqueued/en">optima-CA9</Enqueue>'),
            xml
        );
        Assert.isFalse(xml.contains('<Dial'), 'no dial inside the call: ' + xml);
        Assert.areEqual(1, mock.count('DELETE'), 'Opti steps out');
        HttpRequest staffCall = mock.twilio.placedCall();
        Assert.isNotNull(staffCall, 'Twilio is asked to call the staff phone');
        Assert.isTrue(staffCall.getEndpoint().endsWith('/Accounts/ACtest/Calls.json'), staffCall.getEndpoint());
        String body = EncodingUtil.urlDecode(staffCall.getBody(), 'UTF-8');
        Assert.isTrue(body.contains('To=+919999900000'), body);
        Assert.isTrue(body.contains('From=+17372508034'), 'the staff phone sees the Optima number: ' + body);
        Assert.isTrue(body.contains('Optima customer waiting. Connecting you now.'), body);
        Assert.isTrue(body.contains('<Dial><Queue>optima-CA9</Queue></Dial>'), body);
        Assert.isTrue(body.contains('Timeout=' + OptimaPhoneCallResource.STAFF_RING_SECONDS), body);
        Assert.isFalse(body.contains('<?xml'), body);
    }

    @IsTest
    static void warmTransferKeepsHelpingWhenTheStaffCallFails() {
        OptimaPhoneAgentMock mock = warm(400);

        String xml = call('turn/en/s-123/2/0', askedForAgent());

        Assert.isTrue(xml.contains('No advisors are available by phone right now'), xml);
        Assert.isTrue(xml.contains('action="' + BASE + '/optima/phone/turn/en/s-123/2/0"'), xml);
        Assert.isFalse(xml.contains('<Enqueue'), xml);
        Assert.areEqual(0, mock.count('DELETE'), 'Opti keeps the conversation');
    }

    @IsTest
    static void warmTransferNeedsTheCallSid() {
        OptimaPhoneAgentMock mock = warm(201);
        Map<String, String> fields = askedForAgent();
        fields.remove('CallSid');

        String xml = call('turn/es/s-123/2/0', fields);

        Assert.isTrue(xml.contains('En este momento no hay asesores disponibles'), xml);
        Assert.isNull(mock.twilio.placedCall());
    }

    @IsTest
    static void holdReassuresThenLetsTheCallerGo() {
        settings(null, 'en-US');

        String first = call('hold/en', new Map<String, String>{ 'CallSid' => 'CA9', 'QueueTime' => '0' });
        String later = call('hold/en', new Map<String, String>{ 'CallSid' => 'CA9', 'QueueTime' => '20' });
        String spanish = call('hold/es', new Map<String, String>{ 'CallSid' => 'CA9' });
        String done = call('hold/en', new Map<String, String>{ 'CallSid' => 'CA9', 'QueueTime' => String.valueOf(OptimaPhoneCallResource.HOLD_SECONDS) });

        Assert.isTrue(first.contains('Please stay on the line while I call an advisor.') && first.contains('<Pause length="8"/>'), first);
        Assert.isTrue(later.contains('Thank you for waiting. Still connecting you with an advisor.'), later);
        Assert.isTrue(spanish.contains('Por favor no cuelgues'), spanish);
        Assert.isTrue(done.contains('<Leave/>') && !done.contains('<Say'), done);
    }

    @IsTest
    static void leavingTheHoldQueueEndsTheCallPolitely() {
        settings(null, 'en-US');

        String nobody = call('unqueued/en', new Map<String, String>{ 'CallSid' => 'CA9', 'QueueResult' => 'leave' });
        String talked = call('unqueued/es', new Map<String, String>{ 'CallSid' => 'CA9', 'QueueResult' => 'bridged' });
        String gone = call('unqueued/en', new Map<String, String>{ 'CallSid' => 'CA9', 'QueueResult' => 'hangup' });

        Assert.isTrue(nobody.contains('Sorry, we could not reach an advisor') && nobody.contains('<Hangup/>'), nobody);
        Assert.isTrue(talked.contains('Gracias por llamar a Optima'), talked);
        Assert.isFalse(gone.contains('<Say'), gone);
    }

    @IsTest
    static void warmTransferHelpers() {
        Assert.areEqual('optima-CA9', OptimaPhoneCallResource.queueName(' CA9 '));
        Assert.isNull(OptimaPhoneCallResource.queueName(''));
        Assert.areEqual('+17372508034', OptimaPhoneCallResource.optimaNumber(new Map<String, String>{ 'Direction' => 'outbound-api', 'From' => '+17372508034', 'To' => '+919999911111' }));
        Assert.areEqual('+17372508034', OptimaPhoneCallResource.optimaNumber(new Map<String, String>{ 'Direction' => 'inbound', 'From' => '+919999911111', 'To' => '+17372508034' }));
        Assert.isNull(OptimaPhoneCallResource.optimaNumber(new Map<String, String>{ 'To' => 'client:browser' }));
    }

    // ---------- call log for the post-call survey ----------

    @IsTest
    static void callStepsAreLoggedWhenTheSurveyIsOn() {
        Optima_Phone_Setting__c setting = base(null, 'es-MX');
        setting.Language_Menu__c = true;
        setting.Survey_Enabled__c = true;
        save(setting);
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('ok'));
        Map<String, String> twilio = new Map<String, String>{ 'CallSid' => 'CA9', 'From' => '+15550001111', 'To' => '+17372508034', 'Direction' => 'inbound' };
        Map<String, String> pressedOne = new Map<String, String>(twilio);
        pressedOne.put('Digits', '1');

        // The language step makes the Agent API callout, so it goes first in this single test transaction.
        call('lang', pressedOne);
        call('start', twilio);
        Test.getEventBus().deliver();

        Optima_Phone_Call__c logged = [SELECT Customer_Number__c, Optima_Number__c, Language__c FROM Optima_Phone_Call__c WHERE Call_Sid__c = 'CA9'];
        Assert.areEqual('+15550001111', logged.Customer_Number__c);
        Assert.areEqual('+17372508034', logged.Optima_Number__c);
        Assert.areEqual('en', logged.Language__c);
    }

    @IsTest
    static void nothingIsLoggedWhenTheSurveyIsOff() {
        Optima_Phone_Setting__c setting = base(null, 'es-MX');
        setting.Language_Menu__c = true;
        save(setting);

        call('start', new Map<String, String>{ 'CallSid' => 'CA9', 'From' => '+15550001111', 'To' => '+17372508034', 'Direction' => 'inbound' });
        Test.getEventBus().deliver();

        Assert.areEqual(0, [SELECT COUNT() FROM Optima_Phone_Call__c]);
    }

    // ---------- callback request (Callback_Request__c) ----------

    private static Map<String, String> callerSpoke(String words) {
        Map<String, String> fields = spoke(words);
        fields.put('From', '+15550001111');
        fields.put('To', '+17372508034');
        fields.put('Direction', 'inbound');
        return fields;
    }

    private static void callbackSettings(String transferNumber) {
        Optima_Phone_Setting__c setting = base(transferNumber, 'en-US');
        setting.Callback_Request__c = true;
        setting.Callback_Email__c = 'advisor@example.com';
        save(setting);
    }

    @IsTest
    static void askingForAPersonWithCallbackOnPromisesACallbackAndEmailsTheAdvisor() {
        callbackSettings('+15551234567');
        OptimaPhoneAgentMock mock = new OptimaPhoneAgentMock('ok');
        Test.setMock(HttpCalloutMock.class, mock);

        String xml = call('turn/en/s-123/2/0', callerSpoke('I want to talk to an agent'));

        Assert.isTrue(xml.contains('call you back at this number shortly'), xml);
        Assert.isTrue(xml.contains('<Hangup/>'), xml);
        Assert.isFalse(xml.contains('<Dial'), 'callback replaces the transfer: ' + xml);
        Assert.areEqual(1, mock.count('DELETE'), 'the Opti conversation is closed');
        Test.stopTest();

        Optima_Phone_Call__c logged = [
            SELECT Customer_Number__c, Language__c, Callback_Requested_At__c, Callback_Caller_Said__c, Callback_Email_Note__c, Survey_Status__c
            FROM Optima_Phone_Call__c
            WHERE Call_Sid__c = 'CA1'
        ];
        Assert.areEqual('+15550001111', logged.Customer_Number__c);
        Assert.areEqual('en', logged.Language__c);
        Assert.isNotNull(logged.Callback_Requested_At__c);
        Assert.areEqual('I want to talk to an agent', logged.Callback_Caller_Said__c);
        Assert.areEqual('Email sent to advisor@example.com', logged.Callback_Email_Note__c);
        Assert.isNull(logged.Survey_Status__c, 'the survey is off in this test');
    }

    @IsTest
    static void optiEscalationWithCallbackOnPromisesACallback() {
        callbackSettings(null);
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('escalate'));

        String xml = call('turn/es/s-123/1/0', callerSpoke('tengo un problema con mi cuenta'));

        Assert.isTrue(xml.contains('te llamará a este número en breve'), xml);
        Assert.isTrue(xml.contains('<Hangup/>'), xml);
        Assert.isFalse(xml.contains('<Dial'), xml);
    }

    @IsTest
    static void callbackNeedsTheCallersNumber() {
        callbackSettings(null);
        OptimaPhoneAgentMock mock = new OptimaPhoneAgentMock('ok');
        Test.setMock(HttpCalloutMock.class, mock);
        Map<String, String> fields = spoke('I want to talk to an agent');
        fields.put('From', 'client:anonymous');

        String xml = call('turn/en/s-123/2/0', fields);

        Assert.isTrue(xml.contains('No advisors are available'), 'no number to call back, so Olivia keeps helping: ' + xml);
        Assert.isFalse(xml.contains('<Hangup'), xml);
        Assert.areEqual(0, mock.count('DELETE'));
    }

    @IsTest
    static void callbackWithoutAnEmailTransfersAsBefore() {
        Optima_Phone_Setting__c setting = base('+15551234567', 'en-US');
        setting.Callback_Request__c = true;
        save(setting);
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('ok'));

        String xml = call('turn/en/s-123/2/0', callerSpoke('I want to talk to an agent'));

        Assert.isTrue(xml.contains('>+15551234567</Dial>'), xml);
    }
}