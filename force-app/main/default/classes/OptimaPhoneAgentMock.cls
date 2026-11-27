/**
 * Pretend Agent API for the phone tests. mode: ok | escalate | empty | error | askEmail.
 * Also answers Groq Whisper (groqText / groqStatus) and, when twilio is set, Twilio REST calls.
 */
@IsTest
public class OptimaPhoneAgentMock implements HttpCalloutMock {
    public String mode = 'ok';
    public List<HttpRequest> requests = new List<HttpRequest>();
    /** Set it to also answer Twilio REST calls (warm transfer); those are not counted in requests. */
    public OptimaTwilioMock twilio;
    /** What pretend Groq Whisper hears, and its HTTP status. */
    public String groqText = 'j h o n smith at yop mail dot com';
    public Integer groqStatus = 200;
    public Integer groqCalls = 0;

    public OptimaPhoneAgentMock(String mode) {
        this.mode = mode;
    }

    public HttpResponse respond(HttpRequest req) {
        if (twilio != null && req.getEndpoint().startsWith('callout:Optima_Twilio_API')) {
            return twilio.respond(req);
        }
        if (req.getEndpoint().startsWith('https://api.groq.com')) {
            groqCalls++;
            HttpResponse groq = new HttpResponse();
            groq.setStatusCode(groqStatus);
            groq.setBody(groqStatus == 200 ? JSON.serialize(new Map<String, Object>{ 'text' => groqText }) : '{"error":"bad"}');
            return groq;
        }
        requests.add(req);
        HttpResponse res = new HttpResponse();
        res.setHeader('Content-Type', 'application/json');
        if (mode == 'error') {
            res.setStatusCode(500);
            res.setBody('{"message":"Something went wrong"}');
        } else if (req.getMethod() == 'DELETE') {
            res.setStatusCode(204);
            res.setBody('');
        } else if (req.getEndpoint().contains('/agents/')) {
            res.setStatusCode(200);
            res.setBody('{"sessionId":"s-123","messages":[{"type":"Inform","message":"¡Hola! Soy **Opti** 😊 Más info: https://optima.com.sv"}]}');
        } else if (mode == 'askEmail') {
            res.setStatusCode(200);
            res.setBody('{"messages":[{"type":"Inform","message":"Please say your email slowly, for example john smith at gmail dot com."}]}');
        } else if (mode == 'escalate') {
            res.setStatusCode(200);
            res.setBody('{"messages":[{"type":"Escalation","message":""}]}');
        } else if (mode == 'empty') {
            res.setStatusCode(200);
            res.setBody('{"messages":[{"type":"ProgressIndicator","message":"Working on it"}]}');
        } else {
            res.setStatusCode(200);
            res.setBody('{"messages":[{"type":"Inform","message":"Tenemos:\\n- **Préstamo personal**\\n- Tarjeta de crédito"}]}');
        }
        return res;
    }

    public Integer count(String method) {
        Integer n = 0;
        for (HttpRequest req : requests) {
            if (req.getMethod() == method) {
                n++;
            }
        }
        return n;
    }
}