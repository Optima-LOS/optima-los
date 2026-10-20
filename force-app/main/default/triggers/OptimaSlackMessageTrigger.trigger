/**
 * Sends Slack messages raised by the website. Runs as the user in the OptimaSlackMessageTriggerConfig
 * subscriber configuration (an internal user with access to the Slack credential).
 */
trigger OptimaSlackMessageTrigger on Optima_Slack_Message__e (after insert) {
    for (Optima_Slack_Message__e event : Trigger.new) {
        SlackNotificationService.notify(SlackNotificationService.fromWire(event.Payload__c));
    }
}
