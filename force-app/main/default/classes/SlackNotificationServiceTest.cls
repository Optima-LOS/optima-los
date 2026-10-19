@IsTest
private class SlackNotificationServiceTest {

    private class SlackMock implements HttpCalloutMock {
        private final Integer statusCode;
        private final String body;
        public Integer calls = 0;
        public String lastBody;

        SlackMock(Integer statusCode, String body) {
            this.statusCode = statusCode;
            this.body = body;
        }

        public HttpResponse respond(HttpRequest req) {
            calls++;
            lastBody = req.getBody();
            HttpResponse res = new HttpResponse();
            res.setStatusCode(statusCode);
            res.setBody(body);
            res.setHeader('Retry-After', '30');
            return res;
        }
    }

    private static SlackNotificationService.Notification sample() {
        return new SlackNotificationService.Notification(
                'LOAN_REVIEW',
                SlackNotificationService.Status.SUCCESS,
                'Loan Application Approved'
            )
            .withMessage('Approved <fast> & clean')
            .addField('Application', 'APP-0001')
            .addField('Amount', 25000)
            .addField('Notes', null);
    }

    @IsTest
    static void sendNowReturnsSuccess() {
        SlackMock mock = new SlackMock(200, '{"ok":true,"ts":"123.456"}');
        Test.setMock(HttpCalloutMock.class, mock);
        SlackNotificationService.sendInTests = true;

        Test.startTest();
        SlackNotificationService.Result r = SlackNotificationService.sendNow(sample());
        Test.stopTest();

        Assert.isTrue(r.success);
        Assert.areEqual(200, r.statusCode);
        Assert.areEqual('123.456', r.messageTs);
        Assert.areEqual('C0CADS14Y3W', r.channelId);
        Assert.isNull(r.error);
        Assert.isTrue(mock.lastBody.contains('&lt;fast&gt; &amp; clean'), mock.lastBody);
        Assert.isTrue(mock.lastBody.contains('*Notes*\\n-'), 'Blank value shown as -');
    }

    @IsTest
    static void sendNowReturnsSlackError() {
        Test.setMock(HttpCalloutMock.class, new SlackMock(200, '{"ok":false,"error":"channel_not_found"}'));
        SlackNotificationService.sendInTests = true;

        SlackNotificationService.Result r = SlackNotificationService.sendNow(sample());

        Assert.isFalse(r.success);
        Assert.areEqual(200, r.statusCode);
        Assert.areEqual('channel_not_found', r.error);
    }

    @IsTest
    static void sendNowHandlesNonJsonAndRateLimit() {
        Test.setMock(HttpCalloutMock.class, new SlackMock(502, '<html>Bad Gateway</html>'));
        SlackNotificationService.sendInTests = true;
        SlackNotificationService.Result gateway = SlackNotificationService.sendNow(sample());
        Assert.isFalse(gateway.success);
        Assert.areEqual(502, gateway.statusCode);
        Assert.isTrue(gateway.error.startsWith('HTTP 502'), gateway.error);

        Test.setMock(HttpCalloutMock.class, new SlackMock(429, '{"ok":false,"error":"ratelimited"}'));

        SlackNotificationService.sendInTests = true;
        SlackNotificationService.Result limited = SlackNotificationService.sendNow(sample());
        Assert.areEqual(429, limited.statusCode);
        Assert.isTrue(limited.error.contains('retry after 30s'), limited.error);
    }

    @IsTest
    static void notifySendsAsync() {
        SlackMock mock = new SlackMock(200, '{"ok":true,"ts":"1"}');
        Test.setMock(HttpCalloutMock.class, mock);
        SlackNotificationService.sendInTests = true;

        Test.startTest();
        SlackNotificationService.notify(new List<SlackNotificationService.Notification>{ sample(), null, sample() });
        SlackNotificationService.notify(new List<SlackNotificationService.Notification>());
        Test.stopTest();

        Assert.areEqual(2, mock.calls);
    }

    @IsTest
    static void flowActionBuildsFields() {
        SlackMock mock = new SlackMock(200, '{"ok":true,"ts":"1"}');
        Test.setMock(HttpCalloutMock.class, mock);
        SlackNotificationService.sendInTests = true;

        SlackNotificationService.FlowRequest req = new SlackNotificationService.FlowRequest();
        req.channelKey = 'LOAN_REVIEW';
        req.status = 'warning';
        req.title = 'More Information Required';
        req.fieldLabels = new List<String>{ 'Application', 'Missing' };
        req.fieldValues = new List<String>{ 'APP-0002', 'Pay stubs' };

        Test.startTest();
        SlackNotificationService.notifyFromFlow(new List<SlackNotificationService.FlowRequest>{ req });
        Test.stopTest();

        Assert.areEqual(1, mock.calls);
        Assert.isTrue(mock.lastBody.contains(':warning: More Information Required'), mock.lastBody);
        Assert.isTrue(mock.lastBody.contains('*Missing*\\nPay stubs'), mock.lastBody);
    }

    @IsTest
    static void flowActionRejectsMismatchedFields() {
        SlackNotificationService.FlowRequest req = new SlackNotificationService.FlowRequest();
        req.channelKey = 'LOAN_REVIEW';
        req.status = 'INFO';
        req.title = 'Title';
        req.fieldLabels = new List<String>{ 'A', 'B' };
        req.fieldValues = new List<String>{ '1' };

        try {
            SlackNotificationService.notifyFromFlow(new List<SlackNotificationService.FlowRequest>{ req });
            Assert.fail('Expected exception');
        } catch (SlackNotificationService.SlackNotificationException e) {
            Assert.isTrue(e.getMessage().contains('same number'), e.getMessage());
        }
    }

    @IsTest
    static void validationRejectsBadInput() {
        assertThrows(new BadChannel(), 'Unknown Slack channel key');
        assertThrows(new MissingTitle(), 'title is required');
        assertThrows(new BadStatus(), 'Invalid Slack status');
        assertThrows(new TooManyFields(), 'at most 10 fields');
    }

    @IsTest
    static void longTextIsTruncated() {
        SlackNotificationService.Notification n = new SlackNotificationService.Notification(
                'LOAN_REVIEW', SlackNotificationService.Status.ERROR, 'x'.repeat(500))
            .withMessage('y'.repeat(5000));

        Map<String, Object> payload = SlackNotificationService.buildPayload(n, 'C1');
        List<Object> blocks = (List<Object>) payload.get('blocks');
        Map<String, Object> header = (Map<String, Object>) ((Map<String, Object>) blocks[0]).get('text');
        Map<String, Object> section = (Map<String, Object>) ((Map<String, Object>) blocks[1]).get('text');

        Assert.areEqual(SlackNotificationService.MAX_HEADER_LENGTH, ((String) header.get('text')).length());
        Assert.areEqual(SlackNotificationService.MAX_MESSAGE_LENGTH, ((String) section.get('text')).length());
    }

    @IsTest
    static void sendTestMessageWorks() {
        Test.setMock(HttpCalloutMock.class, new SlackMock(200, '{"ok":true,"ts":"1"}'));
        SlackNotificationService.sendInTests = true;
        Assert.isTrue(SlackNotificationService.sendTestMessage('hello').success);
    }

    // ---------- helpers ----------

    private interface Action { void run(); }

    private class BadChannel implements Action {
        public void run() {
            new SlackNotificationService.Notification('NOPE', SlackNotificationService.Status.INFO, 'T');
        }
    }

    private class MissingTitle implements Action {
        public void run() {
            new SlackNotificationService.Notification('LOAN_REVIEW', SlackNotificationService.Status.INFO, ' ');
        }
    }

    private class BadStatus implements Action {
        public void run() {
            SlackNotificationService.parseStatus('DONE');
        }
    }

    private class TooManyFields implements Action {
        public void run() {
            SlackNotificationService.Notification n = new SlackNotificationService.Notification(
                'LOAN_REVIEW', SlackNotificationService.Status.INFO, 'T');
            for (Integer i = 0; i <= 10; i++) {
                n.addField('F' + i, i);
            }
        }
    }

    private static void assertThrows(Action action, String expected) {
        try {
            action.run();
            Assert.fail('Expected exception containing: ' + expected);
        } catch (SlackNotificationService.SlackNotificationException e) {
            Assert.isTrue(e.getMessage().contains(expected), e.getMessage());
        }
    }
}
