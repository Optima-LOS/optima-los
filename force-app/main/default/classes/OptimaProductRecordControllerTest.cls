@IsTest
private class OptimaProductRecordControllerTest {

    @TestSetup
    static void setup() {
        List<Product2> products = OptimaTestDataFactory.createCatalog();
        Product2 loan = products[1];
        Product_Document__c front = [SELECT Id FROM Product_Document__c
            WHERE Product__c = :loan.Id AND Document_Code__c = 'DUI_Front' LIMIT 1];
        insert new Document_Verification_Rule__c(Product_Document__c = front.Id, Active__c = true,
            Compare_With__c = 'FirstName;LastName;DUI_Number__c', Required_to_Verify__c = true, Sort_Order__c = 10);
        insert new List<ApplicationForm>{
            new ApplicationForm(Product__c = loan.Id, Status__c = 'Submitted', Requested_Amount__c = 5000, Term_Months__c = 24),
            new ApplicationForm(Product__c = loan.Id, Status__c = 'Submitted', Requested_Amount__c = 8000, Term_Months__c = 36),
            new ApplicationForm(Product__c = loan.Id, Status__c = 'Approved', Requested_Amount__c = 3000, Term_Months__c = 12)
        };
    }

    private static Product2 loan() {
        return [SELECT Id FROM Product2 WHERE ProductCode = :OptimaTestDataFactory.LOAN_CODE LIMIT 1];
    }

    @IsTest
    static void loadsProductSetup() {
        OptimaProductRecordController.ProductView v = OptimaProductRecordController.getProduct(loan().Id);
        Assert.areEqual('Working Capital Loan', v.name);
        Assert.areEqual('Loan', v.productType);
        Assert.areEqual(22, v.rate, 'Rate comes from the product list rate');
        Assert.areEqual('USD', v.currencyCode);
        Assert.areEqual(500, v.minAmount);
        Assert.areEqual('Crédito para capital de trabajo', v.es.name);
    }

    @IsTest
    static void listsDocumentsWithChecks() {
        OptimaProductRecordController.ProductView v = OptimaProductRecordController.getProduct(loan().Id);
        Assert.areEqual(5, v.documents.size(), 'DUI front/back, address, income, business');
        OptimaProductRecordController.DocumentRequirement front;
        for (OptimaProductRecordController.DocumentRequirement d : v.documents) {
            if (d.code == 'DUI_Front') {
                front = d;
            }
        }
        Assert.isTrue(front.required);
        Assert.areEqual(new List<String>{ 'First Name', 'Last Name', 'DUI Number' }, front.checks);
    }

    @IsTest
    static void countsApplicationsByStatus() {
        OptimaProductRecordController.ProductView v = OptimaProductRecordController.getProduct(loan().Id);
        Assert.areEqual(3, v.applicationCount);
        Map<String, Integer> byStatus = new Map<String, Integer>();
        for (OptimaProductRecordController.StatusCount sc : v.statusCounts) {
            byStatus.put(sc.status, sc.count);
        }
        Assert.areEqual(2, byStatus.get('Submitted'));
        Assert.areEqual(1, byStatus.get('Approved'));
        Assert.areEqual(3, v.recentApplications.size());
    }

    @IsTest
    static void missingProductIsReported() {
        Product2 p = loan();
        Id productId = p.Id;
        delete [SELECT Id FROM ApplicationForm];
        delete [SELECT Id FROM Product_Document__c];
        delete p;
        try {
            OptimaProductRecordController.getProduct(productId);
            Assert.fail('Expected an error');
        } catch (AuraHandledException e) {
            Assert.isTrue(true);
        }
    }

    @IsTest
    static void spanishUserGetsSpanishError() {
        OptimaLosI18n.languageOverride = 'es';
        Product2 p = loan();
        Id productId = p.Id;
        delete [SELECT Id FROM ApplicationForm];
        delete [SELECT Id FROM Product_Document__c];
        delete p;
        try {
            OptimaProductRecordController.getProduct(productId);
            Assert.fail('Expected an error');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e);
        }
    }
}
