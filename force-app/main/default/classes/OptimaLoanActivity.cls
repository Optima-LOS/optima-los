/**
 * Loan payments (FinancialAccountTransaction) and fees (FinancialAccountFee) for Olivia's sensitive answers.
 * Kept in its own class on API 68.0: the payment split fields (AllocatedPrincipalAmount etc.) only exist
 * from that version, while inserting these records (OptimaDemoLoanSeeder) only works on older versions.
 */
public without sharing class OptimaLoanActivity {

    /** Latest payments received (credits), newest first. */
    public static List<FinancialAccountTransaction> payments(Id loanId, Integer howMany) {
        return [
            SELECT TransactionDate, Amount, AllocatedPrincipalAmount, AllocatedInterestAmount, AllocatedFeeAmount, Status
            FROM FinancialAccountTransaction
            WHERE FinancialAccountId = :loanId AND DebitCreditIndicator = 'Credit'
            WITH SYSTEM_MODE
            ORDER BY TransactionDate DESC
            LIMIT :howMany
        ];
    }

    /** Fees still owed: no end date, or an end date from today on. */
    public static List<FinancialAccountFee> openFees(Id loanId) {
        Date today = Date.today();
        return [
            SELECT Name, Type, Amount, StartDate, EndDate FROM FinancialAccountFee
            WHERE FinancialAccountId = :loanId AND (EndDate = NULL OR EndDate >= :today)
            WITH SYSTEM_MODE
            ORDER BY StartDate
        ];
    }
}