@IsTest
private class OptimaAccountRecordControllerTest {

    @IsTest
    static void customerPageShowsProfileApplicationsAndOpportunities() {
        Id personType = [SELECT Id FROM RecordType WHERE SobjectType = 'Account' AND IsPersonType = true LIMIT 1].Id;
        Account customer = new Account(RecordTypeId = personType, FirstName = 'Rosa', LastName = 'Lopez',
            PersonEmail = 'rosa@example.com', PersonMailingCity = 'Santa Tecla', Business_Name__c = 'Pupuseria Rosa',
            Monthly_Income__c = 900);
        Database.insert(customer, AccessLevel.SYSTEM_MODE);
        Database.insert(new List<ApplicationForm>{
            new ApplicationForm(Status__c = 'Approved', Product_Name__c = 'Working Capital', Requested_Amount__c = 3000,
                Approved_Amount__c = 2500, AccountId = customer.Id),
            new ApplicationForm(Status__c = 'Under Review', Product_Name__c = 'Home Improvement', Requested_Amount__c = 5000,
                AccountId = customer.Id)
        }, AccessLevel.SYSTEM_MODE);
        Database.insert(new Opportunity(Name = 'Rosa Lopez – Home Improvement', AccountId = customer.Id, Amount = 5000,
            StageName = 'Under Review', CloseDate = Date.today().addDays(30)), AccessLevel.SYSTEM_MODE);
        Database.insert(new IdentityDocument(Name = '012345678', RelatedLegalEntityId = customer.Id, IdDocumentType = 'Other',
            IssuingAuthority = 'RNPN (DUI)'), AccessLevel.SYSTEM_MODE);

        OptimaAccountRecordController.AccountView v = OptimaAccountRecordController.getAccount(customer.Id);
        Assert.isTrue(v.isPerson);
        Assert.areEqual('Customer', v.segment, 'has an approved loan');
        Assert.areEqual(2500, v.totalApproved);
        Assert.areEqual(2, v.applicationCount);
        Assert.areEqual(1, v.inReview);
        Assert.areEqual(5000, v.openPipeline);
        Assert.areEqual('Pupuseria Rosa', v.businessName);
        Assert.areEqual('DUI', v.documents[0].label);
        Assert.areEqual('••••5678', v.documents[0].masked, 'identity numbers are masked');
        Assert.areEqual(1, v.opportunities.size());
    }

    @IsTest
    static void customer360ShowsCoreAccountsServicesAndNextBestAction() {
        OptimaLosI18n.languageOverride = 'en'; // the assertions check the English text
        Id personType = [SELECT Id FROM RecordType WHERE SobjectType = 'Account' AND IsPersonType = true LIMIT 1].Id;
        Account customer = new Account(RecordTypeId = personType, FirstName = 'María Elena', LastName = 'Hernández López',
            Customer_Since__c = Date.newInstance(2023, 5, 15), Core_Segment__c = 'Microempresa Informal',
            Branch__c = 'Plaza Centro', Monthly_Income__c = 2800);
        Database.insert(customer, AccessLevel.SYSTEM_MODE);
        List<FinancialAccount> core = new List<FinancialAccount>{
            new FinancialAccount(Name = 'Capital de Trabajo PR-100001', FinancialAccountNumber = 'PR-100001', Type = 'Loan',
                Status = 'Active', PrincipalAmount = 1500, TotalOutstandingAmount = 409.05, AmountDue = 141.84,
                Payments_Made__c = 9, Term = 12, Days_Past_Due__c = 0, PaymentDueDate = Date.today().addDays(14),
                OpeningDate = Date.today().addMonths(-10)),
            new FinancialAccount(Name = 'Ahorro Electrónico AH-100001', FinancialAccountNumber = 'AH-100001',
                Type = 'Savings', Status = 'Active', Balance__c = 350),
            new FinancialAccount(Name = 'Depósito a Plazo Fijo DPF-100001', FinancialAccountNumber = 'DPF-100001',
                Type = 'Time Deposit', Status = 'Active', Balance__c = 1000, MaturityDate = Date.today().addMonths(6))
        };
        Database.insert(core, AccessLevel.SYSTEM_MODE);
        List<FinancialAccountParty> parties = new List<FinancialAccountParty>();
        for (FinancialAccount fa : core) {
            parties.add(new FinancialAccountParty(FinancialAccountId = fa.Id, AccountId = customer.Id, Role = 'Owner'));
        }
        Database.insert(parties, AccessLevel.SYSTEM_MODE);
        Database.insert(new Non_Financial_Enrollment__c(Account__c = customer.Id, Service__c = 'Taller de Educación Financiera',
            Status__c = 'Completado'), AccessLevel.SYSTEM_MODE);

        OptimaAccountRecordController.AccountView v = OptimaAccountRecordController.getAccount(customer.Id);
        Assert.isTrue(v.hasCore);
        Assert.areEqual('Customer', v.segment, 'core accounts make a customer');
        Assert.areEqual(2023, v.customerSince.yearGmt());
        Assert.areEqual(1, v.loans.size());
        Assert.areEqual(2, v.deposits.size());
        Assert.areEqual(1, v.services.size());
        Assert.areEqual(409.05, v.loanBalance);
        Assert.areEqual(350, v.savingsBalance);
        Assert.areEqual(1000, v.timeDeposits);
        Assert.areEqual(1759.05, v.totalRelationship);
        Assert.areEqual('Renovación Capital de Trabajo', v.nextBestAction, '9 of 12 paid, no arrears');
        Assert.areEqual('Plaza Centro', v.branch);
        Assert.areEqual(5.1, v.paymentLoad, 'installments as % of monthly sales');
        Assert.isTrue(v.alerts.isEmpty(), 'nothing late or due this week');
        Assert.isTrue(v.timeline[0].upcoming, 'the time deposit maturity is upcoming, so it sorts first');
        Assert.areEqual('Became an Optima customer', v.timeline[v.timeline.size() - 1].title, 'oldest event last');

        Id taskId = OptimaAccountRecordController.createFollowUpTask(customer.Id, v.nextBestAction, v.nextBestActionReason);
        Task t = [SELECT Subject, WhatId, ActivityDate FROM Task WHERE Id = :taskId];
        Assert.areEqual('Ofrecer: Renovación Capital de Trabajo', t.Subject);
        Assert.areEqual(customer.Id, t.WhatId);
        Assert.areEqual(Date.today().addDays(3), t.ActivityDate);
    }

    @IsTest
    static void customer360AlertsForLateAndDuePayments() {
        OptimaLosI18n.languageOverride = 'en'; // the assertions check the English text
        Id personType = [SELECT Id FROM RecordType WHERE SobjectType = 'Account' AND IsPersonType = true LIMIT 1].Id;
        Account customer = new Account(RecordTypeId = personType, FirstName = 'Nelson', LastName = 'Ayala');
        Database.insert(customer, AccessLevel.SYSTEM_MODE);
        List<FinancialAccount> core = new List<FinancialAccount>{
            new FinancialAccount(Name = 'Capital de Trabajo PR-1', FinancialAccountNumber = 'PR-1', Type = 'Loan',
                Status = 'Delinquent', AmountDue = 211.48, Days_Past_Due__c = 75, Term = 24, Payments_Made__c = 15),
            new FinancialAccount(Name = 'Capital de Trabajo PR-2', FinancialAccountNumber = 'PR-2', Type = 'Loan',
                Status = 'Active', AmountDue = 100, Days_Past_Due__c = 0, PaymentDueDate = Date.today().addDays(3)),
            new FinancialAccount(Name = 'Depósito a Plazo Fijo DPF-1', FinancialAccountNumber = 'DPF-1',
                Type = 'Time Deposit', Status = 'Active', Balance__c = 5000, MaturityDate = Date.today().addDays(20))
        };
        Database.insert(core, AccessLevel.SYSTEM_MODE);
        List<FinancialAccountParty> parties = new List<FinancialAccountParty>();
        for (FinancialAccount fa : core) {
            parties.add(new FinancialAccountParty(FinancialAccountId = fa.Id, AccountId = customer.Id, Role = 'Owner'));
        }
        Database.insert(parties, AccessLevel.SYSTEM_MODE);

        OptimaAccountRecordController.AccountView v = OptimaAccountRecordController.getAccount(customer.Id);
        Map<String, String> toneByText = new Map<String, String>();
        for (OptimaAccountRecordController.AlertRow a : v.alerts) {
            toneByText.put(a.text, a.tone);
        }
        Assert.areEqual(3, v.alerts.size(), String.valueOf(toneByText));
        Assert.areEqual('danger', toneByText.get('PR-1 is 75 days past due (installment $211.48).'));
        Assert.isNull(v.paymentLoad, 'no monthly sales on file');

        try {
            OptimaAccountRecordController.createFollowUpTask(customer.Id, null, null);
            Assert.fail('needs an action');
        } catch (AuraHandledException e) {
            Assert.isTrue(true);
        }
    }

    @IsTest
    static void spanishUserSeesSpanishAlertsAndTimeline() {
        OptimaLosI18n.languageOverride = 'es';
        Id personType = [SELECT Id FROM RecordType WHERE SobjectType = 'Account' AND IsPersonType = true LIMIT 1].Id;
        Account customer = new Account(RecordTypeId = personType, FirstName = 'Nelson', LastName = 'Ayala');
        Database.insert(customer, AccessLevel.SYSTEM_MODE);
        FinancialAccount late = new FinancialAccount(Name = 'Capital de Trabajo PR-1', FinancialAccountNumber = 'PR-1', Type = 'Loan',
            Status = 'Delinquent', AmountDue = 211.48, Days_Past_Due__c = 75, Term = 24, Payments_Made__c = 15,
            OpeningDate = Date.today().addMonths(-15), PrincipalAmount = 3000);
        Database.insert(late, AccessLevel.SYSTEM_MODE);
        Database.insert(new FinancialAccountParty(FinancialAccountId = late.Id, AccountId = customer.Id, Role = 'Owner'),
            AccessLevel.SYSTEM_MODE);

        OptimaAccountRecordController.AccountView v = OptimaAccountRecordController.getAccount(customer.Id);
        Assert.areEqual('PR-1 tiene 75 días de mora (cuota $211.48).', v.alerts[0].text);
        Assert.isTrue(v.nextBestActionReason.startsWith('75 días de mora'), v.nextBestActionReason);
        Assert.areEqual('Préstamo desembolsado: Capital de Trabajo PR-1', v.timeline[0].title);
        Assert.isTrue(v.timeline[0].detail.endsWith(' a 24 meses'), v.timeline[0].detail);
    }

    @IsTest
    static void nextBestActionRules() {
        OptimaLosI18n.languageOverride = 'en'; // the assertions check the English text
        OptimaAccountRecordController.AccountView v = view(18, 12, 18, 0);
        Assert.areEqual('Cuenta de Ahorro', v.nextBestAction, 'active loan without savings');

        v = view(75, 15, 24, 0);
        Assert.isNull(v.nextBestAction, 'nothing new while in arrears');
        Assert.isTrue(v.nextBestActionReason.startsWith('75 days past due'));

        v = view(0, 3, 48, 1100);
        Assert.areEqual('Taller de Educación Financiera', v.nextBestAction, 'early in the loan, no services');

        v = view(0, 2, 24, 5300);
        v.services.add(new OptimaAccountRecordController.ServiceRow());
        OptimaAccountRecordController.CoreAccountRow dpf = new OptimaAccountRecordController.CoreAccountRow();
        dpf.type = 'Time Deposit';
        dpf.accountNumber = 'DPF-1';
        dpf.maturityDate = Date.today().addDays(20);
        v.deposits.add(dpf);
        v.nextBestAction = null;
        v.nextBestActionReason = null;
        OptimaAccountRecordController.setNextBestAction(v);
        Assert.isNull(v.nextBestAction);
        Assert.isTrue(v.nextBestActionReason.contains('DPF-1'), 'maturing time deposit is flagged');
    }

    private static OptimaAccountRecordController.AccountView view(Integer daysPastDue, Integer paid, Integer term, Decimal savings) {
        OptimaAccountRecordController.AccountView v = new OptimaAccountRecordController.AccountView();
        OptimaAccountRecordController.CoreAccountRow loan = new OptimaAccountRecordController.CoreAccountRow();
        loan.name = 'Capital de Trabajo PR-1';
        loan.status = daysPastDue > 0 ? 'Delinquent' : 'Active';
        loan.daysPastDue = daysPastDue;
        loan.paymentsMade = paid;
        loan.term = term;
        v.loans.add(loan);
        v.worstDaysPastDue = daysPastDue;
        v.savingsBalance = savings;
        OptimaAccountRecordController.setNextBestAction(v);
        return v;
    }

    @IsTest
    static void businessAccountsAndProspects() {
        Account shop = new Account(Name = 'Tienda Central', BillingCity = 'San Miguel');
        Database.insert(shop, AccessLevel.SYSTEM_MODE);
        OptimaAccountRecordController.AccountView v = OptimaAccountRecordController.getAccount(shop.Id);
        Assert.isFalse(v.isPerson);
        Assert.areEqual('Prospect', v.segment);
        Assert.areEqual('San Miguel', v.city);
        Assert.isNull(OptimaAccountRecordController.mask(null));
        Assert.areEqual('••••', OptimaAccountRecordController.mask('123'));
    }
}