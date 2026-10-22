@IsTest
private class OptimaHomeControllerTest {

    @TestSetup
    static void setup() {
        Datetime now = Datetime.now();
        List<ApplicationForm> apps = new List<ApplicationForm>{
            new ApplicationForm(Status__c = 'Submitted', Requested_Amount__c = 5000, Submitted_Date__c = now.addHours(-72), Product_Name__c = 'Seasonal Loan'),
            new ApplicationForm(Status__c = 'Under Review', Requested_Amount__c = 3000, Submitted_Date__c = now.addHours(-5), Product_Name__c = 'Working Capital Loan'),
            new ApplicationForm(Status__c = 'More Information Required', Requested_Amount__c = 2000, Submitted_Date__c = now.addHours(-30)),
            new ApplicationForm(Status__c = 'Approved', Requested_Amount__c = 8000, Approved_Amount__c = 7500,
                Submitted_Date__c = now.addDays(-2), Manager_Reviewed_Date__c = now, Manager_Reviewed_By__c = UserInfo.getUserId()),
            new ApplicationForm(Status__c = 'Registered')
        };
        Database.insert(apps, AccessLevel.SYSTEM_MODE);
        Database.insert(new Applicant(FirstName = 'Ana', LastName = 'Lopez', Role = 'Primary Applicant', Email = 'ana@example.com',
            ApplicationFormId = apps[0].Id), AccessLevel.SYSTEM_MODE);
        Database.update(new ApplicationForm(Id = apps[0].Id, Primary_Applicant__c =
            [SELECT Id FROM Applicant LIMIT 1].Id), AccessLevel.SYSTEM_MODE);

        // Under Review: one uploaded (to verify), one verified, one required still missing
        Database.insert(new List<DocumentChecklistItem>{
            new DocumentChecklistItem(Name = 'ID front', ParentRecordId = apps[1].Id, IsRequired = true, Status = 'Pending'),
            new DocumentChecklistItem(Name = 'ID back', ParentRecordId = apps[1].Id, IsRequired = true, Status = 'Accepted'),
            new DocumentChecklistItem(Name = 'Income', ParentRecordId = apps[1].Id, IsRequired = true, Status = 'New')
        }, AccessLevel.SYSTEM_MODE);

        Database.insert(new Task(Subject = 'Call Ana about payslip', OwnerId = UserInfo.getUserId(), WhatId = apps[0].Id,
            ActivityDate = Date.today(), Status = 'Not Started'), AccessLevel.SYSTEM_MODE);
    }

    @IsTest
    static void buildsTheOfficerView() {
        OptimaHomeController.Summary s = OptimaHomeController.getSummary();
        Assert.areEqual(2, s.myQueue, 'Submitted + Under Review are mine');
        Assert.areEqual(1, s.myOverdue, 'Only the 72-hour one');
        Assert.areEqual(1, s.docsToVerify);
        Assert.areEqual(1, s.myDecisionsWeek);
        Assert.areEqual(1, s.waitingOnApplicant.size());
        Assert.areEqual(0, s.team.size());
        Assert.areEqual(3, s.teamInReview);
        Assert.areEqual(1, s.approvedThisMonth);
        Assert.areEqual(8, s.stages.size());
        Assert.areEqual(1, s.tasks.size());

        Map<String, OptimaHomeController.WorkItem> byProduct = new Map<String, OptimaHomeController.WorkItem>();
        for (OptimaHomeController.WorkItem w : s.mine) {
            byProduct.put(w.product, w);
        }
        Assert.areEqual('Start review', byProduct.get('Seasonal Loan').nextAction);
        Assert.areEqual('Ana Lopez', byProduct.get('Seasonal Loan').applicant);
        OptimaHomeController.WorkItem review = byProduct.get('Working Capital Loan');
        Assert.areEqual('Verify 1 document', review.nextAction);
        Assert.areEqual(3, review.docsTotal);
        Assert.areEqual(1, review.docsVerified);
        Assert.areEqual(1, review.docsMissing);
    }

    @IsTest
    static void nextActionCoversEveryCase() {
        OptimaHomeController.WorkItem w = new OptimaHomeController.WorkItem();
        w.status = 'Under Review';
        Assert.areEqual('Send to manager', OptimaHomeController.nextAction(w));
        w.docsMissing = 2;
        Assert.areEqual('Waiting for 2 documents', OptimaHomeController.nextAction(w));
        w.docsRejected = 1;
        Assert.areEqual('Ask for 1 replacement', OptimaHomeController.nextAction(w));
        w.status = 'Pending Manager Approval';
        Assert.areEqual('Manager decision', OptimaHomeController.nextAction(w));
        w.status = 'More Information Required';
        Assert.areEqual('Waiting on applicant', OptimaHomeController.nextAction(w));
    }

    @IsTest
    static void searchesAssignsAndCompletes() {
        Assert.areEqual(1, OptimaHomeController.searchApplications('Ana').size());
        Assert.areEqual(1, OptimaHomeController.searchApplications('ana@example').size());
        Assert.areEqual(0, OptimaHomeController.searchApplications('a').size(), 'Two characters minimum');
        ApplicationForm app = [SELECT Id, Name FROM ApplicationForm WHERE Product_Name__c = 'Seasonal Loan'];
        Assert.areEqual(1, OptimaHomeController.searchApplications(app.Name.right(4)).size(), 'By number');

        OptimaHomeController.assignToMe(app.Id);
        Assert.areEqual(UserInfo.getUserId(), [SELECT OwnerId FROM ApplicationForm WHERE Id = :app.Id].OwnerId);

        Task t = [SELECT Id FROM Task LIMIT 1];
        OptimaHomeController.completeTask(t.Id);
        Assert.isTrue([SELECT IsClosed FROM Task WHERE Id = :t.Id].IsClosed);
    }

    @IsTest
    static void spanishErrorsForTheDashboard() {
        OptimaLosI18n.languageOverride = 'es';
        ApplicationForm app = [SELECT Id FROM ApplicationForm WHERE Product_Name__c = 'Seasonal Loan'];
        Task t = [SELECT Id FROM Task LIMIT 1];
        try {
            OptimaHomeController.assignToMe(t.Id);
            Assert.fail('A task id is not an application');
        } catch (AuraHandledException e) {
            Assert.areEqual('No puede asumir esta solicitud.', e.getMessage());
        }
        try {
            OptimaHomeController.completeTask(app.Id);
            Assert.fail('An application id is not a task');
        } catch (AuraHandledException e) {
            Assert.areEqual('No se pudo completar esta tarea.', e.getMessage());
        }
        // Next action stays English: Slack digest and the Agentforce work-queue action reuse it; the LWC translates it.
        OptimaHomeController.WorkItem w = new OptimaHomeController.WorkItem();
        w.status = 'Submitted';
        Assert.areEqual('Start review', OptimaHomeController.nextAction(w));
    }

    @IsTest
    static void englishErrorsUnchanged() {
        OptimaLosI18n.languageOverride = 'en';
        Task t = [SELECT Id FROM Task LIMIT 1];
        try {
            OptimaHomeController.assignToMe(t.Id);
            Assert.fail('A task id is not an application');
        } catch (AuraHandledException e) {
            Assert.areEqual('You cannot take over this application.', e.getMessage());
        }
    }
}
