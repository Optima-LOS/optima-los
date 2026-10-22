/**
 * Level-payment (French, cuota nivelada) loan schedule, as in build guide 8.3.
 *
 * - Installment = amount x r / (1 - (1 + r)^-n), rounded to 2 decimals.
 * - Each line: interest = balance x r (2 decimals), principal = installment - interest.
 * - The last installment pays off the remaining balance, so it absorbs the rounding difference.
 * - TEA (effective annual rate, before fee) = (1 + r)^12 - 1.
 *
 * Rates and fees come from Product_Policy__mdt (policyFor), never from code.
 * María: $3,000, 12 months, 2% a month -> $283.68 x 11, $283.66 last, interest $404.14, TEA 26.82%.
 */
public with sharing class LoanScheduleService {

    public class Line {
        @AuraEnabled public Integer num;
        @AuraEnabled public Decimal payment;
        @AuraEnabled public Decimal interest;
        @AuraEnabled public Decimal principal;
        @AuraEnabled public Decimal balance;
    }

    public class Schedule {
        @AuraEnabled public Decimal amount;
        @AuraEnabled public Integer termMonths;
        @AuraEnabled public Decimal monthlyRatePct;
        @AuraEnabled public Decimal nominalAnnualRatePct;
        @AuraEnabled public Decimal teaPct;
        @AuraEnabled public Decimal installment;
        @AuraEnabled public Decimal lastInstallment;
        @AuraEnabled public Decimal totalInterest;
        @AuraEnabled public Decimal totalPayable;
        @AuraEnabled public Decimal originationFee;
        @AuraEnabled public Decimal netDisbursement;
        @AuraEnabled public List<Line> lines = new List<Line>();
    }

    public class ScheduleException extends Exception {}

    /** feePct may be null (no fee). monthlyRatePct is in percent: 2 = 2% a month. */
    public static Schedule calculate(Decimal amount, Integer termMonths, Decimal monthlyRatePct, Decimal feePct) {
        if (amount == null || amount <= 0) {
            throw new ScheduleException('An amount greater than zero is needed for the schedule.');
        }
        if (termMonths == null || termMonths <= 0) {
            throw new ScheduleException('A term of at least one month is needed for the schedule.');
        }
        if (monthlyRatePct == null || monthlyRatePct < 0) {
            throw new ScheduleException('A monthly rate is needed for the schedule.');
        }
        Decimal r = monthlyRatePct.divide(100, 10);

        Schedule s = new Schedule();
        s.amount = amount.setScale(2, RoundingMode.HALF_UP);
        s.termMonths = termMonths;
        s.monthlyRatePct = monthlyRatePct;
        s.nominalAnnualRatePct = (monthlyRatePct * 12).setScale(2, RoundingMode.HALF_UP);
        s.teaPct = (Decimal.valueOf(Math.pow(1 + r.doubleValue(), 12) - 1) * 100).setScale(2, RoundingMode.HALF_UP);
        s.installment = installment(s.amount, termMonths, monthlyRatePct);

        Decimal balance = s.amount;
        Decimal totalInterest = 0;
        Decimal totalPaid = 0;
        for (Integer i = 1; i <= termMonths; i++) {
            Line line = new Line();
            line.num = i;
            line.interest = (balance * r).setScale(2, RoundingMode.HALF_UP);
            line.principal = i == termMonths ? balance : s.installment - line.interest;
            line.payment = line.principal + line.interest;
            balance = balance - line.principal;
            line.balance = balance;
            totalInterest += line.interest;
            totalPaid += line.payment;
            s.lines.add(line);
        }
        s.lastInstallment = s.lines[s.lines.size() - 1].payment;
        s.totalInterest = totalInterest;
        s.totalPayable = totalPaid;
        s.originationFee = feePct == null ? 0 : (s.amount * feePct.divide(100, 10)).setScale(2, RoundingMode.HALF_UP);
        s.netDisbursement = s.amount - s.originationFee;
        return s;
    }

    /** Level installment, rounded to cents. A 0% rate splits the amount evenly. */
    public static Decimal installment(Decimal amount, Integer termMonths, Decimal monthlyRatePct) {
        if (monthlyRatePct == 0) {
            return amount.divide(termMonths, 2, RoundingMode.HALF_UP);
        }
        Double r = monthlyRatePct.doubleValue() / 100;
        Double factor = r / (1 - Math.pow(1 + r, -termMonths));
        return Decimal.valueOf(amount.doubleValue() * factor).setScale(2, RoundingMode.HALF_UP);
    }

    /** The policy for a product code, else the policy marked Default, else null. */
    public static Product_Policy__mdt policyFor(String productCode) {
        Product_Policy__mdt fallback;
        for (Product_Policy__mdt p : Product_Policy__mdt.getAll().values()) {
            if (String.isNotBlank(productCode) && p.Product_Code__c == productCode) {
                return p;
            }
            if (p.Is_Default__c && fallback == null) {
                fallback = p;
            }
        }
        return fallback;
    }

    /** Schedule for an amount and term using the product's policy; null when there is no policy or rate. */
    public static Schedule forProduct(String productCode, Decimal amount, Integer termMonths) {
        Product_Policy__mdt policy = policyFor(productCode);
        if (policy == null || policy.Monthly_Rate__c == null || amount == null || termMonths == null || termMonths <= 0) {
            return null;
        }
        return calculate(amount, termMonths, policy.Monthly_Rate__c, policy.Origination_Fee_Pct__c);
    }
}
