/**
 * Submitted applications → customer (Person Account) + Opportunity. Runs as the user in
 * OptimaCustomerRequestTriggerConfig (an internal user who may convert leads).
 */
trigger OptimaCustomerRequestTrigger on Optima_Customer_Request__e (after insert) {
    OptimaCustomerService.handleRequests(Trigger.new);
}