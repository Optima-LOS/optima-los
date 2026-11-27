/** When a phone-call feedback survey is completed, copy its answers onto the Optima Phone Call record. */
trigger OptimaSurveyInvitationTrigger on SurveyInvitation(after insert, after update) {
    OptimaPhoneSurveyResults.handle(Trigger.new, Trigger.oldMap);
}