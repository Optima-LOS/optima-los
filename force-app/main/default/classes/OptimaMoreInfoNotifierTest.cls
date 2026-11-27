@IsTest
private class OptimaMoreInfoNotifierTest {

    @TestSetup
    static void setup() {
        ApplicationForm app = new ApplicationForm(Status__c = 'Under Review', Product_Name__c = 'Working Capital Loan',
            Preferred_Language__c = 'es', Submitted_Date__c = Datetime.now());
        Database.insert(app, AccessLevel.SYSTEM_MODE);
        Applicant a = new Applicant(FirstName = 'Ana', LastName = 'Lopez', Role = 'Primary Applicant',
            Email = 'ana@example.com', ApplicationFormId = app.Id);
        Database.insert(a, AccessLevel.SYSTEM_MODE);
        Database.update(new ApplicationForm(Id = app.Id, Primary_Applicant__c = a.Id), AccessLevel.SYSTEM_MODE);
        Database.insert(new List<DocumentChecklistItem>{
            new DocumentChecklistItem(Name = 'Proof of income', ParentRecordId = app.Id, IsRequired = true,
                Status = 'Rejected', Comments = 'Blurry photo', Sort_Order__c = 1),
            new DocumentChecklistItem(Name = 'Business evidence', ParentRecordId = app.Id, IsRequired = true,
                Status = 'New', Sort_Order__c = 2),
            new DocumentChecklistItem(Name = 'ID front', ParentRecordId = app.Id, IsRequired = true,
                Status = 'Accepted', Sort_Order__c = 3)
        }, AccessLevel.SYSTEM_MODE);
    }

    private static ApplicationForm app() {
        return [SELECT Id, Name, Access_Token_Hash__c, Link_Sent_Count__c FROM ApplicationForm LIMIT 1];
    }

    @IsTest
    static void requestingInformationEmailsTheApplicantWithANewLink() {
        ApplicationForm before = app();
        OptimaEmailService.sendResultOverride = true;
        Test.startTest();
        Database.update(new ApplicationForm(Id = before.Id, Status__c = 'More Information Required',
            Information_Requested__c = 'Last 3 months of sales records'), AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        ApplicationForm after = app();
        Assert.areNotEqual(before.Access_Token_Hash__c, after.Access_Token_Hash__c, 'A fresh link was issued');
        Assert.areEqual(1, OptimaEmailService.sendAttempts, 'One email to the applicant');
        Assert.areEqual(1, [SELECT COUNT() FROM EmailMessage WHERE RelatedToId = :after.Id AND Status = '3'],
            'The request is on the application timeline');
    }

    @IsTest
    static void emailListsWhatIsNeededInTheApplicantsLanguage() {
        String html = OptimaEmailService.buildMoreInfoHtml('Ana', 'AF-00000001', 'Working Capital Loan',
            'Last 3 months of sales records', new List<String>{ 'Comprobante de ingresos: foto borrosa' },
            'https://example.my.site.com/OptimaPoC/applicationform?token=x', true);
        Assert.isTrue(html.contains('Necesitamos') || html.contains('necesitamos'), 'Spanish copy');
        Assert.isTrue(html.contains('Last 3 months of sales records'));
        Assert.isTrue(html.contains('Comprobante de ingresos: foto borrosa'));
        Assert.isTrue(html.contains('Actualizar mi solicitud'));
    }

    @IsTest
    static void nothingIsSentForOtherStatuses() {
        Assert.areEqual(0, OptimaMoreInfoNotifier.send(new Set<Id>{ app().Id }), 'Still Under Review');
    }

    @IsTest
    static void applicantCanRemoveARejectedDocument() {
        ApplicationForm a = app();
        Database.update(new ApplicationForm(Id = a.Id, Status__c = 'More Information Required'), AccessLevel.SYSTEM_MODE);
        ApplicationForm withToken = new ApplicationForm(Id = a.Id, Link_Sent_Count__c = 0);
        String token = OptimaTokenService.applyNewToken(withToken);
        Database.update(withToken, AccessLevel.SYSTEM_MODE);

        ContentVersion v = new ContentVersion(Title = 'income', PathOnClient = 'income.jpg', VersionData = Blob.valueOf('x'));
        insert v;
        Id fileId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :v.Id].ContentDocumentId;
        DocumentChecklistItem rejected = [SELECT Id FROM DocumentChecklistItem WHERE Status = 'Rejected' LIMIT 1];
        Database.update(new DocumentChecklistItem(Id = rejected.Id, Content_Document_Id__c = fileId, File_Name__c = 'income.jpg'),
            AccessLevel.SYSTEM_MODE);

        OptimaPortalModels.DocumentDTO dto = OptimaPortalService.removeDocument(token, rejected.Id);
        Assert.areEqual('Pending', dto.status, 'Back to "to upload"');
        Assert.isNull(dto.fileName);
        Assert.areEqual(0, [SELECT COUNT() FROM ContentDocument WHERE Id = :fileId], 'Old file deleted');
    }

    @IsTest
    static void applicantCanUploadOverAnOldFile() {
        ApplicationForm a = app();
        Database.update(new ApplicationForm(Id = a.Id, Status__c = 'More Information Required'), AccessLevel.SYSTEM_MODE);
        ApplicationForm withToken = new ApplicationForm(Id = a.Id, Link_Sent_Count__c = 0);
        String token = OptimaTokenService.applyNewToken(withToken);
        Database.update(withToken, AccessLevel.SYSTEM_MODE);

        // The rejected document still has its first file linked to the checklist item.
        DocumentChecklistItem rejected = [SELECT Id FROM DocumentChecklistItem WHERE Status = 'Rejected' LIMIT 1];
        ContentVersion old = new ContentVersion(Title = 'old', PathOnClient = 'old.jpg', VersionData = Blob.valueOf('x'),
            FirstPublishLocationId = rejected.Id);
        insert old;

        String jpeg = EncodingUtil.base64Encode(EncodingUtil.convertFromHex('FFD8FFE000104A46494600010100000100010000FFD9'));
        OptimaPortalModels.DocumentDTO dto = OptimaPortalService.uploadDocument(token, rejected.Id, 'new.jpg', jpeg, 'image/jpeg');
        Assert.areEqual('Uploaded', dto.status);
        Assert.areEqual('new.jpg', dto.fileName);
        Assert.areEqual(1, [SELECT COUNT() FROM ContentDocumentLink WHERE LinkedEntityId = :rejected.Id], 'Only the new file');
    }

    @IsTest
    static void websiteShowsTheRequestAndReasons() {
        ApplicationForm a = app();
        Database.update(new ApplicationForm(Id = a.Id, Status__c = 'More Information Required',
            Information_Requested__c = 'Sales records'), AccessLevel.SYSTEM_MODE);
        ApplicationForm withToken = new ApplicationForm(Id = a.Id, Link_Sent_Count__c = 0);
        String token = OptimaTokenService.applyNewToken(withToken);
        Database.update(withToken, AccessLevel.SYSTEM_MODE);

        OptimaPortalModels.ApplicationDTO dto = OptimaPortalService.getApplication(token);
        Assert.isFalse(dto.isSubmitted, 'Applicant can update the application');
        Assert.areEqual('Sales records', dto.informationRequested);
        Boolean sawReason = false;
        for (OptimaPortalModels.DocumentDTO d : dto.documents) {
            if (d.status == 'Rejected') {
                Assert.areEqual('Blurry photo', d.reviewNote);
                sawReason = true;
            } else {
                Assert.isNull(d.reviewNote);
            }
        }
        Assert.isTrue(sawReason);

        Database.update(new ApplicationForm(Id = a.Id, Status__c = 'Pending Manager Approval'), AccessLevel.SYSTEM_MODE);
        Assert.isTrue(OptimaPortalService.getApplication(token).isSubmitted, 'Locked while the manager reviews');
    }
}