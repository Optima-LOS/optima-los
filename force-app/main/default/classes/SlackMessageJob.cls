/**
 * Sends Slack notifications asynchronously. Use SlackNotificationService.notify()
 * rather than enqueueing this directly.
 */
public with sharing class SlackMessageJob implements Queueable, Database.AllowsCallouts {

    // 10 callouts x 10s timeout stays under the 120s cumulative callout limit.
    @TestVisible private static final Integer MAX_PER_JOB = 10;

    private final List<SlackNotificationService.Notification> notifications;

    public SlackMessageJob(List<SlackNotificationService.Notification> notifications) {
        this.notifications = notifications == null
            ? new List<SlackNotificationService.Notification>()
            : notifications;
    }

    public void execute(QueueableContext context) {
        List<SlackNotificationService.Notification> remaining =
            new List<SlackNotificationService.Notification>();

        for (Integer i = 0; i < notifications.size(); i++) {
            if (i < MAX_PER_JOB) {
                // Failures are logged inside sendNow; one failure doesn't stop the rest.
                SlackNotificationService.sendNow(notifications[i]);
            } else {
                remaining.add(notifications[i]);
            }
        }

        // Chain the rest. Chained jobs can't be enqueued in tests.
        if (!remaining.isEmpty() && !Test.isRunningTest()) {
            System.enqueueJob(new SlackMessageJob(remaining));
        }
    }
}
