@IsTest
private class OptimaSlackInteractResourceTest {

    private static final String SECRET = 'test-signing-secret';

    @TestSetup
    static void setup() {
        insert new Optima_Copilot_Setting__c(SetupOwnerId = UserInfo.getOrganizationId(), Signing_Secret__c = SECRET);
    }

    private static void post(Map<String, Object> payload) {
        String body = 'payload=' + EncodingUtil.urlEncode(JSON.serialize(payload), 'UTF-8');
        Long now = Datetime.now().getTime() / 1000;
        RestRequest req = new RestRequest();
        req.requestURI = '/services/apexrest/slack/interact';
        req.httpMethod = 'POST';
        req.requestBody = Blob.valueOf(body);
        req.headers.put('X-Slack-Request-Timestamp', String.valueOf(now));
        req.headers.put('X-Slack-Signature', OptimaSlackEventsResource.sign(SECRET, String.valueOf(now), body));
        RestContext.request = req;
        RestContext.response = new RestResponse();
        OptimaSlackInteractResource.receive();
    }

    private static Map<String, Object> click(String actionId) {
        return new Map<String, Object>{ 'type' => 'block_actions',
            'actions' => new List<Object>{ new Map<String, Object>{ 'action_id' => actionId, 'value' => 'x' } } };
    }

    private static Map<String, Object> submit(String amount) {
        return new Map<String, Object>{ 'type' => 'view_submission', 'view' => new Map<String, Object>{
            'callback_id' => OptimaSlackActions.APPROVE,
            'state' => new Map<String, Object>{ 'values' => new Map<String, Object>{
                'amount' => new Map<String, Object>{ 'value' => new Map<String, Object>{ 'value' => amount } } } } } };
    }

    @IsTest
    static void relaysDecisionClicksOnly() {
        post(click('optima_link_0'));
        Assert.areEqual(200, RestContext.response.statusCode);
        Assert.isNull(OptimaSlackInteractResource.lastPublished, 'link buttons need nothing');

        post(click(OptimaSlackActions.APPROVE));
        Assert.isNotNull(OptimaSlackInteractResource.lastPublished);
        Assert.isTrue(OptimaSlackInteractResource.lastPublished.Payload__c.contains('"kind":"interaction"'));
    }

    @IsTest
    static void checksTheAmountBeforeClosingThePopUp() {
        post(submit('lots'));
        Assert.isTrue(RestContext.response.responseBody.toString().contains('"response_action":"errors"'));
        Assert.isNull(OptimaSlackInteractResource.lastPublished);

        post(submit('8000'));
        Assert.isNull(RestContext.response.responseBody, 'empty answer closes the pop-up');
        Assert.isNotNull(OptimaSlackInteractResource.lastPublished);
    }

    @IsTest
    static void verifiesWhenSalesforceParsedTheFormBody() {
        // Slack-style encoding (* as %2A, spaces as %20); Apex only has the parsed params.
        String payload = '{"type":"block_actions","actions":[{"action_id":"optima_assign","value":"x"}],"note":"a *b* ~c"}';
        String slackBody = 'payload=' + EncodingUtil.urlEncode(payload, 'UTF-8').replace('*', '%2A').replace('+', '%20');
        Long now = Datetime.now().getTime() / 1000;
        RestRequest req = new RestRequest();
        req.params.put('payload', payload);
        req.headers.put('X-Slack-Request-Timestamp', String.valueOf(now));
        req.headers.put('X-Slack-Signature', OptimaSlackEventsResource.sign(SECRET, String.valueOf(now), slackBody));
        RestContext.request = req;
        RestContext.response = new RestResponse();
        OptimaSlackInteractResource.receive();
        Assert.areEqual(200, RestContext.response.statusCode);
        Assert.isNotNull(OptimaSlackInteractResource.lastPublished);
    }

    @IsTest
    static void rejectsUnsignedRequests() {
        RestRequest req = new RestRequest();
        req.requestBody = Blob.valueOf('payload=%7B%7D');
        RestContext.request = req;
        RestContext.response = new RestResponse();
        OptimaSlackInteractResource.receive();
        Assert.areEqual(401, RestContext.response.statusCode);
    }
}