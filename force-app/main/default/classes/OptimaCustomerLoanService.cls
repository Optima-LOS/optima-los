/**
 * Loans of one verified customer for Olivia (website chat).
 *
 * The customer Id always comes from the agent variable VerifiedCustomerId, which only the Verify Optima Loan Code
 * action sets after the customer typed the code emailed to them. Never from the conversation. Runs without sharing
 * because the agent user cannot see customers' records; every query is limited to that one customer.
 *
 *   - Applications: ApplicationForm where AccountId = customer.
 *   - Loans and accounts: FinancialAccount where the customer is a party (FinancialAccountParty.AccountId).
 */
public without sharing class OptimaCustomerLoanService {

    private static final Set<String> CLOSED_ACCOUNT_STATUSES = new Set<String>{ 'Closed', 'Inactive' };
    private static final Set<String> DONE_DOCUMENT_STATUSES = new Set<String>{ 'Pending', 'Accepted' };
    private static final Set<String> DOCUMENT_STAGES = new Set<String>{ 'Registered', 'In Progress', 'More Information Required' };
    private static final String PHONE = '(503) 2121-0606';

    private static final Map<String, String> STATUS_ES = new Map<String, String>{
        'Registered' => 'Registrada',
        'In Progress' => 'En proceso',
        'Submitted' => 'Enviada',
        'Under Review' => 'En revisión',
        'Pending Manager Approval' => 'Pendiente de aprobación',
        'More Information Required' => 'Se requiere más información',
        'Approved' => 'Aprobada',
        'Rejected' => 'No aprobada',
        'Active' => 'Activo',
        'Closed' => 'Cerrado',
        'Loan' => 'Préstamo',
        'Checking' => 'Cuenta corriente',
        'Savings' => 'Cuenta de ahorro',
        'Credit Card' => 'Tarjeta de crédito'
    };

    private static final Map<String, String> STATUS_NOTE_EN = new Map<String, String>{
        'Registered' => 'Not finished yet: continue it from the link emailed to you.',
        'In Progress' => 'Not finished yet: continue it from the link emailed to you.',
        'Submitted' => 'Received; an advisor will review it soon.',
        'Under Review' => 'An advisor is reviewing it.',
        'Pending Manager Approval' => 'In the final approval step.',
        'More Information Required' => 'We need more information from you (see below).',
        'Approved' => 'Approved. An advisor will contact you about the disbursement.',
        'Rejected' => 'Not approved. For details, call ' + PHONE + ' or visit a branch.'
    };

    private static final Map<String, String> STATUS_NOTE_ES = new Map<String, String>{
        'Registered' => 'Aún no está completa: continúela desde el enlace que le enviamos por correo.',
        'In Progress' => 'Aún no está completa: continúela desde el enlace que le enviamos por correo.',
        'Submitted' => 'Recibida; un asesor la revisará pronto.',
        'Under Review' => 'Un asesor la está revisando.',
        'Pending Manager Approval' => 'Está en el paso final de aprobación.',
        'More Information Required' => 'Necesitamos más información (vea abajo).',
        'Approved' => 'Aprobada. Un asesor le contactará para el desembolso.',
        'Rejected' => 'No fue aprobada. Para más detalles llame al ' + PHONE + ' o visite una agencia.'
    };

    public class NotVerifiedException extends Exception {}

    /** The verified customer (a Person Account), or an exception when the Id is missing or not a customer. */
    public static Account customer(String customerId) {
        Id accountId;
        try {
            accountId = String.isBlank(customerId) ? null : Id.valueOf(customerId.trim());
        } catch (Exception e) {
            accountId = null;
        }
        if (accountId == null || accountId.getSObjectType() != Account.SObjectType) {
            throw new NotVerifiedException('not verified');
        }
        List<Account> rows = [
            SELECT Id, FirstName FROM Account WHERE Id = :accountId AND IsPersonAccount = TRUE WITH SYSTEM_MODE LIMIT 1
        ];
        if (rows.isEmpty()) {
            throw new NotVerifiedException('not verified');
        }
        return rows[0];
    }

    // ------------------------------------------------------------------ summary

    public static String myLoans(String customerId, String lang) {
        Boolean es = lang == 'es';
        Account c = customer(customerId);
        List<FinancialAccount> accounts = accounts(c.Id);
        List<ApplicationForm> forms = applications(c.Id);

        List<String> lines = new List<String>();
        if (accounts.isEmpty() && forms.isEmpty()) {
            lines.add(es
                ? 'No encontramos créditos, cuentas ni solicitudes a su nombre. Si cree que es un error, llame al ' + PHONE + '.'
                : 'We found no loans, accounts or applications in your name. If you think this is wrong, call ' + PHONE + '.');
            return String.join(lines, '\n');
        }
        if (!accounts.isEmpty()) {
            lines.add(es ? 'Sus créditos y cuentas:' : 'Your loans and accounts:');
            for (FinancialAccount fa : accounts) {
                lines.add('- ' + accountHeadline(fa, es));
                String due = dueLine(fa, es);
                if (due != null) {
                    lines.add('  ' + due);
                }
            }
        }
        if (!forms.isEmpty()) {
            if (!lines.isEmpty()) {
                lines.add('');
            }
            lines.add(es ? 'Sus solicitudes:' : 'Your applications:');
            for (ApplicationForm f : forms) {
                lines.add('- ' + f.Name + ' · ' + f.Product_Name__c + ': ' + statusLabel(f.Status__c, es)
                    + amountsText(f, es));
            }
        }
        lines.add('');
        lines.add(es
            ? 'Para ver el detalle de uno, indique su número (por ejemplo ' + example(accounts, forms) + ').'
            : 'For the details of one, give its number (for example ' + example(accounts, forms) + ').');
        return String.join(lines, '\n');
    }

    // ------------------------------------------------------------------ for other services

    /** The verified customer's own active loans (never anyone else's). */
    public static List<FinancialAccount> ownLoans(String customerId) {
        return accounts(customer(customerId).Id);
    }

    /**
     * One of the customer's own loans: by name, account number or its last 4 digits; with no reference, their only
     * loan. Null when nothing matches or the reference is needed to choose between several loans.
     */
    public static FinancialAccount findOwnLoan(String customerId, String reference) {
        List<FinancialAccount> loans = ownLoans(customerId);
        String wanted = key(reference);
        if (String.isBlank(wanted)) {
            return loans.size() == 1 ? loans[0] : null;
        }
        for (FinancialAccount fa : loans) {
            if (matchesAccount(fa, wanted)) {
                return fa;
            }
        }
        return null;
    }

    // ------------------------------------------------------------------ details

    public static String loanDetails(String customerId, String reference, String lang) {
        Boolean es = lang == 'es';
        Account c = customer(customerId);
        String wanted = key(reference);
        if (String.isBlank(wanted)) {
            return myLoans(customerId, lang);
        }
        for (ApplicationForm f : applications(c.Id)) {
            if (matchesApplication(f.Name, wanted)) {
                return applicationDetails(f, es);
            }
        }
        for (FinancialAccount fa : accounts(c.Id)) {
            if (matchesAccount(fa, wanted)) {
                return accountDetails(fa, es);
            }
        }
        for (ApplicationForm f : applications(c.Id)) {
            if (String.isNotBlank(f.Product_Name__c) && plain(f.Product_Name__c) == plain(reference)) {
                return applicationDetails(f, es);
            }
        }
        String product = productInfo(reference, es);
        if (product != null) {
            return product;
        }
        return (es
            ? 'No encontré "' + reference.trim() + '" entre sus créditos y solicitudes. '
            : 'I could not find "' + reference.trim() + '" among your loans and applications. ')
            + myLoans(customerId, lang);
    }

    /**
     * When the reference names an Optima product the customer does not hold (e.g. "Asset Acquisition Loan"),
     * the customer is asking about the product itself: answer with its general information.
     */
    @TestVisible
    private static String productInfo(String reference, Boolean es) {
        try {
            String wanted = plain(reference);
            for (Product2 p : OptimaProductAgentService.products()) {
                if (namesProduct(wanted, p)) {
                    return (es
                        ? 'El cliente no tiene un crédito ni una solicitud de este producto. Información general del producto:\n\n'
                        : 'The customer has no loan or application for this product. General product information:\n\n')
                        + OptimaProductAgentService.productDetails(p.Name, es ? 'es' : 'en');
                }
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Product lookup failed: ' + e.getMessage());
        }
        return null;
    }

    private static Boolean namesProduct(String wanted, Product2 p) {
        if (String.isBlank(wanted)) {
            return false;
        }
        for (String n : new List<String>{ p.Name, p.Name_ES__c, p.ProductCode }) {
            String name = plain(n);
            if (name.length() >= 6 && (wanted == name || (' ' + wanted + ' ').contains(' ' + name + ' '))) {
                return true;
            }
        }
        return false;
    }

    /** Lower case, no accents, words separated by single spaces. */
    private static String plain(String value) {
        if (value == null) {
            return '';
        }
        String v = value.toLowerCase();
        Map<String, String> accents = new Map<String, String>{ 'á' => 'a', 'é' => 'e', 'í' => 'i', 'ó' => 'o', 'ú' => 'u', 'ñ' => 'n', 'ü' => 'u' };
        for (String a : accents.keySet()) {
            v = v.replace(a, accents.get(a));
        }
        return v.replaceAll('[^a-z0-9]+', ' ').trim();
    }

    private static String applicationDetails(ApplicationForm f, Boolean es) {
        List<String> lines = new List<String>();
        lines.add((es ? 'Solicitud ' : 'Application ') + f.Name + ' · ' + f.Product_Name__c);
        lines.add((es ? 'Estado: ' : 'Status: ') + statusLabel(f.Status__c, es));
        List<FinancialAccount> opened = [
            SELECT Id, Name, FinancialAccountNumber, Type, Status, PrincipalAmount, Balance__c, TotalOutstandingAmount,
                AmountDue, PaymentDueDate, InterestRate, Term, OpeningDate, MaturityDate, Days_Past_Due__c, Payments_Made__c
            FROM FinancialAccount WHERE Application_Form__c = :f.Id WITH SYSTEM_MODE LIMIT 1
        ];
        String note = !opened.isEmpty()
            ? (es ? 'Aprobada y desembolsada.' : 'Approved and disbursed.')
            : (es ? STATUS_NOTE_ES : STATUS_NOTE_EN).get(f.Status__c);
        if (note != null) {
            lines.add(note);
        }
        if (f.Requested_Amount__c != null) {
            lines.add((es ? 'Monto solicitado: ' : 'Requested amount: ') + money(f.Requested_Amount__c));
        }
        if (f.Approved_Amount__c != null) {
            lines.add((es ? 'Monto aprobado: ' : 'Approved amount: ') + money(f.Approved_Amount__c));
        }
        if (f.Term_Months__c != null) {
            lines.add((es ? 'Plazo: ' : 'Term: ') + f.Term_Months__c.intValue() + (es ? ' meses' : ' months'));
        }
        Datetime sent = f.Submitted_Date__c != null ? f.Submitted_Date__c : f.Registration_Date__c;
        if (sent != null) {
            lines.add((f.Submitted_Date__c != null ? (es ? 'Enviada: ' : 'Submitted: ') : (es ? 'Registrada: ' : 'Registered: '))
                + sent.date().format());
        }
        if (f.Status__c == 'More Information Required' && String.isNotBlank(f.Information_Requested__c)) {
            lines.add((es ? 'Información solicitada: ' : 'Information requested: ') + f.Information_Requested__c.trim());
        }
        if (DOCUMENT_STAGES.contains(f.Status__c)) {
            List<String> missing = missingDocuments(f.Id);
            if (!missing.isEmpty()) {
                lines.add((es ? 'Documentos pendientes: ' : 'Documents still needed: ') + String.join(missing, ', '));
            }
        }
        for (FinancialAccount fa : opened) {
            lines.add('');
            lines.add(es ? 'Crédito desembolsado de esta solicitud:' : 'Loan opened from this application:');
            lines.add(accountDetails(fa, es));
        }
        return String.join(lines, '\n');
    }

    private static String accountDetails(FinancialAccount fa, Boolean es) {
        List<String> lines = new List<String>();
        lines.add(accountHeadline(fa, es));
        if (fa.PrincipalAmount != null) {
            lines.add((es ? 'Monto original: ' : 'Original amount: ') + money(fa.PrincipalAmount));
        }
        Decimal balance = balance(fa);
        if (balance != null) {
            lines.add((es ? 'Saldo pendiente: ' : 'Outstanding balance: ') + money(balance));
        }
        String due = dueLine(fa, es);
        if (due != null) {
            lines.add(due);
        }
        if (fa.Days_Past_Due__c != null && fa.Days_Past_Due__c > 0) {
            lines.add((es ? 'Días de atraso: ' : 'Days past due: ') + fa.Days_Past_Due__c.intValue()
                + (es ? '. Llame al ' + PHONE + ' para ponerse al día.' : '. Call ' + PHONE + ' to catch up.'));
        }
        if (fa.InterestRate != null) {
            lines.add((es ? 'Tasa de interés: ' : 'Interest rate: ') + fa.InterestRate.setScale(2).format() + '%');
        }
        if (fa.Payments_Made__c != null) {
            lines.add((es ? 'Cuotas pagadas: ' : 'Payments made: ') + fa.Payments_Made__c.intValue()
                + (fa.Term != null ? (es ? ' de ' : ' of ') + fa.Term : ''));
        } else if (fa.Term != null) {
            lines.add((es ? 'Plazo: ' : 'Term: ') + fa.Term + (es ? ' meses' : ' months'));
        }
        if (fa.OpeningDate != null) {
            lines.add((es ? 'Fecha de apertura: ' : 'Opened: ') + fa.OpeningDate.format());
        }
        if (fa.MaturityDate != null) {
            lines.add((es ? 'Vencimiento final: ' : 'Final maturity: ') + fa.MaturityDate.format());
        }
        return String.join(lines, '\n');
    }

    // ------------------------------------------------------------------ data

    private static List<ApplicationForm> applications(Id accountId) {
        return [
            SELECT Id, Name, Status__c, Product_Name__c, Requested_Amount__c, Approved_Amount__c, Term_Months__c,
                Submitted_Date__c, Registration_Date__c, Information_Requested__c
            FROM ApplicationForm
            WHERE AccountId = :accountId
            WITH SYSTEM_MODE
            ORDER BY CreatedDate DESC
            LIMIT 20
        ];
    }

    private static List<FinancialAccount> accounts(Id accountId) {
        Set<Id> ids = new Set<Id>();
        for (FinancialAccountParty p : [
            SELECT FinancialAccountId FROM FinancialAccountParty WHERE AccountId = :accountId WITH SYSTEM_MODE LIMIT 50
        ]) {
            ids.add(p.FinancialAccountId);
        }
        List<FinancialAccount> out = new List<FinancialAccount>();
        for (FinancialAccount fa : [
            SELECT Id, Name, FinancialAccountNumber, Type, Status, PrincipalAmount, Balance__c, TotalOutstandingAmount,
                AmountDue, PaymentDueDate, InterestRate, Term, OpeningDate, MaturityDate, Days_Past_Due__c, Payments_Made__c
            FROM FinancialAccount
            WHERE Id IN :ids
            WITH SYSTEM_MODE
            ORDER BY Type, Name
        ]) {
            if (!CLOSED_ACCOUNT_STATUSES.contains(fa.Status)) {
                out.add(fa);
            }
        }
        return out;
    }

    private static List<String> missingDocuments(Id formId) {
        List<String> names = new List<String>();
        for (DocumentChecklistItem d : [
            SELECT Name, Status FROM DocumentChecklistItem
            WHERE ParentRecordId = :formId AND IsRequired = TRUE
            WITH SYSTEM_MODE
            ORDER BY Sort_Order__c NULLS LAST, Name
        ]) {
            if (!DONE_DOCUMENT_STATUSES.contains(d.Status)) {
                names.add(d.Name);
            }
        }
        return names;
    }

    // ------------------------------------------------------------------ formatting

    private static String accountHeadline(FinancialAccount fa, Boolean es) {
        String text = fa.Name;
        String last4 = lastDigits(fa.FinancialAccountNumber);
        if (last4 != null) {
            text += ' (' + (es ? 'termina en ' : 'ending ') + last4 + ')';
        }
        if (String.isNotBlank(fa.Type)) {
            text += ' · ' + statusLabel(fa.Type, es);
        }
        Decimal balance = balance(fa);
        if (balance != null) {
            text += ' · ' + (es ? 'saldo ' : 'balance ') + money(balance);
        }
        return text;
    }

    private static String dueLine(FinancialAccount fa, Boolean es) {
        if (fa.AmountDue == null && fa.PaymentDueDate == null) {
            return null;
        }
        String text = es ? 'Próximo pago: ' : 'Next payment: ';
        if (fa.AmountDue != null) {
            text += money(fa.AmountDue);
        }
        if (fa.PaymentDueDate != null) {
            text += (fa.AmountDue != null ? (es ? ' el ' : ' due ') : '') + fa.PaymentDueDate.format();
        }
        return text;
    }

    private static String amountsText(ApplicationForm f, Boolean es) {
        if (f.Approved_Amount__c != null) {
            return ' (' + (es ? 'aprobado ' : 'approved ') + money(f.Approved_Amount__c) + ')';
        }
        if (f.Requested_Amount__c != null) {
            return ' (' + (es ? 'solicitado ' : 'requested ') + money(f.Requested_Amount__c) + ')';
        }
        return '';
    }

    private static String example(List<FinancialAccount> accounts, List<ApplicationForm> forms) {
        if (!forms.isEmpty()) {
            return forms[0].Name;
        }
        String last4 = lastDigits(accounts[0].FinancialAccountNumber);
        return last4 != null ? last4 : accounts[0].Name;
    }

    private static Decimal balance(FinancialAccount fa) {
        return fa.Balance__c != null ? fa.Balance__c : fa.TotalOutstandingAmount;
    }

    @TestVisible
    private static String statusLabel(String value, Boolean es) {
        if (String.isBlank(value)) {
            return es ? 'Sin estado' : 'No status';
        }
        return es && STATUS_ES.containsKey(value) ? STATUS_ES.get(value) : value;
    }

    @TestVisible
    public static String money(Decimal value) {
        if (value == null) {
            return '';
        }
        String plain = String.valueOf(value.abs().setScale(2));
        String whole = plain.substringBefore('.');
        String grouped = '';
        while (whole.length() > 3) {
            grouped = ',' + whole.right(3) + grouped;
            whole = whole.left(whole.length() - 3);
        }
        return (value < 0 ? '-$' : '$') + whole + grouped + '.' + plain.substringAfter('.');
    }

    public static String lastDigits(String accountNumber) {
        String digits = accountNumber == null ? '' : accountNumber.replaceAll('\\D', '');
        return digits.length() >= 4 ? digits.right(4) : null;
    }

    /** Letters and digits only, upper case. */
    @TestVisible
    private static String key(String value) {
        return value == null ? '' : value.toUpperCase().replaceAll('[^A-Z0-9]', '');
    }

    /** AF-00000048, AF48, 48 and 00000048 all match AF-00000048. */
    @TestVisible
    private static Boolean matchesApplication(String name, String wanted) {
        String full = key(name);
        if (full == wanted) {
            return true;
        }
        String digits = wanted.replaceAll('\\D', '');
        String nameDigits = full.replaceAll('\\D', '');
        return String.isNotBlank(digits) && wanted.replaceAll('[0-9]', '').length() <= 2
            && digits.replaceFirst('^0+', '') == nameDigits.replaceFirst('^0+', '');
    }

    private static Boolean matchesAccount(FinancialAccount fa, String wanted) {
        String accountNumber = key(fa.FinancialAccountNumber);
        return wanted == key(fa.Name)
            || (String.isNotBlank(accountNumber) && (wanted == accountNumber || (wanted.length() >= 4 && accountNumber.endsWith(wanted))));
    }
}