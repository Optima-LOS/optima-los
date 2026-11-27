/**
 * Olivia's sensitive, read-only loan answers, only after the mobile check (OptimaStepUpService): payoff amount
 * estimate, payment history, and arrears and fees. Only the customer's own loans (OptimaCustomerLoanService.ownLoans).
 *
 * Payoff estimate = outstanding balance + interest accrued since the last payment (balance x annual rate / 365 x
 * days) + open fees. It is labelled an estimate for today; the exact amount is confirmed at payment.
 */
public without sharing class OptimaSensitiveLoanService {

    public static final String PAYOFF = 'payoff';
    public static final String PAYMENTS = 'payments';
    public static final String ARREARS = 'arrears';
    private static final String PHONE = '(503) 2121-0606';
    private static final Integer HISTORY_SIZE = 6;

    public class Request {
        @InvocableVariable(label='Mobile Verification Key' description='The mobileVerificationKey from Send Optima Mobile Code, after Verify Optima Mobile Code succeeded.')
        public String mobileVerificationKey;
        @InvocableVariable(label='Loan' description='Which loan, when the customer has more than one: the last 4 digits of the loan account number or the loan name. Leave empty when they have one loan.')
        public String reference;
        @InvocableVariable(label='Language' description='en for English, es for Spanish. Use the language the customer writes in.')
        public String language;
    }

    public class Response {
        @InvocableVariable(label='Message' description='The answer for the customer, or what to do first.')
        public String message;
        @InvocableVariable(label='Needs Mobile Verification' description='True when the mobile check is missing or expired: send a new mobile code first (after the email check).')
        public Boolean needsMobileVerification = false;
    }

    public static List<Response> run(List<Request> requests, String kind) {
        List<Response> out = new List<Response>();
        for (Request r : requests) {
            out.add(answer(r.mobileVerificationKey, r.reference, OptimaProductAgentService.language(r.language), kind));
        }
        return out;
    }

    public static Response answer(String mobileKey, String reference, String lang, String kind) {
        Boolean es = lang == 'es';
        Response res = new Response();
        Id customerId = OptimaStepUpService.stepUpCustomer(mobileKey);
        if (customerId == null) {
            res.needsMobileVerification = true;
            res.message = es
                ? 'Para esta información el cliente debe confirmar primero el código enviado a su celular. Use Send Optima Mobile Code (después de la verificación por correo).'
                : 'For this information the customer must first confirm the code sent to their mobile. Use Send Optima Mobile Code (after the email check).';
            return res;
        }
        try {
            List<FinancialAccount> loans = OptimaCustomerLoanService.ownLoans(customerId);
            FinancialAccount loan = OptimaCustomerLoanService.findOwnLoan(customerId, reference);
            if (loans.isEmpty()) {
                res.message = es ? 'El cliente no tiene créditos activos con Optima.' : 'The customer has no active loans with Optima.';
            } else if (loan == null) {
                res.message = whichLoan(loans, es);
            } else if (kind == PAYOFF) {
                res.message = payoff(loan, es);
            } else if (kind == PAYMENTS) {
                res.message = payments(loan, es);
            } else {
                res.message = arrears(loan, es);
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Sensitive loan answer failed: ' + e.getMessage());
            res.message = es
                ? 'No pude obtener esa información ahora. El cliente puede llamar al ' + PHONE + '.'
                : 'I could not get that information right now. The customer can call ' + PHONE + '.';
        }
        return res;
    }

    // ------------------------------------------------------------------ answers

    @TestVisible
    private static String payoff(FinancialAccount fa, Boolean es) {
        Date today = Date.today();
        Decimal balance = fa.Balance__c != null ? fa.Balance__c : (fa.TotalOutstandingAmount != null ? fa.TotalOutstandingAmount : 0);
        Date since = lastPaymentDate(fa.Id);
        if (since == null) {
            since = fa.PaymentDueDate != null ? fa.PaymentDueDate.addMonths(-1) : fa.OpeningDate;
        }
        Integer days = since == null || since > today ? 0 : since.daysBetween(today);
        Decimal rate = fa.InterestRate == null ? 0 : fa.InterestRate;
        Decimal interest = (balance * rate / 100 / 365 * days).setScale(2);
        Decimal fees = 0;
        for (FinancialAccountFee f : openFees(fa.Id)) {
            fees += f.Amount == null ? 0 : f.Amount;
        }
        Decimal total = balance + interest + fees;

        List<String> lines = new List<String>{ title(fa, es) };
        lines.add((es ? 'Monto para cancelar el crédito hoy (' : 'Payoff amount today (') + today.format() + '): ' + money(total));
        lines.add((es ? '- Saldo pendiente: ' : '- Outstanding balance: ') + money(balance));
        lines.add((es ? '- Intereses desde ' : '- Interest since ') + (since == null ? '-' : since.format())
            + ' (' + days + (es ? ' días al ' : ' days at ') + rate.stripTrailingZeros().toPlainString() + '%): ' + money(interest));
        lines.add((es ? '- Cargos pendientes: ' : '- Unpaid fees: ') + money(fees));
        lines.add(es
            ? 'Es un estimado válido para hoy; el monto exacto, incluido cualquier cargo por pago anticipado, se confirma al pagar en una agencia o llamando al ' + PHONE + '.'
            : 'This is an estimate valid for today; the exact amount, including any early-payoff fee, is confirmed when paying at a branch or by calling ' + PHONE + '.');
        return String.join(lines, '\n');
    }

    @TestVisible
    private static String payments(FinancialAccount fa, Boolean es) {
        List<FinancialAccountTransaction> rows = OptimaLoanActivity.payments(fa.Id, HISTORY_SIZE);
        List<String> lines = new List<String>{ title(fa, es) };
        if (rows.isEmpty()) {
            lines.add(es ? 'No hay pagos registrados todavía.' : 'No payments recorded yet.');
            return String.join(lines, '\n');
        }
        lines.add(es ? 'Últimos pagos recibidos:' : 'Latest payments received:');
        for (FinancialAccountTransaction t : rows) {
            String line = '- ' + t.TransactionDate.date().format() + ': ' + money(t.Amount);
            List<String> split = new List<String>();
            if (t.AllocatedPrincipalAmount != null) {
                split.add((es ? 'capital ' : 'principal ') + money(t.AllocatedPrincipalAmount));
            }
            if (t.AllocatedInterestAmount != null) {
                split.add((es ? 'intereses ' : 'interest ') + money(t.AllocatedInterestAmount));
            }
            if (t.AllocatedFeeAmount != null && t.AllocatedFeeAmount != 0) {
                split.add((es ? 'cargos ' : 'fees ') + money(t.AllocatedFeeAmount));
            }
            if (!split.isEmpty()) {
                line += ' (' + String.join(split, ', ') + ')';
            }
            if (t.Status == 'Pending') {
                line += es ? ' - en proceso' : ' - pending';
            }
            lines.add(line);
        }
        if (fa.Payments_Made__c != null && fa.Term != null) {
            lines.add((es ? 'Cuotas pagadas: ' : 'Payments made: ') + fa.Payments_Made__c.intValue() + (es ? ' de ' : ' of ') + fa.Term);
        }
        return String.join(lines, '\n');
    }

    @TestVisible
    private static String arrears(FinancialAccount fa, Boolean es) {
        Integer daysLate = fa.Days_Past_Due__c == null ? 0 : fa.Days_Past_Due__c.intValue();
        List<FinancialAccountFee> fees = openFees(fa.Id);
        Decimal feeTotal = 0;
        for (FinancialAccountFee f : fees) {
            feeTotal += f.Amount == null ? 0 : f.Amount;
        }
        List<String> lines = new List<String>{ title(fa, es) };
        if (daysLate <= 0 && feeTotal == 0) {
            lines.add(es ? 'El crédito está al día: no hay montos vencidos ni cargos pendientes.' : 'The loan is up to date: nothing is overdue and there are no unpaid fees.');
            if (fa.AmountDue != null && fa.PaymentDueDate != null) {
                lines.add((es ? 'Próxima cuota: ' : 'Next payment: ') + money(fa.AmountDue) + (es ? ' el ' : ' on ') + fa.PaymentDueDate.format());
            }
            return String.join(lines, '\n');
        }
        Decimal overdue = daysLate > 0 && fa.AmountDue != null ? fa.AmountDue : 0;
        if (daysLate > 0) {
            lines.add((es ? 'Cuota vencida: ' : 'Overdue payment: ') + money(overdue) + ' (' + daysLate + (es ? ' días de atraso)' : ' days late)'));
        }
        if (!fees.isEmpty()) {
            lines.add(es ? 'Cargos pendientes:' : 'Unpaid fees:');
            for (FinancialAccountFee f : fees) {
                lines.add('- ' + feeName(f, es) + ': ' + money(f.Amount) + (f.StartDate == null ? '' : ' (' + f.StartDate.format() + ')'));
            }
        }
        lines.add((es ? 'Monto para ponerse al día: ' : 'Amount to bring the loan up to date: ') + money(overdue + feeTotal));
        lines.add(es
            ? 'Para pagar o si tiene dificultades para pagar, llame al ' + PHONE + ' o visite una agencia.'
            : 'To pay, or if paying is difficult right now, call ' + PHONE + ' or visit a branch.');
        return String.join(lines, '\n');
    }

    // ------------------------------------------------------------------ helpers

    private static String whichLoan(List<FinancialAccount> loans, Boolean es) {
        List<String> names = new List<String>();
        for (FinancialAccount fa : loans) {
            String last4 = OptimaCustomerLoanService.lastDigits(fa.FinancialAccountNumber);
            names.add(fa.Name + (last4 == null ? '' : (es ? ' (terminado en ' : ' (ending ') + last4 + ')'));
        }
        return (es ? '¿De cuál crédito? ' : 'Which loan? ') + String.join(names, '; ') + '.';
    }

    private static String title(FinancialAccount fa, Boolean es) {
        String last4 = OptimaCustomerLoanService.lastDigits(fa.FinancialAccountNumber);
        return fa.Name + (last4 == null ? '' : (es ? ' (terminado en ' : ' (ending ') + last4 + ')');
    }

    private static Date lastPaymentDate(Id loanId) {
        List<FinancialAccountTransaction> rows = OptimaLoanActivity.payments(loanId, 1);
        return rows.isEmpty() || rows[0].TransactionDate == null ? null : rows[0].TransactionDate.date();
    }

    private static List<FinancialAccountFee> openFees(Id loanId) {
        return OptimaLoanActivity.openFees(loanId);
    }

    private static String feeName(FinancialAccountFee f, Boolean es) {
        if (String.isNotBlank(f.Type)) {
            return f.Type;
        }
        return es ? 'Cargo por pago tardío' : 'Late payment fee';
    }

    private static String money(Decimal value) {
        return OptimaCustomerLoanService.money(value == null ? 0 : value);
    }
}