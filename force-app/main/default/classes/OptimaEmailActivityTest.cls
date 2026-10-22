@IsTest
private class OptimaEmailActivityTest {

    @TestSetup
    static void setup() {
        ApplicationForm app = new ApplicationForm(Status__c = 'Under Review', Product_Name__c = 'Capital de Trabajo',
            Preferred_Language__c = 'es');
        Database.insert(app, AccessLevel.SYSTEM_MODE);
    }

    private static ApplicationForm app() {
        return [SELECT Id, Name FROM ApplicationForm LIMIT 1];
    }

    private static List<EmailMessage> logged(Id applicationId) {
        return [
            SELECT Subject, ToAddress, TextBody, HtmlBody, Status, Incoming, ActivityId
            FROM EmailMessage WHERE RelatedToId = :applicationId ORDER BY CreatedDate
        ];
    }

    @IsTest
    static void everyApplicantEmailIsLoggedOnTheApplication() {
        ApplicationForm form = app();
        OptimaEmailService.sendResultOverride = true;
        OptimaEmailService.ApprovalTerms terms = new OptimaEmailService.ApprovalTerms();
        terms.approvedAmount = 3000;
        terms.termMonths = 12;

        Test.startTest();
        OptimaEmailService.sendApplicationLink('ana@example.com', 'Ana', form.Name, 'Crédito', 'https://x.example/app?t=1', 'es');
        OptimaEmailService.sendSubmissionConfirmation('ana@example.com', 'Ana', form.Name, 'Crédito', 'es');
        OptimaEmailService.sendMoreInformationRequest('ana@example.com', 'Ana', form.Name, 'Crédito', 'Sales records',
            new List<String>{ 'Proof of income' }, 'https://x.example/app?t=2', 'en');
        OptimaEmailService.sendApprovalNotice('ana@example.com', 'Ana', form.Name, 'Crédito', terms, 'es');
        OptimaEmailService.sendRejectionNotice('ana@example.com', 'Ana', form.Name, 'Crédito', 'en');
        Test.stopTest();

        List<EmailMessage> rows = logged(form.Id);
        Assert.areEqual(5, rows.size(), 'One activity per email');
        for (EmailMessage row : rows) {
            Assert.areEqual('3', row.Status, 'Logged as sent');
            Assert.isFalse(row.Incoming);
            Assert.areEqual('ana@example.com', row.ToAddress);
            Assert.isTrue(row.Subject.contains(form.Name), row.Subject);
            Assert.isTrue(String.isNotBlank(row.TextBody) && String.isNotBlank(row.HtmlBody), 'Body is kept');
            Assert.isNotNull(row.ActivityId, 'Shows on the Activity timeline');
        }
        Task activity = [SELECT WhatId, TaskSubtype, Status FROM Task WHERE Id = :rows[0].ActivityId];
        Assert.areEqual(form.Id, activity.WhatId);
        Assert.areEqual('Email', activity.TaskSubtype);
        Assert.isTrue(rows[0].Subject.startsWith('Continúa tu solicitud'));
        Assert.isTrue(rows[2].TextBody.contains('Sales records'));
    }

    @IsTest
    static void oneTimeCodeEmailsAreNotLogged() {
        ApplicationForm form = app();
        OptimaEmailService.sendResultOverride = true;
        Test.startTest();
        OptimaEmailService.sendOtpCode('ana@example.com', 'Ana', '123456', 10, 'es', OptimaOtpService.CONTEXT_RESUME);
        Test.stopTest();
        Assert.areEqual(1, OptimaEmailService.sendAttempts, 'The code was sent');
        Assert.areEqual(0, [SELECT COUNT() FROM EmailMessage], 'No activity for a one-time code');
        Assert.areEqual(0, logged(form.Id).size());
    }

    @IsTest
    static void failedEmailsAreNotLogged() {
        ApplicationForm form = app();
        OptimaEmailService.sendResultOverride = false;
        Assert.isFalse(OptimaEmailService.sendSubmissionConfirmation('ana@example.com', 'Ana', form.Name, null, 'es'));
        Assert.areEqual(0, logged(form.Id).size(), 'Nothing was sent, nothing is logged');
    }

    @IsTest
    static void loggingProblemsNeverThrow() {
        OptimaEmailService.sendResultOverride = true;
        Assert.isTrue(OptimaEmailService.sendApplicationLink('ana@example.com', 'Ana', 'AF-NO-SUCH', null, 'https://x', 'en'),
            'Unknown application: the email still counts as sent');
        Assert.isNull(OptimaEmailActivity.logSent((Id) UserInfo.getUserId(), 'a@example.com', 'S', '<p>B</p>', 'B'),
            'An invalid parent is debugged, not thrown');
        Assert.isNull(OptimaEmailActivity.logSent((Id) null, 'a@example.com', 'S', null, 'B'));
        Assert.isNull(OptimaEmailActivity.findApplicationId(' '));
        Assert.areEqual(0, [SELECT COUNT() FROM EmailMessage]);
    }

    @IsTest
    static void websiteGuestEmailsAreLogged() {
        List<User> guests = [SELECT Id FROM User WHERE UserType = 'Guest' AND IsActive = true LIMIT 1];
        if (guests.isEmpty()) {
            return;
        }
        ApplicationForm form = app();
        OptimaEmailService.sendResultOverride = true;
        System.runAs(guests[0]) {
            OptimaEmailService.sendSubmissionConfirmation('ana@example.com', 'Ana', form.Name, null, 'es');
        }
        Assert.areEqual(1, logged(form.Id).size(), 'Logged in system mode for the guest user');
    }
}
