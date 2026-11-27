@IsTest
private class OptimaSlackEventsResourceTest {

    private static final String SECRET = 'test-signing-secret';

    private static void call(String body, String signature, Long timestamp) {
        RestRequest req = new RestRequest();
        req.requestURI = '/services/apexrest/slack/events';
        req.httpMethod = 'POST';
        req.requestBody = Blob.valueOf(body);
        req.headers.put('X-Slack-Request-Timestamp', String.valueOf(timestamp));
        req.headers.put('X-Slack-Signature', signature);
        RestContext.request = req;
        RestContext.response = new RestResponse();
        OptimaSlackEventsResource.receive();
    }

    private static void signedCall(String body) {
        Long now = Datetime.now().getTime() / 1000;
        call(body, OptimaSlackEventsResource.sign(SECRET, String.valueOf(now), body), now);
    }

    @TestSetup
    static void setup() {
        insert new Optima_Copilot_Setting__c(SetupOwnerId = UserInfo.getOrganizationId(), Signing_Secret__c = SECRET);
    }

    @IsTest
    static void answersTheUrlChallenge() {
        signedCall('{"type":"url_verification","challenge":"abc123"}');
        Assert.areEqual(200, RestContext.response.statusCode);
        Assert.isTrue(RestContext.response.responseBody.toString().contains('abc123'));
    }

    @IsTest
    static void rejectsBadOrOldSignatures() {
        String body = '{"type":"url_verification","challenge":"abc123"}';
        Long now = Datetime.now().getTime() / 1000;
        call(body, 'v0=deadbeef', now);
        Assert.areEqual(401, RestContext.response.statusCode);

        Long old = now - 3600;
        call(body, OptimaSlackEventsResource.sign(SECRET, String.valueOf(old), body), old);
        Assert.areEqual(401, RestContext.response.statusCode, 'replayed request');
    }

    @IsTest
    static void publishesPeoplesMessagesOnly() {
        signedCall('{"type":"event_callback","event":{"type":"message","channel_type":"im","user":"U1","text":"hi","channel":"D1","ts":"1.1"}}');
        Assert.areEqual(200, RestContext.response.statusCode);
        Assert.isNotNull(OptimaSlackEventsResource.lastPublished, 'DM handed on');

        OptimaSlackEventsResource.lastPublished = null;
        signedCall('{"type":"event_callback","event":{"type":"message","channel_type":"im","bot_id":"B1","user":"U2","text":"hi","channel":"D1","ts":"1.2"}}');
        Assert.isNull(OptimaSlackEventsResource.lastPublished, 'the bot\'s own messages are ignored');

        signedCall('{"type":"event_callback","event":{"type":"message","channel_type":"channel","user":"U1","text":"hi","channel":"C1","ts":"1.3"}}');
        Assert.isNull(OptimaSlackEventsResource.lastPublished, 'channel chatter without a mention is ignored');
    }

    @IsTest
    static void publishesVoiceClipsButNotOtherFiles() {
        signedCall('{"type":"event_callback","event":{"type":"message","subtype":"file_share","channel_type":"im","user":"U1","text":"",'
            + '"files":[{"id":"F1","mimetype":"audio/webm","subtype":"slack_audio"}],"channel":"D1","ts":"2.1"}}');
        Assert.isNotNull(OptimaSlackEventsResource.lastPublished, 'voice clip handed on');

        OptimaSlackEventsResource.lastPublished = null;
        signedCall('{"type":"event_callback","event":{"type":"message","subtype":"file_share","channel_type":"im","user":"U1","text":"",'
            + '"files":[{"id":"F2","mimetype":"application/pdf"}],"channel":"D1","ts":"2.2"}}');
        Assert.isNull(OptimaSlackEventsResource.lastPublished, 'other files are ignored');

        signedCall('{"type":"event_callback","event":{"type":"message","subtype":"message_changed","channel_type":"im","user":"U1",'
            + '"channel":"D1","ts":"2.3"}}');
        Assert.isNull(OptimaSlackEventsResource.lastPublished, 'edits are ignored');
    }
}