/**
 * Optima Copilot messages from Slack. Runs as the user in OptimaCopilotRequestTriggerConfig
 * (an internal user with access to the Slack credential and the Einstein Models API).
 */
trigger OptimaCopilotRequestTrigger on Optima_Copilot_Request__e (after insert) {
    OptimaCopilotService.handle(Trigger.new);
}