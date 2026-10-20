/**
 * Omni-Channel routing of loan applications. The queues are Omni-routed ("Loan Applications"
 * service channel), so giving the application to a queue makes Omni-Channel offer it to an
 * available member, who becomes the owner on accept.
 * - newly submitted application        -> Loan Review queue (loan officers)
 * - approved for manager review        -> Manager Approval queue (loan managers)
 * An application coming back from "More Information Required" stays with its officer.
 */
public without sharing class OptimaRouting {

    public static final String REVIEW_QUEUE = 'Optima_Loan_Review';
    public static final String MANAGER_QUEUE = 'Optima_Manager_Approval';

    private static final Set<String> NOT_YET_SUBMITTED = new Set<String>{ null, 'Registered', 'In Progress' };
    private static Map<String, Id> queues;

    /** Before update: sets the owner to the right queue when the status moves into a routed stage. */
    public static void route(List<ApplicationForm> forms, Map<Id, ApplicationForm> oldMap) {
        if (oldMap == null) {
            return;
        }
        for (ApplicationForm form : forms) {
            ApplicationForm before = oldMap.get(form.Id);
            if (before == null || form.Status__c == before.Status__c) {
                continue;
            }
            Id target;
            if (form.Status__c == 'Submitted' && NOT_YET_SUBMITTED.contains(before.Status__c)) {
                target = queueId(REVIEW_QUEUE);
            } else if (form.Status__c == 'Pending Manager Approval') {
                target = queueId(MANAGER_QUEUE);
            }
            if (target != null) {
                form.OwnerId = target;
            }
        }
    }

    public static Id queueId(String developerName) {
        if (queues == null) {
            queues = new Map<String, Id>();
            for (Group g : [
                SELECT Id, DeveloperName FROM Group
                WHERE Type = 'Queue' AND DeveloperName IN (:REVIEW_QUEUE, :MANAGER_QUEUE)
                WITH SYSTEM_MODE
            ]) {
                queues.put(g.DeveloperName, g.Id);
            }
        }
        return queues.get(developerName);
    }
}
