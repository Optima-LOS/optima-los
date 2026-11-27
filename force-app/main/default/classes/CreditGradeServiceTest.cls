@IsTest
private class CreditGradeServiceTest {

    // The expression set's decision matrix rows are org data that tests cannot see, so its result is stubbed.
    private static void stubRuleEngine(String grade, String category, Object capacity) {
        CreditGradeService.ruleEngineResult = new Map<String, Object>{
            'Grade' => grade, 'Category' => category, 'Capacity' => capacity
        };
    }

    @IsTest
    static void usesTheRuleEngineResult() {
        stubRuleEngine('A', 'A1', 31.09);
        CreditGradeService.Evaluation ev = CreditGradeService.evaluate(25000, 12, 6700);
        Assert.areEqual('A', ev.grade);
        Assert.areEqual('Eligible', ev.outcome);
        Assert.areEqual('A1', ev.category);
        Assert.areEqual(31.09, ev.capacity);
    }

    @IsTest
    static void sendsLoanFiguresAndAMockBureauScore() {
        stubRuleEngine('B', 'A2', 48.5);
        CreditGradeService.evaluate(25000, 12, 6700);
        Map<String, Object> inputs = CreditGradeService.lastInputs;
        Assert.areEqual(25000, (Decimal) inputs.get('RequestedAmount'));
        Assert.areEqual(12, (Decimal) inputs.get('TermMonths'));
        Assert.areEqual(6700, (Decimal) inputs.get('MonthlyIncome'));
        // 25000 / 12 / 6700 = 31.09% capacity -> 720 (A2 band).
        Assert.areEqual(720, (Integer) inputs.get('BureauScore'));
    }

    @IsTest
    static void mockBureauScoreFollowsCapacity() {
        Assert.areEqual(780, CreditGradeService.bureauScore(1.87));
        Assert.areEqual(780, CreditGradeService.bureauScore(30));
        Assert.areEqual(720, CreditGradeService.bureauScore(35));
        Assert.areEqual(670, CreditGradeService.bureauScore(50));
        Assert.areEqual(620, CreditGradeService.bureauScore(50.01));
        Assert.areEqual(620, CreditGradeService.bureauScore(900));
    }

    @IsTest
    static void outcomeFollowsGrade() {
        Assert.areEqual('Eligible', CreditGradeService.outcome('A'));
        Assert.areEqual('Eligible', CreditGradeService.outcome('B'));
        Assert.areEqual('Refer', CreditGradeService.outcome('C'));
        Assert.areEqual('Decline', CreditGradeService.outcome('D'));
    }

    @IsTest
    static void capacityIsRoundedAndCapped() {
        stubRuleEngine('C', 'B1', 55.555);
        Assert.areEqual(55.56, CreditGradeService.evaluate(1000, 1, 1000).capacity);
        stubRuleEngine('D', 'A1', 50000);
        Assert.areEqual(999.99, CreditGradeService.evaluate(1000, 1, 1000).capacity);
    }

    @IsTest
    static void noActiveRuleIsAnError() {
        OptimaLosI18n.languageOverride = 'en'; // the assertions check the English messages
        stubRuleEngine('None', 'A1', 75);
        try {
            CreditGradeService.evaluate(1000, 1, 1000);
            Assert.fail('expected an error when no active rule applies');
        } catch (CreditGradeService.CreditGradeException e) {
            Assert.isTrue(e.getMessage().contains('No active credit grade rule'), e.getMessage());
        }
    }

    @IsTest
    static void missingFiguresAreRejected() {
        OptimaLosI18n.languageOverride = 'en'; // the assertions check the English messages
        for (List<Decimal> args : new List<List<Decimal>>{
            new List<Decimal>{ null, 12, 1000 },
            new List<Decimal>{ 1000, 0, 1000 },
            new List<Decimal>{ 1000, 12, null }
        }) {
            try {
                CreditGradeService.evaluate(args[0], args[1], args[2]);
                Assert.fail('expected an error for ' + args);
            } catch (CreditGradeService.CreditGradeException e) {
                Assert.isTrue(e.getMessage().contains('needed'), e.getMessage());
            }
        }
    }

    @IsTest
    static void spanishMessagesForSpanishUsers() {
        OptimaLosI18n.languageOverride = 'es';
        try {
            CreditGradeService.evaluate(1000, 12, null);
            Assert.fail('expected an error without income');
        } catch (CreditGradeService.CreditGradeException e) {
            Assert.isTrue(e.getMessage().contains('ingreso mensual del solicitante principal'), e.getMessage());
        }
        stubRuleEngine('None', 'A1', 75);
        try {
            CreditGradeService.evaluate(1000, 1, 1000);
            Assert.fail('expected an error when no active rule applies');
        } catch (CreditGradeService.CreditGradeException e) {
            Assert.isTrue(e.getMessage().startsWith('Ninguna regla activa'), e.getMessage());
        }
    }
}