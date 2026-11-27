/**
 * optimaDE: posts a Slack Block Kit card for one loan application (with an "Open in Salesforce" button) through the
 * "OptiLoan Actions" Slack app, so OptiLoanAgent answers can come with buttons. Agentforce replies themselves are text only.
 * The card goes to the given Slack channel, or as a DM to the Slack user whose email matches the Salesforce user.
 * Callouts use the OptiLoan_Slack_API named credential (bot token entered in Setup, never in code).
 */
public with sharing class ShowApplicationCardAction {

    private static final String API = 'callout:OptiLoan_Slack_API/api/';

    public class Request {
        @InvocableVariable(label='Loan Application' description='Application number (for example AF-00000041) or record Id.' required=true)
        public String loanApplicationId;
        @InvocableVariable(label='Slack Channel Id' description='Optional: Slack channel or DM id of the current conversation, if known. Leave blank to send the card as a direct message.')
        public String slackChannelId;
    }

    public class Response {
        @InvocableVariable(label='Result' description='What happened; tell the user exactly this.')
        public String result;
    }

    @InvocableMethod(label='Show Application Card' description='Sends a Slack card for one loan application with its status, amount, documents and an Open in Salesforce button.' category='Optima Loan Assistant')
    public static List<Response> run(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request q : requests) {
            Response r = new Response();
            try {
                ApplicationForm__c app = OptimaDeLoanService.findApplication(q.loanApplicationId);
                String channel = String.isNotBlank(q.slackChannelId) ? q.slackChannelId.trim() : dmChannel();
                Map<String, Object> res = call('chat.postMessage', new Map<String, Object>{
                    'channel' => channel,
                    'text' => app.Name + ' · ' + OptimaDeLoanService.applicantName(app) + ' · ' + app.Status__c,
                    'blocks' => blocks(app)
                });
                r.result = 'I sent the application card for ' + app.Name + ' in Slack'
                    + (String.isNotBlank(q.slackChannelId) ? '.' : ' (direct message from OptiLoan Actions).');
            } catch (Exception e) {
                r.result = 'Could not send the application card: ' + e.getMessage();
            }
            responses.add(r);
        }
        return responses;
    }

    @TestVisible
    private static List<Object> blocks(ApplicationForm__c app) {
        Integer required = 0;
        Integer verified = 0;
        for (DocumentChecklistItem__c d : OptimaDeLoanService.documents(app.Id)) {
            if (d.IsRequired__c) {
                required++;
                if (d.Status__c == 'Accepted') {
                    verified++;
                }
            }
        }
        String url = URL.getOrgDomainUrl().toExternalForm() + '/' + app.Id;
        return new List<Object>{
            new Map<String, Object>{ 'type' => 'header', 'text' => plain(app.Name + ' · ' + nz(app.Status__c)) },
            new Map<String, Object>{ 'type' => 'section', 'fields' => new List<Object>{
                md('*Applicant*\n' + OptimaDeLoanService.applicantName(app)),
                md('*Product*\n' + nz(app.Product_Name__c)),
                md('*Requested*\n' + OptimaDeLoanService.amount(app.Requested_Amount__c)),
                md('*Documents*\n' + verified + ' of ' + required + ' verified'),
                md('*Owner*\n' + nz(app.Owner_Name__c) + (app.Owner_Is_Queue__c ? ' (queue)' : '')),
                md('*Term*\n' + (app.Term_Months__c == null ? '-' : app.Term_Months__c.intValue() + ' months'))
            } },
            new Map<String, Object>{ 'type' => 'actions', 'elements' => new List<Object>{
                new Map<String, Object>{ 'type' => 'button', 'text' => plain('Open in Salesforce'), 'url' => url,
                    'action_id' => 'open_record', 'style' => 'primary' }
            } },
            new Map<String, Object>{ 'type' => 'context', 'elements' => new List<Object>{
                md('OptiLoanAgent · Optima demo data (Developer Edition)')
            } }
        };
    }

    private static String dmChannel() {
        String email = UserInfo.getUserEmail();
        Map<String, Object> user = (Map<String, Object>) get('users.lookupByEmail?email=' + EncodingUtil.urlEncode(email, 'UTF-8')).get('user');
        Map<String, Object> opened = call('conversations.open', new Map<String, Object>{ 'users' => (String) user.get('id') });
        return (String) ((Map<String, Object>) opened.get('channel')).get('id');
    }

    private static Map<String, Object> get(String path) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(API + path);
        req.setMethod('GET');
        req.setTimeout(10000);
        return check(new Http().send(req), path);
    }

    private static Map<String, Object> call(String method, Map<String, Object> body) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(API + method);
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/json; charset=utf-8');
        req.setBody(JSON.serialize(body));
        req.setTimeout(10000);
        return check(new Http().send(req), method);
    }

    private static Map<String, Object> check(HttpResponse res, String what) {
        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
        if (body.get('ok') != true) {
            throw new CalloutException('Slack ' + what.substringBefore('?') + ' failed: ' + body.get('error'));
        }
        return body;
    }

    private static Map<String, Object> plain(String text) {
        return new Map<String, Object>{ 'type' => 'plain_text', 'text' => text.abbreviate(150), 'emoji' => true };
    }

    private static Map<String, Object> md(String text) {
        return new Map<String, Object>{ 'type' => 'mrkdwn', 'text' => text };
    }

    private static String nz(String value) {
        return String.isBlank(value) ? '-' : value;
    }
}
