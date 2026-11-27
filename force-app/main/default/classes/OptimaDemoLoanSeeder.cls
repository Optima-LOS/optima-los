/**
 * Creates (and removes) demo active loans for approved applications, so Olivia's "My Loans" can be tested with
 * balances and payments. Run from anonymous Apex, e.g.
 *   OptimaDemoLoanSeeder.seed('AF-00000057', 'OPT-LN-2026-0057', 7773.40, 484.87, Date.newInstance(2026, 11, 25), 15, 6, 0, Date.newInstance(2026, 5, 13));
 *   OptimaDemoLoanSeeder.remove(new Set<String>{ 'OPT-LN-2026-0057' });
 */
public without sharing class OptimaDemoLoanSeeder {

    public static Id seed(
        String applicationNumber,
        String accountNumber,
        Decimal balance,
        Decimal amountDue,
        Date dueDate,
        Decimal interestRate,
        Integer paymentsMade,
        Integer daysPastDue,
        Date openingDate
    ) {
        ApplicationForm form = [
            SELECT Id, AccountId, Product__c, Product_Name__c, Approved_Amount__c, Requested_Amount__c, Term_Months__c
            FROM ApplicationForm
            WHERE Name = :applicationNumber AND AccountId != NULL
            WITH SYSTEM_MODE
            LIMIT 1
        ];
        Integer term = form.Term_Months__c == null ? null : form.Term_Months__c.intValue();
        FinancialAccount loan = new FinancialAccount(
            Name = form.Product_Name__c,
            FinancialAccountNumber = accountNumber,
            Type = 'Loan',
            Status = 'Active',
            ProductId = form.Product__c,
            PrincipalAmount = form.Approved_Amount__c != null ? form.Approved_Amount__c : form.Requested_Amount__c,
            Balance__c = balance,
            AmountDue = amountDue,
            PaymentDueDate = dueDate,
            InterestRate = interestRate,
            InterestType = 'Fixed',
            Term = term,
            Payments_Made__c = paymentsMade,
            Days_Past_Due__c = daysPastDue,
            OpeningDate = openingDate,
            MaturityDate = openingDate == null || term == null ? null : openingDate.addMonths(term),
            Application_Form__c = form.Id
        );
        insert loan;
        insert new FinancialAccountParty(FinancialAccountId = loan.Id, AccountId = form.AccountId, Role = 'Owner');
        return loan.Id;
    }

    public static Integer remove(Set<String> accountNumbers) {
        List<FinancialAccount> loans = [
            SELECT Id FROM FinancialAccount WHERE FinancialAccountNumber IN :accountNumbers WITH SYSTEM_MODE
        ];
        removeActivity(loans);
        delete [SELECT Id FROM FinancialAccountParty WHERE FinancialAccountId IN :loans WITH SYSTEM_MODE];
        delete loans;
        return loans.size();
    }

    /**
     * Demo payments (monthly, the latest on lastPaymentDate)
     * and, when lateFee > 0, an unpaid late fee, for Olivia's payoff, payment history and arrears answers, e.g.
     *   OptimaDemoLoanSeeder.seedActivity('OPT-LN-2026-0057', 6, 484.87, Date.newInstance(2026, 10, 25), 0);
     */
    public static Integer seedActivity(String accountNumber, Integer payments, Decimal amount, Date lastPaymentDate, Decimal lateFee) {
        FinancialAccount loan = [
            SELECT Id, Balance__c, InterestRate FROM FinancialAccount
            WHERE FinancialAccountNumber = :accountNumber WITH SYSTEM_MODE LIMIT 1
        ];
        Decimal rate = loan.InterestRate == null ? 0 : loan.InterestRate;
        Decimal balance = loan.Balance__c == null ? 0 : loan.Balance__c;
        List<FinancialAccountTransaction> rows = new List<FinancialAccountTransaction>();
        for (Integer i = 0; i < payments; i++) {
            Decimal interest = (balance * rate / 100 / 12).setScale(2);
            Decimal principal = amount - interest;
            Date d = lastPaymentDate.addMonths(-i);
            rows.add(new FinancialAccountTransaction(
                FinancialAccountId = loan.Id,
                Amount = amount,
                TransactionDate = Datetime.newInstance(d, Time.newInstance(10, 0, 0, 0)),
                PostedDate = Datetime.newInstance(d, Time.newInstance(10, 0, 0, 0)),
                DebitCreditIndicator = 'Credit',
                Status = 'Booked',
                Description = 'Monthly payment (demo): principal ' + principal + ', interest ' + interest
            ));
            balance += principal;
        }
        insert rows;
        if (lateFee != null && lateFee > 0) {
            insert new FinancialAccountFee(
                FinancialAccountId = loan.Id,
                Amount = lateFee,
                Frequency = 'One Time',
                StartDate = Date.today().addDays(-1)
            );
        }
        return rows.size();
    }

    /** Removes the demo payments and fees of these loans. */
    public static void removeActivity(List<FinancialAccount> loans) {
        delete [SELECT Id FROM FinancialAccountTransaction WHERE FinancialAccountId IN :loans WITH SYSTEM_MODE];
        delete [SELECT Id FROM FinancialAccountFee WHERE FinancialAccountId IN :loans WITH SYSTEM_MODE];
    }
}