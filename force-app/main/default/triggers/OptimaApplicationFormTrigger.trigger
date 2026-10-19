trigger OptimaApplicationFormTrigger on ApplicationForm (before insert, before update, after insert, after update) {
    if (Trigger.isBefore) {
        OptimaApplicationFormSync.beforeSave(Trigger.new);
        return;
    }
    OptimaApplicationFormSync.afterSave(Trigger.new, Trigger.oldMap);
    ApplicationFormSlackNotifier.handle(Trigger.new, Trigger.oldMap);
}
