@IsTest
private class OptimaProductDocumentAdminTest {

    @TestSetup
    static void setup() {
        OptimaTestDataFactory.createCatalog();
    }

    private static Product2 loan() {
        return [SELECT Id FROM Product2 WHERE ProductCode = :OptimaTestDataFactory.LOAN_CODE LIMIT 1];
    }

    private static OptimaProductDocumentAdmin.RuleInput rule(String name, List<String> fields) {
        OptimaProductDocumentAdmin.RuleInput r = new OptimaProductDocumentAdmin.RuleInput();
        r.name = name;
        r.fields = fields;
        r.mismatchReason = name + ' failed';
        r.mustPass = true;
        r.active = true;
        return r;
    }

    @IsTest
    static void addsDocumentWithChecks() {
        OptimaProductDocumentAdmin.DocumentInput input = new OptimaProductDocumentAdmin.DocumentInput();
        input.productId = loan().Id;
        input.name = 'Tax return (last year)';
        input.nameEs = 'Declaración de renta';
        input.required = true;
        input.rules = new List<OptimaProductDocumentAdmin.RuleInput>{
            rule('Name matches', new List<String>{ 'FirstName', 'LastName' }),
            rule('Signed and stamped', new List<String>())
        };
        Id docId = OptimaProductDocumentAdmin.saveDocument(JSON.serialize(input));

        Product_Document__c doc = [SELECT Document_Code__c, Required__c, Active__c, Sort_Order__c, Name_ES__c,
            (SELECT Name, Compare_With__c FROM Verification_Rules__r ORDER BY Sort_Order__c)
            FROM Product_Document__c WHERE Id = :docId];
        Assert.areEqual('Tax_return_last_year', doc.Document_Code__c, 'Code is made from the name');
        Assert.isTrue(doc.Required__c);
        Assert.isTrue(doc.Active__c);
        Assert.areEqual(60, doc.Sort_Order__c, 'Added after the existing documents');
        Assert.areEqual(2, doc.Verification_Rules__r.size());
        Assert.areEqual('FirstName;LastName', doc.Verification_Rules__r[0].Compare_With__c);
        Assert.isNull(doc.Verification_Rules__r[1].Compare_With__c, 'Visual check has no fields');
    }

    @IsTest
    static void editReplacesChecks() {
        Product_Document__c front = [SELECT Id FROM Product_Document__c WHERE Product__c = :loan().Id AND Document_Code__c = 'DUI_Front'];
        insert new List<Document_Verification_Rule__c>{
            new Document_Verification_Rule__c(Product_Document__c = front.Id, Name = 'Old A', Compare_With__c = 'FirstName'),
            new Document_Verification_Rule__c(Product_Document__c = front.Id, Name = 'Old B', Compare_With__c = 'BirthDate')
        };
        Document_Verification_Rule__c keep = [SELECT Id FROM Document_Verification_Rule__c WHERE Name = 'Old A'];

        OptimaProductDocumentAdmin.DocumentInput input = new OptimaProductDocumentAdmin.DocumentInput();
        input.id = front.Id;
        input.name = 'ID document (front)';
        input.code = 'DUI_Front';
        input.required = false;
        OptimaProductDocumentAdmin.RuleInput kept = rule('Name matches', new List<String>{ 'FirstName', 'LastName' });
        kept.id = keep.Id;
        input.rules = new List<OptimaProductDocumentAdmin.RuleInput>{ kept };
        OptimaProductDocumentAdmin.saveDocument(JSON.serialize(input));

        List<Document_Verification_Rule__c> rules = [SELECT Id, Name FROM Document_Verification_Rule__c WHERE Product_Document__c = :front.Id];
        Assert.areEqual(1, rules.size(), 'Removed check is deleted');
        Assert.areEqual(keep.Id, rules[0].Id, 'Existing check is updated in place');
        Assert.areEqual('Name matches', rules[0].Name);
        Assert.isFalse([SELECT Required__c FROM Product_Document__c WHERE Id = :front.Id].Required__c);
    }

    @IsTest
    static void rejectsDuplicateCodeAndMissingName() {
        OptimaProductDocumentAdmin.DocumentInput input = new OptimaProductDocumentAdmin.DocumentInput();
        input.productId = loan().Id;
        input.name = 'Another ID';
        input.code = 'DUI_Front';
        try {
            OptimaProductDocumentAdmin.saveDocument(JSON.serialize(input));
            Assert.fail('Duplicate code');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('DUI_Front'), e.getMessage());
        }
        input.name = ' ';
        try {
            OptimaProductDocumentAdmin.saveDocument(JSON.serialize(input));
            Assert.fail('Missing name');
        } catch (AuraHandledException e) {
            Assert.areEqual('Enter the document name.', e.getMessage());
        }
    }

    @IsTest
    static void togglesMovesAndDeletes() {
        Id productId = loan().Id;
        List<Product_Document__c> docs = [SELECT Id, Document_Code__c FROM Product_Document__c
            WHERE Product__c = :productId ORDER BY Sort_Order__c];
        Product_Document__c second = docs[1];

        OptimaProductDocumentAdmin.setRequired(second.Id, false);
        OptimaProductDocumentAdmin.setActive(second.Id, false);
        Product_Document__c after = [SELECT Required__c, Active__c FROM Product_Document__c WHERE Id = :second.Id];
        Assert.isFalse(after.Required__c);
        Assert.isFalse(after.Active__c);
        OptimaProductDocumentAdmin.setActive(second.Id, true);

        OptimaProductDocumentAdmin.move(second.Id, -1);
        List<Product_Document__c> reordered = [SELECT Id FROM Product_Document__c WHERE Product__c = :productId ORDER BY Sort_Order__c];
        Assert.areEqual(second.Id, reordered[0].Id, 'Moved to the top');

        OptimaProductDocumentAdmin.deleteDocument(second.Id);
        Assert.areEqual(0, [SELECT COUNT() FROM Product_Document__c WHERE Id = :second.Id]);
    }

    @IsTest
    static void documentInUseCannotBeDeleted() {
        Product_Document__c front = [SELECT Id FROM Product_Document__c WHERE Product__c = :loan().Id AND Document_Code__c = 'DUI_Front'];
        ApplicationForm app = new ApplicationForm(Status__c = 'Submitted', Product__c = loan().Id);
        insert app;
        Database.insert(new DocumentChecklistItem(Name = 'ID document (front)', ParentRecordId = app.Id,
            Product_Document__c = front.Id, Status = 'Pending'), AccessLevel.SYSTEM_MODE);
        try {
            OptimaProductDocumentAdmin.deleteDocument(front.Id);
            Assert.fail('In use');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('Deactivate'), e.getMessage());
        }
    }

    @IsTest
    static void productViewCarriesRulesAndOptions() {
        OptimaProductRecordController.ProductView v = OptimaProductRecordController.getProduct(loan().Id);
        Assert.isFalse(v.compareOptions.isEmpty());
        Assert.areEqual('First Name', v.compareOptions[0].label);
        Assert.isNotNull(v.documents[0].rules);
        Assert.areEqual(0, v.documents[0].usedCount);
        Assert.areEqual('Tax_Return_2025', OptimaProductDocumentAdmin.codeFrom('  Tax Return 2025! '));
    }

    @IsTest
    static void spanishUserGetsSpanishValidation() {
        OptimaLosI18n.languageOverride = 'es';
        OptimaProductDocumentAdmin.DocumentInput input = new OptimaProductDocumentAdmin.DocumentInput();
        input.productId = loan().Id;
        input.name = ' ';
        try {
            OptimaProductDocumentAdmin.saveDocument(JSON.serialize(input));
            Assert.fail('Missing name');
        } catch (AuraHandledException e) {
            Assert.areEqual('Ingrese el nombre del documento.', e.getMessage());
        }
    }
}
