@IsTest
private class OptimaProductAgentServiceTest {

    @TestSetup
    static void setup() {
        Product2 loan = new Product2(Name = 'Seasonal Loan', Name_ES__c = 'Crédito de temporada', ProductCode = 'Loan_Seasonal',
            Family = 'Optima', IsActive = true, Display_on_Portal__c = true, Portal_Product_Type__c = 'Loan',
            Tagline__c = 'Stock up for the season', Tagline_ES__c = 'Abastece tu negocio',
            Description = 'Working capital for peak seasons.', Description_ES__c = 'Capital de trabajo para temporadas altas.',
            Benefits__c = 'Agile process', Requirements__c = 'Over 21 years old', Requirements_ES__c = 'Ser mayor de 21 años',
            Min_Amount__c = 300, Max_Amount__c = 10000, Min_Term_Months__c = 1, Max_Term_Months__c = 6,
            Min_Age__c = 21, Portal_Sort_Order__c = 1);
        Product2 savings = new Product2(Name = 'Electronic Savings Account', Name_ES__c = 'Cuenta de ahorro electrónico',
            ProductCode = 'Savings_Electronic', Family = 'Optima', IsActive = true, Display_on_Portal__c = true,
            Portal_Product_Type__c = 'Savings', Min_Amount__c = 5, Portal_Sort_Order__c = 2);
        Database.insert(new List<Product2>{ loan, savings }, AccessLevel.SYSTEM_MODE);
        OptimaProductCatalog.assign(new Map<Id, String>{ loan.Id => 'Business', savings.Id => 'Personal' },
            new Map<Id, Decimal>{ loan.Id => 30 });
        Database.insert(new List<Product_Document__c>{
            new Product_Document__c(Name = 'ID document (front)', Product__c = loan.Id, Name_EN__c = 'ID document (front)',
                Name_ES__c = 'Documento de identidad (frente)', Required__c = true, Active__c = true, Sort_Order__c = 1),
            new Product_Document__c(Name = 'Proof of address', Product__c = loan.Id, Name_EN__c = 'Proof of address',
                Name_ES__c = 'Comprobante de domicilio', Required__c = false, Active__c = true, Sort_Order__c = 2)
        }, AccessLevel.SYSTEM_MODE);
    }

    @IsTest
    static void listsProductsInBothLanguages() {
        OptimaListProductsAction.Request r = new OptimaListProductsAction.Request();
        r.language = 'en';
        String en = OptimaListProductsAction.run(new List<OptimaListProductsAction.Request>{ r })[0].products;
        Assert.isTrue(en.contains('Seasonal Loan') && en.contains('Rate from 30'), en);
        Assert.isTrue(en.contains('Electronic Savings Account') && en.contains('Opening deposit from $5'), en);

        r.language = 'es';
        r.productType = 'creditos';
        String es = OptimaListProductsAction.run(new List<OptimaListProductsAction.Request>{ r })[0].products;
        Assert.isTrue(es.contains('Crédito de temporada'), es);
        Assert.isFalse(es.contains('ahorro electrónico'), 'Only loans: ' + es);

        Assert.isTrue(OptimaProductAgentService.listProducts('en', 'Loan', 'Personal').startsWith('No products'));
    }

    @IsTest
    static void detailsIncludeDocuments() {
        OptimaProductDetailsAction.Request r = new OptimaProductDetailsAction.Request();
        r.productName = 'credito de temporada';
        r.language = 'es';
        String es = OptimaProductDetailsAction.run(new List<OptimaProductDetailsAction.Request>{ r })[0].details;
        Assert.isTrue(es.contains('Documento de identidad (frente)'), es);
        Assert.isTrue(es.contains('Comprobante de domicilio (opcional)'), es);
        Assert.isTrue(es.contains('Ser mayor de 21 años'), es);

        String en = OptimaProductAgentService.productDetails('Seasonal', 'en');
        Assert.isTrue(en.contains('Documents to apply') && en.contains('Minimum age: 21'), en);
        Assert.isTrue(OptimaProductAgentService.productDetails('Car loan xyz', 'en').startsWith('I could not find'));
    }

    @IsTest
    static void estimatesPayment() {
        OptimaEstimatePaymentAction.Request r = new OptimaEstimatePaymentAction.Request();
        r.productName = 'Seasonal Loan';
        r.amount = 1200;
        r.termMonths = 6;
        r.language = 'en';
        String est = OptimaEstimatePaymentAction.run(new List<OptimaEstimatePaymentAction.Request>{ r })[0].estimate;
        // 1,200 at 30% a year (2.5% a month) over 6 months = 217.86 a month.
        Assert.isTrue(est.contains('$217.86'), est);

        Assert.isTrue(OptimaProductAgentService.estimatePayment('Seasonal Loan', 50000, 6, 'en').startsWith('The amount must be'));
        Assert.isTrue(OptimaProductAgentService.estimatePayment('Seasonal Loan', 1000, 24, 'es').startsWith('El plazo debe'));
        Assert.isTrue(OptimaProductAgentService.estimatePayment('Seasonal Loan', null, 6, 'en').startsWith('Please give'));
        Assert.isTrue(OptimaProductAgentService.estimatePayment('Electronic Savings Account', 100, 6, 'en').contains('loans only'));
        Assert.isTrue(OptimaProductAgentService.estimatePayment('Nope', 100, 6, 'es').startsWith('No encontré'));
        Assert.areEqual(100.00, OptimaProductAgentService.monthlyPayment(600, 0, 6));
    }
}