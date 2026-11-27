/** Pretend Twilio REST API for tests: call status lookups and text messages. */
@IsTest
public class OptimaTwilioMock implements HttpCalloutMock {
    public String callStatus = 'completed';
    public String duration = '95';
    public Integer smsStatusCode = 201;
    public Integer placeCallStatusCode = 201;
    public Integer recordingStatusCode = 200;
    public String callFrom = '+50370123456';
    public String callTo = '+15005550006';
    public String callDirection = 'inbound';
    public List<HttpRequest> requests = new List<HttpRequest>();

    public HttpResponse respond(HttpRequest req) {
        requests.add(req);
        HttpResponse res = new HttpResponse();
        res.setHeader('Content-Type', 'application/json');
        if (req.getMethod() == 'POST' && req.getEndpoint().endsWith('/Calls.json')) {
            res.setStatusCode(placeCallStatusCode);
            res.setBody(
                placeCallStatusCode < 300
                    ? '{"sid":"CAstaff1","status":"queued"}'
                    : '{"code":21219,"message":"The number is unverified. Trial accounts cannot call unverified numbers."}'
            );
        } else if (req.getEndpoint().contains('/Recordings/')) {
            res.setStatusCode(recordingStatusCode);
            res.setHeader('Content-Type', 'audio/mpeg');
            res.setBodyAsBlob(Blob.valueOf('fake-mp3'));
        } else if (req.getEndpoint().endsWith('/Messages.json')) {
            res.setStatusCode(smsStatusCode);
            res.setBody(
                smsStatusCode < 300
                    ? '{"sid":"SM123","status":"queued"}'
                    : '{"code":21608,"message":"The number is unverified. Trial accounts cannot send messages to unverified numbers."}'
            );
        } else {
            res.setStatusCode(200);
            res.setBody(
                '{"sid":"CA1","status":"' + callStatus + '","duration":' + (duration == null ? 'null' : '"' + duration + '"')
                    + ',"from":"' + callFrom + '","to":"' + callTo + '","direction":"' + callDirection + '"}'
            );
        }
        return res;
    }

    /** The "place a new call" request (warm transfer), or null when none was made. */
    public HttpRequest placedCall() {
        for (HttpRequest req : requests) {
            if (req.getMethod() == 'POST' && req.getEndpoint().endsWith('/Calls.json')) {
                return req;
            }
        }
        return null;
    }

    /** The text-message request, or null when none was sent. */
    public HttpRequest sms() {
        for (HttpRequest req : requests) {
            if (req.getEndpoint().endsWith('/Messages.json')) {
                return req;
            }
        }
        return null;
    }
}