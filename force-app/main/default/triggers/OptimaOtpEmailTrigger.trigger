/**
 * Sends Optima verification code emails. Runs as the user set in the OptimaOtpEmailTrigger platform event
 * subscriber configuration (an internal user who can read the verification records), so the email template
 * is rendered with the record's subject and body even when a website guest asked for the code.
 */
trigger OptimaOtpEmailTrigger on Optima_OTP_Email__e (after insert) {
    for (Optima_OTP_Email__e event : Trigger.new) {
        OptimaEmailService.sendOtpAlert(event.Verification_Id__c);
    }
}
