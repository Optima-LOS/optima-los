trigger OptimaApplicationFormTrigger on ApplicationForm (before insert, before update, after insert, after update) {
    if (Trigger.isBefore) {
        OptimaApplicationFormSync.beforeSave(Trigger.new);
        OptimaRouting.route(Trigger.new, Trigger.oldMap);
        return;
    }
    OptimaApplicationFormSync.afterSave(Trigger.new, Trigger.oldMap);
    OptimaOmniRouter.requestRouting(Trigger.new, Trigger.oldMap);
    OptimaMoreInfoNotifier.handle(Trigger.new, Trigger.oldMap);
    OptimaDecisionNotifier.handle(Trigger.new, Trigger.oldMap);
    ApplicationFormSlackNotifier.handle(Trigger.new, Trigger.oldMap);
    OptimaSlackDm.handleApplications(Trigger.new, Trigger.oldMap);
    OptimaSlackHome.requestRefresh(Trigger.new, Trigger.oldMap);
    OptimaCustomerService.handle(Trigger.new, Trigger.oldMap);
}