/** Tells the application's owner in Slack when the applicant uploads documents during review. */
trigger OptimaDocumentChecklistTrigger on DocumentChecklistItem (after update) {
    OptimaSlackDm.handleDocuments(Trigger.new, Trigger.oldMap);
}
