/** Phone call steps published by the phone webhook: keep the call log and start the post-call survey. */
trigger OptimaPhoneCallEventTrigger on Optima_Phone_Call_Event__e(after insert) {
    OptimaPhoneCallLog.handle(Trigger.new);
}