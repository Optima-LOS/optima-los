@IsTest
private class OptimaPhoneSurveyResultsTest {
    private static Id fakeId(Schema.SObjectType type, String suffix) {
        return Id.valueOf(type.getDescribe().getKeyPrefix() + suffix);
    }

    private static Id invitation() {
        return fakeId(SurveyInvitation.SObjectType, '000000000001');
    }

    private static Optima_Phone_Call__c sentCall(Id invitationId) {
        Optima_Phone_Call__c call = new Optima_Phone_Call__c(
            Call_Sid__c = 'CA1',
            Survey_Invitation_Id__c = String.valueOf(invitationId),
            Survey_Status__c = OptimaPhoneCallLog.SENT
        );
        insert call;
        return call;
    }

    /** An invitation as the trigger sees it. ResponseStatus is read-only, so build it from JSON. */
    private static SurveyInvitation response(String status, Id invitationId) {
        return (SurveyInvitation) JSON.deserialize(
            JSON.serialize(
                new Map<String, Object>{
                    'attributes' => new Map<String, Object>{ 'type' => 'SurveyInvitation' },
                    'Id' => invitationId,
                    'ResponseStatus' => status
                }
            ),
            SurveyInvitation.class
        );
    }

    private static Optima_Phone_Call__c reload(Id callId) {
        return [SELECT Rating__c, Solved__c, Solved_Score__c, Comment__c, Survey_Status__c, Survey_Completed_At__c FROM Optima_Phone_Call__c WHERE Id = :callId];
    }

    @IsTest
    static void answersAreCopiedOntoTheCall() {
        Id inv = invitation();
        Optima_Phone_Call__c call = sentCall(inv);

        OptimaPhoneSurveyResults.copy(
            new Set<Id>{ inv },
            new List<OptimaPhoneSurveyResults.Answer>{
                new OptimaPhoneSurveyResults.Answer(inv, OptimaPhoneSurveyResults.RATING_QUESTION, '4', 4),
                new OptimaPhoneSurveyResults.Answer(inv, OptimaPhoneSurveyResults.SOLVED_QUESTION, 'Sí / Yes', null),
                new OptimaPhoneSurveyResults.Answer(inv, OptimaPhoneSurveyResults.COMMENT_QUESTION, 'Muy útil, gracias', null),
                new OptimaPhoneSurveyResults.Answer(fakeId(SurveyInvitation.SObjectType, '000000000002'), OptimaPhoneSurveyResults.RATING_QUESTION, '1', 1)
            }
        );

        Optima_Phone_Call__c result = reload(call.Id);
        Assert.areEqual(4, result.Rating__c);
        Assert.areEqual('Yes', result.Solved__c);
        Assert.areEqual(100, result.Solved_Score__c);
        Assert.areEqual('Muy útil, gracias', result.Comment__c);
        Assert.areEqual(OptimaPhoneCallLog.COMPLETED, result.Survey_Status__c);
        Assert.isNotNull(result.Survey_Completed_At__c);
    }

    @IsTest
    static void noAnswersAndTextRatingsAreUnderstood() {
        Id inv = invitation();
        Optima_Phone_Call__c call = new Optima_Phone_Call__c();

        OptimaPhoneSurveyResults.apply(
            call,
            new List<OptimaPhoneSurveyResults.Answer>{
                new OptimaPhoneSurveyResults.Answer(inv, OptimaPhoneSurveyResults.RATING_QUESTION, ' 2 ', null),
                new OptimaPhoneSurveyResults.Answer(inv, OptimaPhoneSurveyResults.SOLVED_QUESTION, 'No', null),
                new OptimaPhoneSurveyResults.Answer(inv, 'some_other_question', 'x', null)
            }
        );

        Assert.areEqual(2, call.Rating__c);
        Assert.areEqual('No', call.Solved__c);
        Assert.isNull(call.Comment__c);
        Assert.areEqual(OptimaPhoneCallLog.COMPLETED, call.Survey_Status__c);
    }

    @IsTest
    static void completedResponseQueuesTheCopy() {
        Id inv = invitation();
        Optima_Phone_Call__c call = sentCall(inv);

        Test.startTest();
        OptimaPhoneSurveyResults.handle(new List<SurveyInvitation>{ response('Completed', inv) }, null);
        Assert.areEqual(1, Limits.getQueueableJobs());
        Test.stopTest();

        Assert.areEqual(OptimaPhoneCallLog.COMPLETED, reload(call.Id).Survey_Status__c);
    }

    @IsTest
    static void unfinishedOrUnrelatedResponsesAreIgnored() {
        Id inv = invitation();
        sentCall(inv);
        SurveyInvitation done = response('Completed', inv);

        Test.startTest();
        OptimaPhoneSurveyResults.handle(new List<SurveyInvitation>{ response('Started', inv) }, null);
        OptimaPhoneSurveyResults.handle(new List<SurveyInvitation>{ done }, new Map<Id, SurveyInvitation>{ done.Id => done });
        OptimaPhoneSurveyResults.handle(new List<SurveyInvitation>{ response('Completed', fakeId(SurveyInvitation.SObjectType, '000000000009')) }, null);
        Assert.areEqual(0, Limits.getQueueableJobs());
        Test.stopTest();
    }
}