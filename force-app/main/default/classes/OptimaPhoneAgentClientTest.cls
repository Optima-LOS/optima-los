@IsTest
private class OptimaPhoneAgentClientTest {
    @IsTest
    static void startSessionOpensAConversationAndCleansTheWelcome() {
        OptimaPhoneAgentMock mock = new OptimaPhoneAgentMock('ok');
        Test.setMock(HttpCalloutMock.class, mock);

        OptimaPhoneAgentClient.Reply reply = OptimaPhoneAgentClient.startSession('0XxTEST', 'es');

        Assert.areEqual('s-123', reply.sessionId);
        Assert.areEqual('¡Hola! Soy Opti Más info:', reply.text);
        HttpRequest req = mock.requests[0];
        Assert.areEqual('callout:Optima_Agent_API/einstein/ai-agent/v1/agents/0XxTEST/sessions', req.getEndpoint());
        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(req.getBody());
        Assert.areEqual(true, body.get('bypassUser'));
        Assert.isTrue(String.valueOf(body.get('instanceConfig')).contains(URL.getOrgDomainUrl().toExternalForm()));
        Assert.isTrue(req.getBody().contains('$Context.EndUserLanguage'));
    }

    @IsTest
    static void startSessionWithoutLanguageSendsNoVariables() {
        OptimaPhoneAgentMock mock = new OptimaPhoneAgentMock('ok');
        Test.setMock(HttpCalloutMock.class, mock);

        OptimaPhoneAgentClient.startSession('0XxTEST', null);

        Assert.isFalse(mock.requests[0].getBody().contains('variables'));
    }

    @IsTest
    static void startSessionNeedsAnAgentId() {
        try {
            OptimaPhoneAgentClient.startSession(null, null);
            Assert.fail('Expected an AgentException');
        } catch (OptimaPhoneAgentClient.AgentException e) {
            Assert.isTrue(e.getMessage().contains('Agent_Id__c'));
        }
    }

    @IsTest
    static void sendMessageReturnsSpeakableText() {
        OptimaPhoneAgentMock mock = new OptimaPhoneAgentMock('ok');
        Test.setMock(HttpCalloutMock.class, mock);

        OptimaPhoneAgentClient.Reply reply = OptimaPhoneAgentClient.sendMessage('s-123', 3, '¿Qué préstamos tienen?');

        Assert.areEqual('Tenemos: Préstamo personal. Tarjeta de crédito.', reply.text);
        Assert.isFalse(reply.escalate);
        Assert.areEqual('callout:Optima_Agent_API/einstein/ai-agent/v1/sessions/s-123/messages', mock.requests[0].getEndpoint());
        Map<String, Object> message = (Map<String, Object>) ((Map<String, Object>) JSON.deserializeUntyped(mock.requests[0].getBody())).get('message');
        Assert.areEqual(3, message.get('sequenceId'));
        Assert.areEqual('¿Qué préstamos tienen?', message.get('text'));
    }

    @IsTest
    static void sendMessageSpotsAnEscalation() {
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('escalate'));

        OptimaPhoneAgentClient.Reply reply = OptimaPhoneAgentClient.sendMessage('s-123', 1, 'hola');

        Assert.isTrue(reply.escalate);
        Assert.areEqual('', reply.text);
    }

    @IsTest
    static void sendMessageIgnoresProgressMessages() {
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('empty'));

        Assert.areEqual('', OptimaPhoneAgentClient.sendMessage('s-123', 1, 'hola').text);
    }

    @IsTest
    static void sendMessageFailureRaisesAgentException() {
        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('error'));
        try {
            OptimaPhoneAgentClient.sendMessage('s-123', 1, 'hola');
            Assert.fail('Expected an AgentException');
        } catch (OptimaPhoneAgentClient.AgentException e) {
            Assert.isTrue(e.getMessage().contains('500'));
        }
    }

    @IsTest
    static void endSessionSendsDeleteAndNeverThrows() {
        OptimaPhoneAgentMock mock = new OptimaPhoneAgentMock('ok');
        Test.setMock(HttpCalloutMock.class, mock);
        OptimaPhoneAgentClient.endSession('s-123');
        Assert.areEqual(1, mock.count('DELETE'));
        Assert.areEqual('UserRequest', mock.requests[0].getHeader('x-session-end-reason'));

        Test.setMock(HttpCalloutMock.class, new OptimaPhoneAgentMock('error'));
        OptimaPhoneAgentClient.endSession('s-123'); // logged, not thrown
    }

    @IsTest
    static void toSpeechDropsLinksMarkdownAndLists() {
        Assert.areEqual('', OptimaPhoneAgentClient.toSpeech(null));
        Assert.areEqual('Solicita aquí.', OptimaPhoneAgentClient.toSpeech('[Solicita aquí](https://optima.com.sv/solicitar)'));
        Assert.areEqual('Pasos: Uno. Dos.', OptimaPhoneAgentClient.toSpeech('## Pasos:\n1. Uno\n2) Dos'));
        Assert.areEqual('Listo.', OptimaPhoneAgentClient.toSpeech('<b>Listo</b> ✅'));
        Assert.areEqual('Regístrate en "este enlace". ¿Algo más?',
            OptimaPhoneAgentClient.toSpeech('Regístrate en "este enlace" (https://optima.com.sv/registro). ¿Algo más?'));
        Assert.areEqual('Puedes registrarte en "este enlace" ¿Te ayudo con algo más?',
            OptimaPhoneAgentClient.toSpeech('Puedes registrarte en "este enlace" (https://optima.com.sv/registro ¿Te ayudo con algo más?'));
    }

    @IsTest
    static void toSpeechKeepsLongAnswersShort() {
        String spoken = OptimaPhoneAgentClient.toSpeech('Hola mundo. '.repeat(400));
        Assert.isTrue(spoken.length() <= 1500, 'Too long: ' + spoken.length());
        Assert.isTrue(spoken.endsWith('.'));
    }
}