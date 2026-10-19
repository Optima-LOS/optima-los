trigger ApplicationFormTrigger on Application_Form__c (after insert, after update) {
    ApplicationFormSlackNotifier.handle(Trigger.new, Trigger.oldMap);
}
