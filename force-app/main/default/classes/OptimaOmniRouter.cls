/**
 * Optima's own Omni-Channel push for loan applications.
 * Salesforce's queue routing engine only offers work to agents with the Service Cloud User licence
 * (one in this org), but work pushed straight to an agent (AgentWork) doesn't need it. So for each
 * application waiting in the Loan Review or Manager Approval queue we pick an available member of
 * that queue (online with the "Available for Applications" status and with spare capacity, most free
 * capacity first) and push it to them. They accept it in the Omni-Channel widget and become the owner.
 *
 * Runs after an application is queued (Optima_Route_Request__e, as an internal user) and every
 * 10 minutes (scheduled), so work that arrived while nobody was available is offered later.
 */
public without sharing class OptimaOmniRouter implements Schedulable {

    public static final String CHANNEL = 'Optima_Loan_Applications';
    public static final String AVAILABLE_STATUS = 'Optima_Available_Applications';
    private static final Set<String> OPEN_WORK = new Set<String>{ 'Assigned', 'Opened' };
    private static final Set<String> ROUTED_STATUSES = new Set<String>{
        'Submitted', 'Under Review', 'More Information Required', 'Pending Manager Approval'
    };

    public void execute(SchedulableContext context) {
        pushWaiting();
    }

    /** One agent who can take work: free capacity = configured capacity minus open pushed work. */
    public class Agent {
        public Id userId;
        public Integer capacity;
        public Integer load;
        public Agent(Id userId, Integer capacity, Integer load) {
            this.userId = userId;
            this.capacity = capacity;
            this.load = load;
        }
        public Integer free() {
            return capacity - load;
        }
    }

    /** Publishes a route request (used from the application trigger, which may run as a website guest). */
    public static void requestRouting(List<ApplicationForm> forms, Map<Id, ApplicationForm> oldMap) {
        if (oldMap == null) {
            return;
        }
        Set<Id> queues = new Set<Id>{ OptimaRouting.queueId(OptimaRouting.REVIEW_QUEUE), OptimaRouting.queueId(OptimaRouting.MANAGER_QUEUE) };
        queues.remove(null);
        List<Optima_Route_Request__e> events = new List<Optima_Route_Request__e>();
        for (ApplicationForm form : forms) {
            ApplicationForm before = oldMap.get(form.Id);
            if (queues.contains(form.OwnerId) && (before == null || before.OwnerId != form.OwnerId)) {
                events.add(new Optima_Route_Request__e(Application_Id__c = form.Id));
            }
        }
        if (!events.isEmpty()) {
            for (Database.SaveResult r : EventBus.publish(events)) {
                if (!r.isSuccess()) {
                    System.debug(LoggingLevel.ERROR, 'Route request not published: ' + r.getErrors());
                }
            }
        }
    }

    /** Pushes every waiting application it can. Returns how many were pushed. */
    public static Integer pushWaiting() {
        List<ServiceChannel> channels = [SELECT Id FROM ServiceChannel WHERE DeveloperName = :CHANNEL WITH SYSTEM_MODE];
        Id reviewQueue = OptimaRouting.queueId(OptimaRouting.REVIEW_QUEUE);
        Id managerQueue = OptimaRouting.queueId(OptimaRouting.MANAGER_QUEUE);
        if (channels.isEmpty() || reviewQueue == null || managerQueue == null) {
            return 0;
        }
        Id channelId = channels[0].Id;
        Set<Id> queueIds = new Set<Id>{ reviewQueue, managerQueue };

        // Waiting applications, oldest first, not already offered to someone.
        Set<Id> alreadyOffered = new Set<Id>();
        List<ApplicationForm> waiting = [
            SELECT Id, OwnerId FROM ApplicationForm
            WHERE OwnerId IN :queueIds AND Status__c IN :ROUTED_STATUSES
            WITH SYSTEM_MODE
            ORDER BY Submitted_Date__c ASC NULLS LAST, CreatedDate ASC
            LIMIT 100
        ];
        if (waiting.isEmpty()) {
            return 0;
        }
        Set<Id> waitingIds = new Map<Id, ApplicationForm>(waiting).keySet();
        for (AgentWork w : [
            SELECT WorkItemId FROM AgentWork WHERE WorkItemId IN :waitingIds AND Status IN :OPEN_WORK WITH SYSTEM_MODE
        ]) {
            alreadyOffered.add(w.WorkItemId);
        }

        // Queue members.
        Map<Id, Set<Id>> membersByQueue = new Map<Id, Set<Id>>{ reviewQueue => new Set<Id>(), managerQueue => new Set<Id>() };
        Set<Id> allMembers = new Set<Id>();
        for (GroupMember m : [SELECT GroupId, UserOrGroupId FROM GroupMember WHERE GroupId IN :queueIds WITH SYSTEM_MODE]) {
            if (m.UserOrGroupId.getSObjectType() == User.SObjectType) {
                membersByQueue.get(m.GroupId).add(m.UserOrGroupId);
                allMembers.add(m.UserOrGroupId);
            }
        }

        // Who is online and available for applications, and how much they already have.
        Map<Id, Agent> agents = new Map<Id, Agent>();
        for (UserServicePresence p : [
            SELECT UserId, ConfiguredCapacity FROM UserServicePresence
            WHERE IsCurrentState = true AND ServicePresenceStatus.DeveloperName = :AVAILABLE_STATUS AND UserId IN :allMembers
            WITH SYSTEM_MODE
        ]) {
            agents.put(p.UserId, new Agent(p.UserId, p.ConfiguredCapacity == null ? 5 : p.ConfiguredCapacity, 0));
        }
        if (agents.isEmpty()) {
            return 0;
        }
        for (AggregateResult ar : [
            SELECT UserId u, COUNT(Id) n FROM AgentWork
            WHERE UserId IN :agents.keySet() AND Status IN :OPEN_WORK AND ServiceChannelId = :channelId
            WITH SYSTEM_MODE
            GROUP BY UserId
        ]) {
            agents.get((Id) ar.get('u')).load = (Integer) ar.get('n');
        }

        List<AgentWork> pushes = new List<AgentWork>();
        for (ApplicationForm app : waiting) {
            if (alreadyOffered.contains(app.Id)) {
                continue;
            }
            List<Agent> candidates = new List<Agent>();
            for (Id userId : membersByQueue.get(app.OwnerId)) {
                if (agents.containsKey(userId)) {
                    candidates.add(agents.get(userId));
                }
            }
            Agent chosen = mostAvailable(candidates);
            if (chosen == null) {
                continue;
            }
            chosen.load++;
            pushes.add(new AgentWork(WorkItemId = app.Id, UserId = chosen.userId, ServiceChannelId = channelId));
        }

        Integer pushed = 0;
        for (Database.SaveResult r : Database.insert(pushes, false)) {
            if (r.isSuccess()) {
                pushed++;
            } else {
                System.debug(LoggingLevel.WARN, 'Optima Omni push skipped: ' + r.getErrors()[0].getMessage());
            }
        }
        return pushed;
    }

    /** The agent with the most free capacity; null when nobody has room. */
    @TestVisible
    private static Agent mostAvailable(List<Agent> candidates) {
        Agent best;
        for (Agent a : candidates) {
            if (a.free() > 0 && (best == null || a.free() > best.free())) {
                best = a;
            }
        }
        return best;
    }

    /** Schedules the sweep every 10 minutes (run once from anonymous Apex). */
    public static void scheduleEveryTenMinutes() {
        for (Integer minute = 0; minute < 60; minute += 10) {
            String name = 'Optima Omni router :' + String.valueOf(minute).leftPad(2, '0');
            if ([SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :name] == 0) {
                System.schedule(name, '0 ' + minute + ' * * * ?', new OptimaOmniRouter());
            }
        }
    }
}
