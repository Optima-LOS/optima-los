@IsTest
private class OptimaOtpEmailTriggerTest {

    @IsTest
    static void eventSendsTheCodeEmail() {
        Optima_Email_Verification__c v = new Optima_Email_Verification__c(Email__c = 'ana@example.com',
            Context__c = 'Registration', Language__c = 'en', Resend_Count__c = 0,
            Verification_Key_Hash__c = 'a'.repeat(64));
        OptimaEmailService.prepareOtpEmail(v, 'Ana', '123456', 10, 'en', 'Registration');
        Database.insert(v, AccessLevel.SYSTEM_MODE);

        Test.startTest();
        Assert.isTrue(OptimaEmailService.sendPreparedOtp(v), 'Event is published');
        Test.getEventBus().deliver();
        Test.stopTest();

        Assert.isTrue(OptimaEmailService.sendOtpAlert(v.Id), 'Alert (or the direct fallback) sends the email');
        Assert.isFalse(OptimaEmailService.sendOtpAlert(null));
    }
}
