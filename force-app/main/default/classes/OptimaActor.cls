/**
 * The person a loan change is made for. Normally the signed-in user; when Optima Copilot acts
 * from Slack (running as the integration user), the Salesforce user matched to the Slack member.
 * Review decisions, ownership, audit entries and Slack messages all read the actor from here.
 */
public with sharing class OptimaActor {

    private static User acting;

    /** Makes every following change in this transaction count as this user's. */
    public static void actAs(User user) {
        acting = user;
    }

    public static void clear() {
        acting = null;
    }

    public static Boolean isActing() {
        return acting != null;
    }

    public static Id id() {
        return acting != null ? acting.Id : UserInfo.getUserId();
    }

    public static String name() {
        return acting != null ? acting.Name : UserInfo.getName();
    }

    public static String firstName() {
        return acting != null ? acting.FirstName : UserInfo.getFirstName();
    }

    /** Whether the actor holds a custom permission (through any assigned permission set). */
    public static Boolean hasPermission(String permission) {
        return acting == null ? FeatureManagement.checkPermission(permission) : userHasPermission(acting.Id, permission);
    }

    public static Boolean userHasPermission(Id userId, String permission) {
        List<CustomPermission> perms = [SELECT Id FROM CustomPermission WHERE DeveloperName = :permission WITH SYSTEM_MODE LIMIT 1];
        if (perms.isEmpty()) {
            return false;
        }
        Set<Id> grantingSets = new Set<Id>();
        for (SetupEntityAccess sea : [SELECT ParentId FROM SetupEntityAccess WHERE SetupEntityId = :perms[0].Id WITH SYSTEM_MODE]) {
            grantingSets.add(sea.ParentId);
        }
        return [
            SELECT COUNT() FROM PermissionSetAssignment
            WHERE AssigneeId = :userId AND PermissionSetId IN :grantingSets
            WITH SYSTEM_MODE
        ] > 0;
    }
}