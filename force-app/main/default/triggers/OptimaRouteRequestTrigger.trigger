/**
 * Pushes queued loan applications to available Omni-Channel agents. Runs as the user in the
 * OptimaRouteRequestTriggerConfig subscriber configuration, because website guests can't create AgentWork.
 */
trigger OptimaRouteRequestTrigger on Optima_Route_Request__e (after insert) {
    OptimaOmniRouter.pushWaiting();
}
