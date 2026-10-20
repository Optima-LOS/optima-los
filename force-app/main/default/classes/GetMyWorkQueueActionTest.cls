@IsTest
private class GetMyWorkQueueActionTest {

    @IsTest
    static void describesTheUsersQueue() {
        Datetime now = Datetime.now();
        ApplicationForm app = new ApplicationForm(Status__c = 'Under Review', Requested_Amount__c = 12000,
            Product_Name__c = 'Home Improvement Loan', Submitted_Date__c = now.addHours(-60));
        Database.insert(app, AccessLevel.SYSTEM_MODE);
        Database.insert(new DocumentChecklistItem(Name = 'ID front', ParentRecordId = app.Id, IsRequired = true, Status = 'Pending'),
            AccessLevel.SYSTEM_MODE);
        Database.insert(new ApplicationForm(Status__c = 'More Information Required', Requested_Amount__c = 3000,
            Submitted_Date__c = now.addHours(-5)), AccessLevel.SYSTEM_MODE);
        Database.insert(new Task(Subject = 'Call applicant', OwnerId = UserInfo.getUserId(), WhatId = app.Id,
            ActivityDate = Date.today(), Status = 'Not Started'), AccessLevel.SYSTEM_MODE);

        List<GetMyWorkQueueAction.Response> out = GetMyWorkQueueAction.run(new List<GetMyWorkQueueAction.Request>{ new GetMyWorkQueueAction.Request() });
        String text = out[0].myWork;
        Assert.isTrue(text.startsWith('Your queue: 1 application'), text);
        Assert.isTrue(text.contains('1 overdue'), text);
        Assert.isTrue(text.contains('Home Improvement Loan'), text);
        Assert.isTrue(text.contains('next: Verify 1 document'), text);
        Assert.isTrue(text.contains('Unassigned:'), text);
        Assert.isTrue(text.contains('Waiting on applicants (1)'), text);
        Assert.isTrue(text.contains('Call applicant'), text);

        GetMyWorkQueueAction.Request overdueOnly = new GetMyWorkQueueAction.Request();
        overdueOnly.focus = 'overdue';
        Assert.isTrue(GetMyWorkQueueAction.run(new List<GetMyWorkQueueAction.Request>{ overdueOnly })[0].myWork.contains('Home Improvement Loan'));
    }
}
