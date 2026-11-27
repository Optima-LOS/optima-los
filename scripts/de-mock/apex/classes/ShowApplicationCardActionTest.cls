@IsTest
private class ShowApplicationCardActionTest {

    private class SlackMock implements HttpCalloutMock {
        public List<String> calls = new List<String>();
        public String failMethod;
        public HttpResponse respond(HttpRequest req) {
            String method = req.getEndpoint().substringAfter('/api/').substringBefore('?');
            calls.add(method);
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            if (method == failMethod) {
                res.setBody('{"ok":false,"error":"users_not_found"}');
            } else if (method == 'users.lookupByEmail') {
                res.setBody('{"ok":true,"user":{"id":"U123"}}');
            } else if (method == 'conversations.open') {
                res.setBody('{"ok":true,"channel":{"id":"D123"}}');
            } else {
                Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(req.getBody());
                Assert.isNotNull(body.get('blocks'));
                res.setBody('{"ok":true,"ts":"1.2"}');
            }
            return res;
        }
    }

    @TestSetup
    static void setup() {
        Applicant__c a = new Applicant__c(Name = 'Ana Lopez', FirstName__c = 'Ana', LastName__c = 'Lopez');
        insert a;
        ApplicationForm__c app = new ApplicationForm__c(Name = 'AF-00000901', Status__c = 'Submitted', Requested_Amount__c = 1500,
            Product_Name__c = 'Seasonal Loan', Owner_Name__c = 'Loan Review', Owner_Is_Queue__c = true, Primary_Applicant__c = a.Id);
        insert app;
        insert new DocumentChecklistItem__c(Name = 'ID', Status__c = 'Accepted', IsRequired__c = true, Parent_Application__c = app.Id);
    }

    static List<ShowApplicationCardAction.Response> send(String channel) {
        ShowApplicationCardAction.Request q = new ShowApplicationCardAction.Request();
        q.loanApplicationId = 'AF0901';
        q.slackChannelId = channel;
        return ShowApplicationCardAction.run(new List<ShowApplicationCardAction.Request>{ q });
    }

    @IsTest
    static void sendsDirectMessage() {
        SlackMock mock = new SlackMock();
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        String result = send(null)[0].result;
        Test.stopTest();
        Assert.isTrue(result.contains('AF-00000901'), result);
        Assert.areEqual(new List<String>{ 'users.lookupByEmail', 'conversations.open', 'chat.postMessage' }, mock.calls);
    }

    @IsTest
    static void sendsToChannel() {
        SlackMock mock = new SlackMock();
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        send('C999');
        Test.stopTest();
        Assert.areEqual(new List<String>{ 'chat.postMessage' }, mock.calls);
    }

    @IsTest
    static void reportsSlackError() {
        SlackMock mock = new SlackMock();
        mock.failMethod = 'users.lookupByEmail';
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        String result = send(null)[0].result;
        Test.stopTest();
        Assert.isTrue(result.contains('users_not_found'), result);
    }
}
