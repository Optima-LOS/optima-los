@IsTest
private class OptimaApplicationOwnerTest {

    @TestSetup
    static void setup() {
        User officer;
        System.runAs(new User(Id = UserInfo.getUserId())) {
            officer = new User(
                Alias = 'ownoff', Email = 'owner.officer@example.com', EmailEncodingKey = 'UTF-8', LastName = 'Officer',
                LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/El_Salvador',
                ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1].Id,
                UserName = 'optima.ownoff.' + Datetime.now().getTime() + '@example.com'
            );
            insert officer;
            OptimaTestDataFactory.grantLendingLicenses(new Set<Id>{ officer.Id });
            List<PermissionSetAssignment> psa = new List<PermissionSetAssignment>();
            for (PermissionSet ps : [SELECT Id FROM PermissionSet WHERE Name IN ('Optima_Loan_Officer', 'Optima_Loan_Agent_Access')]) {
                psa.add(new PermissionSetAssignment(AssigneeId = officer.Id, PermissionSetId = ps.Id));
            }
            insert psa;
        }
        Database.insert(new ApplicationForm(Status__c = 'Under Review', Product_Name__c = 'Owner Loan', OwnerId = officer.Id),
            AccessLevel.SYSTEM_MODE);
    }

    private static User officer() {
        return [SELECT Id FROM User WHERE Email = 'owner.officer@example.com' LIMIT 1];
    }

    private static ApplicationForm app() {
        return [SELECT Id, OwnerId FROM ApplicationForm WHERE Product_Name__c = 'Owner Loan' WITH SYSTEM_MODE];
    }

    @IsTest
    static void officerHandsTheApplicationToAQueue() {
        Id queue = [SELECT Id FROM Group WHERE Type = 'Queue' AND DeveloperName = 'Optima_Loan_Review'].Id;
        ApplicationForm a = app();
        System.runAs(officer()) {
            List<OptimaApplicationRecordController.OwnerOption> options = OptimaApplicationRecordController.getOwnerOptions();
            Set<Id> ids = new Set<Id>();
            for (OptimaApplicationRecordController.OwnerOption o : options) {
                ids.add(o.id);
            }
            Assert.isTrue(ids.contains(queue), 'queues offered');
            Assert.isTrue(ids.contains(officer().Id), 'officers offered');

            OptimaApplicationRecordController.Result same = OptimaApplicationRecordController.changeOwner(a.Id, officer().Id, null);
            Assert.isFalse(same.success, 'already the owner');
            OptimaApplicationRecordController.Result bad = OptimaApplicationRecordController.changeOwner(a.Id, UserInfo.getOrganizationId(), null);
            Assert.isFalse(bad.success, 'only offered owners');

            OptimaApplicationRecordController.Result ok = OptimaApplicationRecordController.changeOwner(a.Id, queue, 'Going on leave');
            Assert.isTrue(ok.success, ok.message);
        }
        Assert.areEqual(queue, app().OwnerId);
        Application_Review__c log = [SELECT Action__c, Comments__c, Reviewed_By__c FROM Application_Review__c WHERE Application__c = :a.Id];
        Assert.areEqual('Owner Changed', log.Action__c);
        Assert.isTrue(log.Comments__c.contains('Going on leave'), log.Comments__c);
        Assert.areEqual(officer().Id, log.Reviewed_By__c);
    }

    @IsTest
    static void othersCannotChangeTheOwner() {
        Id appId = app().Id;
        Id officerId = officer().Id;
        User viewer;
        System.runAs(new User(Id = UserInfo.getUserId())) {
            viewer = new User(
                Alias = 'ownview', Email = 'owner.viewer@example.com', EmailEncodingKey = 'UTF-8', LastName = 'Viewer',
                LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/El_Salvador',
                ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1].Id,
                UserName = 'optima.ownview.' + Datetime.now().getTime() + '@example.com'
            );
            insert viewer;
        }
        System.runAs(viewer) {
            Assert.isFalse(OptimaApplicationRecordController.changeOwner(appId, officerId, null).success);
        }
    }
}