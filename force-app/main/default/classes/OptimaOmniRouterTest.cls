@IsTest
private class OptimaOmniRouterTest {

    @IsTest
    static void picksTheAgentWithMostFreeCapacity() {
        OptimaOmniRouter.Agent busy = new OptimaOmniRouter.Agent(UserInfo.getUserId(), 5, 4);
        OptimaOmniRouter.Agent free = new OptimaOmniRouter.Agent('005000000000001AAA', 5, 1);
        OptimaOmniRouter.Agent full = new OptimaOmniRouter.Agent('005000000000002AAA', 3, 3);
        Assert.areEqual(free, OptimaOmniRouter.mostAvailable(new List<OptimaOmniRouter.Agent>{ busy, free, full }));
        Assert.isNull(OptimaOmniRouter.mostAvailable(new List<OptimaOmniRouter.Agent>{ full }), 'Nobody with room');
        Assert.isNull(OptimaOmniRouter.mostAvailable(new List<OptimaOmniRouter.Agent>()));
    }

    @IsTest
    static void queuedApplicationPublishesARouteRequest() {
        ApplicationForm app = new ApplicationForm(Status__c = 'In Progress');
        Database.insert(app, AccessLevel.SYSTEM_MODE);
        Test.startTest();
        Database.update(new ApplicationForm(Id = app.Id, Status__c = 'Submitted'), AccessLevel.SYSTEM_MODE);
        Test.getEventBus().deliver();
        Test.stopTest();
        Assert.areEqual(OptimaRouting.queueId(OptimaRouting.REVIEW_QUEUE),
            [SELECT OwnerId FROM ApplicationForm WHERE Id = :app.Id].OwnerId, 'Queued for review');
        // Nobody is online in a test, so nothing is pushed and the application stays in the queue.
        Assert.areEqual(0, OptimaOmniRouter.pushWaiting());
    }

    @IsTest
    static void schedulesTheSweep() {
        Test.startTest();
        OptimaOmniRouter.scheduleEveryTenMinutes();
        Test.stopTest();
        Assert.areEqual(6, [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name LIKE 'Optima Omni router%']);
        new OptimaOmniRouter().execute(null);
    }
}
