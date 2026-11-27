/**
 * Talks to Opti through the Agent API. One Agent API session = one phone call.
 * callout:Optima_Agent_API points at https://api.salesforce.com and signs in with the External Client App's
 * client credentials (Optima_Agent_API_Credential), so no key sits in this code.
 */
public with sharing class OptimaPhoneAgentClient {
    @TestVisible
    private static final String BASE = 'callout:Optima_Agent_API/einstein/ai-agent/v1';
    // Twilio waits at most 15 seconds for each reply, so Opti gets 12 of them.
    private static final Integer TIMEOUT_MS = 12000;
    private static final Integer MAX_SPOKEN_CHARS = 1500;
    // Agent API message types that carry words for the caller.
    private static final Set<String> SPOKEN_TYPES = new Set<String>{ 'Inform', 'Inquire', 'Confirm', 'Failure' };

    public class AgentException extends Exception {
    }

    public class Reply {
        public String sessionId;
        /** What Opti said, cleaned up so it sounds natural when read aloud. */
        public String text = '';
        /** True when Opti hands the conversation over to a person. */
        public Boolean escalate = false;
    }

    /** Opens a conversation with the agent. The reply carries Opti's welcome message. */
    public static Reply startSession(String agentId, String agentLanguage) {
        if (String.isBlank(agentId)) {
            throw new AgentException('Agent_Id__c is not set in Optima Phone Setting');
        }
        Map<String, Object> body = new Map<String, Object>{
            'externalSessionKey' => UUID.randomUUID().toString(),
            'instanceConfig' => new Map<String, Object>{ 'endpoint' => URL.getOrgDomainUrl().toExternalForm() },
            'streamingCapabilities' => new Map<String, Object>{ 'chunkTypes' => new List<String>{ 'Text' } },
            'bypassUser' => true
        };
        if (String.isNotBlank(agentLanguage)) {
            body.put('variables', new List<Object>{
                new Map<String, Object>{ 'name' => '$Context.EndUserLanguage', 'type' => 'Text', 'value' => agentLanguage }
            });
        }
        Map<String, Object> response = send('POST', BASE + '/agents/' + agentId + '/sessions', JSON.serialize(body));
        Reply reply = read(response);
        reply.sessionId = (String) response.get('sessionId');
        if (String.isBlank(reply.sessionId)) {
            throw new AgentException('The Agent API reply had no sessionId');
        }
        return reply;
    }

    /** Sends what the caller said. sequenceId must go up by one for every message in the session. */
    public static Reply sendMessage(String sessionId, Integer sequenceId, String text) {
        Map<String, Object> body = new Map<String, Object>{
            'message' => new Map<String, Object>{ 'sequenceId' => sequenceId, 'type' => 'Text', 'text' => text },
            'variables' => new List<Object>()
        };
        Reply reply = read(send('POST', BASE + '/sessions/' + sessionId + '/messages', JSON.serialize(body)));
        reply.sessionId = sessionId;
        return reply;
    }

    /** Closes the conversation. Failures are only logged: the call is ending anyway. */
    public static void endSession(String sessionId) {
        try {
            HttpRequest req = request('DELETE', BASE + '/sessions/' + sessionId);
            req.setHeader('x-session-end-reason', 'UserRequest');
            HttpResponse res = new Http().send(req);
            if (res.getStatusCode() >= 300) {
                System.debug(LoggingLevel.WARN, 'Agent API end session: ' + res.getStatusCode() + ' ' + res.getBody().abbreviate(300));
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Agent API end session failed: ' + e.getMessage());
        }
    }

    /**
     * Turns a chat answer into something that sounds natural on the phone: drops links, markdown,
     * bullets and emojis, ends each line as a sentence, and keeps it short enough to listen to.
     */
    public static String toSpeech(String text) {
        if (String.isBlank(text)) {
            return '';
        }
        String s = text.replaceAll('\\[([^\\]]+)\\]\\([^)]*\\)', '$1'); // [label](url) -> label
        s = s.replaceAll('(?i)\\b(https?://|www\\.)[^\\s)\\]]+', '');
        s = s.replaceAll('\\(\\s*\\)|\\[\\s*\\]', ''); // brackets left empty once a link is gone
        s = s.replaceAll('\\((?=\\s|$)', ''); // an opening bracket whose link was removed
        s = s.replaceAll('<[^>]+>', ' ');
        s = s.replaceAll('[\\p{So}\\p{Sk}\\p{Cs}\\uFE0F\\u200D]', '');
        s = s.replace('**', '').replace('__', '').replace('`', '');
        List<String> sentences = new List<String>();
        for (String line : s.split('\\r?\\n')) {
            String clean = line.replaceAll('^\\s*(#+|>|[-*\\u2022\\u00B7]|\\d+[.)])\\s*', '').normalizeSpace();
            if (String.isBlank(clean)) {
                continue;
            }
            if (!clean.right(1).containsAny('.!?:;,')) {
                clean += '.';
            }
            sentences.add(clean);
        }
        s = String.join(sentences, ' ').normalizeSpace().replaceAll('\\s+([.,;:!?])', '$1');
        if (s.length() > MAX_SPOKEN_CHARS) {
            String cut = s.left(MAX_SPOKEN_CHARS);
            Integer lastStop = Math.max(cut.lastIndexOf('. '), Math.max(cut.lastIndexOf('? '), cut.lastIndexOf('! ')));
            s = lastStop > 0 ? cut.left(lastStop + 1) : cut;
        }
        return s;
    }

    private static Reply read(Map<String, Object> response) {
        Reply reply = new Reply();
        List<String> parts = new List<String>();
        Object messages = response.get('messages');
        if (messages instanceof List<Object>) {
            for (Object item : (List<Object>) messages) {
                if (!(item instanceof Map<String, Object>)) {
                    continue;
                }
                Map<String, Object> message = (Map<String, Object>) item;
                String type = String.valueOf(message.get('type'));
                if (type == 'Escalation') {
                    reply.escalate = true;
                }
                Object words = message.get('message');
                if (SPOKEN_TYPES.contains(type) && words instanceof String && String.isNotBlank((String) words)) {
                    parts.add((String) words);
                }
            }
        }
        reply.text = toSpeech(String.join(parts, '\n'));
        return reply;
    }

    private static Map<String, Object> send(String method, String endpoint, String body) {
        HttpRequest req = request(method, endpoint);
        req.setBody(body);
        HttpResponse res;
        try {
            res = new Http().send(req);
        } catch (Exception e) {
            throw new AgentException('Agent API call failed: ' + e.getMessage(), e);
        }
        if (res.getStatusCode() < 200 || res.getStatusCode() >= 300) {
            throw new AgentException('Agent API ' + res.getStatusCode() + ': ' + String.valueOf(res.getBody()).abbreviate(300));
        }
        if (String.isBlank(res.getBody())) {
            return new Map<String, Object>();
        }
        return (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
    }

    private static HttpRequest request(String method, String endpoint) {
        HttpRequest req = new HttpRequest();
        req.setMethod(method);
        req.setEndpoint(endpoint);
        req.setHeader('Content-Type', 'application/json');
        req.setHeader('Accept', 'application/json');
        req.setTimeout(TIMEOUT_MS);
        return req;
    }
}