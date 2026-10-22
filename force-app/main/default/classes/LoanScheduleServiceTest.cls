@IsTest
private class LoanScheduleServiceTest {

    // Build guide 8.3: María's approved terms.
    @IsTest
    static void mariasScheduleMatchesTheBuildGuide() {
        LoanScheduleService.Schedule s = LoanScheduleService.calculate(3000, 12, 2, 2);

        Assert.areEqual(283.68, s.installment, 'Installments 1-11');
        Assert.areEqual(283.66, s.lastInstallment, 'Installment 12 absorbs rounding');
        Assert.areEqual(404.14, s.totalInterest, 'Total interest');
        Assert.areEqual(3404.14, s.totalPayable, 'Total payable');
        Assert.areEqual(60.00, s.originationFee, '2% fee');
        Assert.areEqual(2940.00, s.netDisbursement, 'Net disbursement');
        Assert.areEqual(24.00, s.nominalAnnualRatePct, 'Nominal annual rate');
        Assert.areEqual(26.82, s.teaPct, 'TEA before fee');
        Assert.areEqual(12, s.lines.size());

        LoanScheduleService.Line first = s.lines[0];
        Assert.areEqual(60.00, first.interest);
        Assert.areEqual(223.68, first.principal);
        Assert.areEqual(2776.32, first.balance);
        LoanScheduleService.Line second = s.lines[1];
        Assert.areEqual(55.53, second.interest);
        Assert.areEqual(2548.17, second.balance);
        LoanScheduleService.Line last = s.lines[11];
        Assert.areEqual(5.56, last.interest);
        Assert.areEqual(278.10, last.principal);
        Assert.areEqual(0, last.balance);
    }

    // Build guide 7.7: installment on the requested amounts.
    @IsTest
    static void installmentsOnRequestedAmounts() {
        Assert.areEqual(330.96, LoanScheduleService.installment(3500, 12, 2), 'María requested $3,500 / 12 m');
        Assert.areEqual(211.48, LoanScheduleService.installment(4000, 24, 2), 'Roberto requested $4,000 / 24 m');
    }

    @IsTest
    static void zeroRateSplitsEvenly() {
        LoanScheduleService.Schedule s = LoanScheduleService.calculate(1000, 3, 0, null);
        Assert.areEqual(333.33, s.installment);
        Assert.areEqual(333.34, s.lastInstallment);
        Assert.areEqual(0, s.totalInterest);
        Assert.areEqual(0, s.originationFee);
    }

    @IsTest
    static void invalidInputsAreRejected() {
        for (List<Object> args : new List<List<Object>>{
            new List<Object>{ null, 12, 2.0 }, new List<Object>{ 1000.0, 0, 2.0 }, new List<Object>{ 1000.0, 12, null }
        }) {
            try {
                LoanScheduleService.calculate((Decimal) args[0], (Integer) args[1], (Decimal) args[2], null);
                Assert.fail('Expected an error for ' + args);
            } catch (LoanScheduleService.ScheduleException e) {
                Assert.isNotNull(e.getMessage());
            }
        }
    }

    @IsTest
    static void workingCapitalPolicyDrivesTheSchedule() {
        Product_Policy__mdt policy = LoanScheduleService.policyFor('Loan_Working_Capital');
        Assert.isNotNull(policy, 'Capital_de_Trabajo_Micro policy is deployed');
        Assert.areEqual(2, policy.Monthly_Rate__c);
        Assert.isNotNull(LoanScheduleService.policyFor('Unknown_Product'), 'Falls back to the default policy');

        LoanScheduleService.Schedule s = LoanScheduleService.forProduct('Loan_Working_Capital', 3000, 12);
        Assert.areEqual(283.68, s.installment);
        Assert.isNull(LoanScheduleService.forProduct('Loan_Working_Capital', 3000, null), 'No term, no schedule');
    }
}
