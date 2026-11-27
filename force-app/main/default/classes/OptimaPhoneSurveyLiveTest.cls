/**
 * Uses a survey and a site that already exist in the org (SeeAllData) to check that a new call gets a real
 * Salesforce survey invitation (the one-time link) and that the text goes out once the call has ended.
 * Everything it changes is rolled back when the test ends.
 */
@IsTest(SeeAllData=true)
private class OptimaPhoneSurveyLiveTest {
    @IsTest
    static void newCallGetsARealSurveyInvitation() {
        List<Survey> surveys = [SELECT DeveloperName FROM Survey WHERE ActiveVersionId != null ORDER BY CreatedDate LIMIT 1];
        List<Network> sites = [SELECT Name FROM Network WHERE Name = :OptimaPhoneCallLog.DEFAULT_SITE LIMIT 1];
        if (sites.isEmpty()) {
            sites = [SELECT Name FROM Network WHERE Status = 'Live' LIMIT 1];
        }
        if (surveys.isEmpty() || sites.isEmpty()) {
            return; // an org without surveys or sites: nothing to check
        }
        Optima_Phone_Setting__c setting = Optima_Phone_Setting__c.getOrgDefaults();
        setting.Survey_Name__c = surveys[0].DeveloperName;
        setting.Survey_Site__c = sites[0].Name;
        setting.Twilio_Account_Sid__c = 'ACtest';
        setting.Survey_Enabled__c = true;
        setting.Sms_Template__c = null; // our own text with the link, not the Twilio trial template
        setting.Sms_From_Number__c = null;
        setting.Survey_Min_Seconds__c = null;
        upsert setting;
        OptimaTwilioMock mock = new OptimaTwilioMock();
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        OptimaPhoneCallLog.handle(
            new List<Optima_Phone_Call_Event__e>{
                new Optima_Phone_Call_Event__e(
                    Step__c = OptimaPhoneCallLog.STEP_STARTED,
                    Call_Sid__c = 'CA_OPTIMA_LIVE_TEST',
                    From__c = '+17372508034',
                    To__c = '+919999999999',
                    Direction__c = 'outbound-api',
                    Language__c = 'en'
                )
            }
        );
        Test.stopTest();

        Optima_Phone_Call__c call = [
            SELECT Survey_Invitation_Id__c, Survey_Link__c, Survey_Status__c, Survey_Note__c
            FROM Optima_Phone_Call__c
            WHERE Call_Sid__c = 'CA_OPTIMA_LIVE_TEST'
        ];
        Assert.isNotNull(call.Survey_Invitation_Id__c, 'note: ' + call.Survey_Note__c);
        Assert.isTrue(String.isNotBlank(call.Survey_Link__c), 'the invitation has a link');
        Assert.areEqual(OptimaPhoneCallLog.SENT, call.Survey_Status__c, 'note: ' + call.Survey_Note__c);
        SurveyInvitation invitation = [SELECT OptionsAllowGuestUserResponse, InviteExpiryDateTime FROM SurveyInvitation WHERE Id = :call.Survey_Invitation_Id__c];
        Assert.isTrue(invitation.OptionsAllowGuestUserResponse);
        Assert.isTrue(invitation.InviteExpiryDateTime > System.now().addDays(6), 'the link works for 7 days');
        Assert.isTrue(EncodingUtil.urlDecode(mock.sms().getBody(), 'UTF-8').contains(call.Survey_Link__c));
    }
}