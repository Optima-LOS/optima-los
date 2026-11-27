/**
 * Backs the optimaAccountRecord component: the Optima customer page (Person Account, or a business account).
 * Profile and business details, verified identity documents (masked), loan applications and their Opportunities,
 * and the customer's numbers, plus Customer 360: the core-banking relationship (loans, savings, time deposits) from
 * FinancialAccount, non-financial services, alerts, a relationship timeline and a suggested next best action, which
 * the advisor can turn into a follow-up task. Access is checked in user mode (people only open customers they can see); the page's
 * own fields are then read in system mode, so it works before field access is granted to every profile.
 */
public with sharing class OptimaAccountRecordController {

    private static final Set<String> IN_REVIEW = new Set<String>{
        'Submitted', 'Under Review', 'More Information Required', 'Pending Manager Approval'
    };

    public class AccountView {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public Boolean isPerson;
        @AuraEnabled public String segment;
        @AuraEnabled public String email;
        @AuraEnabled public String phone;
        @AuraEnabled public String mobile;
        @AuraEnabled public Date birthdate;
        @AuraEnabled public String address;
        @AuraEnabled public String city;
        @AuraEnabled public String occupation;
        @AuraEnabled public String businessName;
        @AuraEnabled public String employmentType;
        @AuraEnabled public Decimal monthlyIncome;
        @AuraEnabled public Decimal yearsInBusiness;
        @AuraEnabled public String language;
        @AuraEnabled public Id ownerId;
        @AuraEnabled public String ownerName;
        @AuraEnabled public Datetime createdDate;
        @AuraEnabled public Datetime customerSince;
        @AuraEnabled public Boolean canEdit;
        @AuraEnabled public Decimal totalApproved = 0;
        @AuraEnabled public Integer applicationCount = 0;
        @AuraEnabled public Integer inReview = 0;
        @AuraEnabled public Decimal openPipeline = 0;
        @AuraEnabled public List<DocumentRow> documents = new List<DocumentRow>();
        @AuraEnabled public List<ApplicationRow> applications = new List<ApplicationRow>();
        @AuraEnabled public List<OpportunityRow> opportunities = new List<OpportunityRow>();
        // Customer 360
        @AuraEnabled public Boolean hasCore = false;
        @AuraEnabled public String coreSegment;
        @AuraEnabled public String branch;
        @AuraEnabled public Decimal loanBalance = 0;
        @AuraEnabled public Decimal savingsBalance = 0;
        @AuraEnabled public Decimal timeDeposits = 0;
        @AuraEnabled public Decimal totalRelationship = 0;
        @AuraEnabled public Decimal monthlyInstallments = 0;
        @AuraEnabled public Integer worstDaysPastDue = 0;
        @AuraEnabled public String nextBestAction;
        @AuraEnabled public String nextBestActionReason;
        @AuraEnabled public List<CoreAccountRow> loans = new List<CoreAccountRow>();
        @AuraEnabled public List<CoreAccountRow> deposits = new List<CoreAccountRow>();
        @AuraEnabled public List<ServiceRow> services = new List<ServiceRow>();
        @AuraEnabled public Decimal paymentLoad;
        @AuraEnabled public List<AlertRow> alerts = new List<AlertRow>();
        @AuraEnabled public List<TimelineRow> timeline = new List<TimelineRow>();
    }

    public class AlertRow {
        @AuraEnabled public String key;
        @AuraEnabled public String tone;
        @AuraEnabled public String text;
        AlertRow(String key, String tone, String text) {
            this.key = key;
            this.tone = tone;
            this.text = text;
        }
    }

    /** Newest first; upcoming events (a deposit that has not matured yet) sort above today. */
    public class TimelineRow implements Comparable {
        @AuraEnabled public String key;
        @AuraEnabled public Date eventDate;
        @AuraEnabled public String title;
        @AuraEnabled public String detail;
        @AuraEnabled public String kind;
        @AuraEnabled public Boolean upcoming;
        // Same-day events: a decision shows above the submission it decided.
        private Integer rank {
            get { return kind == 'approved' || kind == 'rejected' ? 0 : 1; }
        }
        TimelineRow(String key, Date eventDate, String kind, String title, String detail) {
            this.key = key;
            this.eventDate = eventDate;
            this.kind = kind;
            this.title = title;
            this.detail = detail;
            this.upcoming = eventDate > Date.today();
        }
        public Integer compareTo(Object other) {
            TimelineRow them = (TimelineRow) other;
            if (eventDate != them.eventDate) {
                return eventDate > them.eventDate ? -1 : 1;
            }
            return rank - them.rank;
        }
    }

    public class CoreAccountRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String accountNumber;
        @AuraEnabled public String type;
        @AuraEnabled public String status;
        @AuraEnabled public Decimal principal;
        @AuraEnabled public Decimal outstanding;
        @AuraEnabled public Decimal balance;
        @AuraEnabled public Decimal installment;
        @AuraEnabled public Integer paymentsMade;
        @AuraEnabled public Integer term;
        @AuraEnabled public Integer daysPastDue;
        @AuraEnabled public Decimal interestRate;
        @AuraEnabled public Date nextPayment;
        @AuraEnabled public Date openingDate;
        @AuraEnabled public Date maturityDate;
        @AuraEnabled public Date closingDate;
    }

    public class ServiceRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String service;
        @AuraEnabled public String status;
        @AuraEnabled public Date completedDate;
    }

    public class DocumentRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String label;
        @AuraEnabled public String masked;
        @AuraEnabled public String issuer;
    }

    public class ApplicationRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String product;
        @AuraEnabled public String status;
        @AuraEnabled public Decimal amount;
        @AuraEnabled public Decimal approvedAmount;
        @AuraEnabled public Decimal termMonths;
        @AuraEnabled public Datetime submittedDate;
        @AuraEnabled public Datetime createdDate;
    }

    public class OpportunityRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String stage;
        @AuraEnabled public Decimal amount;
        @AuraEnabled public Date closeDate;
        @AuraEnabled public Boolean isWon;
        @AuraEnabled public Boolean isClosed;
        @AuraEnabled public String ownerName;
    }

    @AuraEnabled
    public static AccountView getAccount(Id recordId) {
        if ([SELECT COUNT() FROM Account WHERE Id = :recordId WITH USER_MODE] == 0) {
            throw new AuraHandledException(notFound());
        }
        List<Account> rows = [
            SELECT Id, Name, IsPersonAccount, PersonEmail, Phone, PersonMobilePhone, PersonBirthdate, PersonTitle,
                PersonMailingStreet, PersonMailingCity, PersonMailingState, PersonMailingCountry,
                BillingStreet, BillingCity, BillingState, BillingCountry,
                Business_Name__c, Employment_Type__c, Monthly_Income__c, Years_In_Business__c, Preferred_Language__c,
                Customer_Since__c, Core_Segment__c, Branch__c, OwnerId, Owner.Name, CreatedDate
            FROM Account
            WHERE Id = :recordId
            WITH SYSTEM_MODE
        ];
        if (rows.isEmpty()) {
            throw new AuraHandledException(notFound());
        }
        Account a = rows[0];
        AccountView v = new AccountView();
        v.id = a.Id;
        v.name = a.Name;
        v.isPerson = a.IsPersonAccount;
        v.email = a.PersonEmail;
        v.phone = a.Phone;
        v.mobile = a.PersonMobilePhone;
        v.birthdate = a.PersonBirthdate;
        v.occupation = a.PersonTitle;
        v.businessName = a.Business_Name__c;
        v.employmentType = a.Employment_Type__c;
        v.monthlyIncome = a.Monthly_Income__c;
        v.yearsInBusiness = a.Years_In_Business__c;
        v.language = a.Preferred_Language__c;
        v.ownerId = a.OwnerId;
        v.ownerName = a.Owner?.Name;
        v.createdDate = a.CreatedDate;
        v.canEdit = Schema.sObjectType.Account.isUpdateable();
        v.city = a.IsPersonAccount ? a.PersonMailingCity : a.BillingCity;
        v.address = a.IsPersonAccount
            ? join(new List<String>{ a.PersonMailingStreet, a.PersonMailingCity, a.PersonMailingState, a.PersonMailingCountry })
            : join(new List<String>{ a.BillingStreet, a.BillingCity, a.BillingState, a.BillingCountry });

        for (IdentityDocument d : [
            SELECT Id, Name, IdDocumentType, IssuingAuthority FROM IdentityDocument
            WHERE RelatedLegalEntityId = :recordId WITH SYSTEM_MODE ORDER BY CreatedDate
        ]) {
            DocumentRow r = new DocumentRow();
            r.id = d.Id;
            r.issuer = d.IssuingAuthority;
            r.label = d.IssuingAuthority != null && d.IssuingAuthority.contains('DUI') ? 'DUI'
                : d.IssuingAuthority != null && d.IssuingAuthority.contains('NIT') ? 'NIT' : d.IdDocumentType;
            r.masked = mask(d.Name);
            v.documents.add(r);
        }

        for (ApplicationForm app : [
            SELECT Id, Name, Product_Name__c, Product__r.Name_ES__c, Status__c, Requested_Amount__c, Approved_Amount__c, Term_Months__c,
                Submitted_Date__c, CreatedDate, Manager_Reviewed_Date__c
            FROM ApplicationForm
            WHERE AccountId = :recordId
            WITH SYSTEM_MODE
            ORDER BY CreatedDate DESC
            LIMIT 50
        ]) {
            ApplicationRow r = new ApplicationRow();
            r.id = app.Id;
            r.name = app.Name;
            r.product = OptimaLosI18n.productName(app.Product_Name__c, app.Product__r?.Name_ES__c);
            r.status = app.Status__c;
            r.amount = app.Requested_Amount__c;
            r.approvedAmount = app.Approved_Amount__c;
            r.termMonths = app.Term_Months__c;
            r.submittedDate = app.Submitted_Date__c;
            r.createdDate = app.CreatedDate;
            v.applications.add(r);
            v.applicationCount++;
            if (app.Submitted_Date__c != null) {
                v.timeline.add(new TimelineRow('sub' + app.Id, app.Submitted_Date__c.date(), 'application',
                    app.Product_Name__c == null ? OptimaLosI18n.t('Applied for a loan', 'Solicitó un préstamo')
                        : OptimaLosI18n.t('Applied for {0}', 'Solicitó {0}', new List<Object>{ r.product }),
                    app.Name + (app.Requested_Amount__c == null ? '' : ' · $' + app.Requested_Amount__c.format())));
            }
            if (app.Manager_Reviewed_Date__c != null && (app.Status__c == 'Approved' || app.Status__c == 'Rejected')) {
                v.timeline.add(new TimelineRow('dec' + app.Id, app.Manager_Reviewed_Date__c.date(),
                    app.Status__c == 'Approved' ? 'approved' : 'rejected',
                    app.Status__c == 'Approved' ? OptimaLosI18n.t('Application approved', 'Solicitud aprobada')
                        : OptimaLosI18n.t('Application rejected', 'Solicitud rechazada'), app.Name));
            }
            if (app.Status__c == 'Approved') {
                v.totalApproved += app.Approved_Amount__c == null ? 0 : app.Approved_Amount__c;
                Datetime decided = app.Manager_Reviewed_Date__c != null ? app.Manager_Reviewed_Date__c : app.CreatedDate;
                if (v.customerSince == null || decided < v.customerSince) {
                    v.customerSince = decided;
                }
            } else if (IN_REVIEW.contains(app.Status__c)) {
                v.inReview++;
            }
        }
        loadCoreRelationship(v, a);
        v.segment = v.customerSince != null ? 'Customer' : 'Prospect';
        if (v.inReview > 0) {
            v.alerts.add(new AlertRow('review', 'info', v.inReview == 1
                ? OptimaLosI18n.t('An application is in review.', 'Hay una solicitud en revisión.')
                : OptimaLosI18n.t('{0} applications are in review.', 'Hay {0} solicitudes en revisión.', new List<Object>{ v.inReview })));
        }
        v.timeline.sort();
        if (v.timeline.size() > 15) {
            List<TimelineRow> recent = new List<TimelineRow>();
            for (Integer i = 0; i < 15; i++) {
                recent.add(v.timeline[i]);
            }
            v.timeline = recent;
        }

        for (Opportunity o : [
            SELECT Id, Name, StageName, Amount, CloseDate, IsWon, IsClosed, Owner.Name
            FROM Opportunity
            WHERE AccountId = :recordId
            WITH SYSTEM_MODE
            ORDER BY CreatedDate DESC
            LIMIT 50
        ]) {
            OpportunityRow r = new OpportunityRow();
            r.id = o.Id;
            r.name = o.Name;
            r.stage = o.StageName;
            r.amount = o.Amount;
            r.closeDate = o.CloseDate;
            r.isWon = o.IsWon;
            r.isClosed = o.IsClosed;
            r.ownerName = o.Owner?.Name;
            v.opportunities.add(r);
            if (!o.IsClosed) {
                v.openPipeline += o.Amount == null ? 0 : o.Amount;
            }
        }
        return v;
    }

    private static String notFound() {
        return OptimaLosI18n.t('Customer not found, or you do not have access to it.',
            'No se encontró el cliente o no tiene acceso a él.');
    }

    /** Customer 360: core-banking accounts the customer owns, non-financial services, totals and next best action. */
    private static void loadCoreRelationship(AccountView v, Account a) {
        v.coreSegment = a.Core_Segment__c;
        v.branch = a.Branch__c;
        Set<Id> owned = new Set<Id>();
        for (FinancialAccountParty p : [
            SELECT FinancialAccountId FROM FinancialAccountParty WHERE AccountId = :a.Id WITH SYSTEM_MODE
        ]) {
            owned.add(p.FinancialAccountId);
        }
        Date firstOpened;
        for (FinancialAccount fa : [
            SELECT Id, Name, FinancialAccountNumber, Type, Status, PrincipalAmount, TotalOutstandingAmount, Balance__c,
                AmountDue, Payments_Made__c, Term, Days_Past_Due__c, InterestRate, PaymentDueDate, OpeningDate,
                MaturityDate, ClosingDate
            FROM FinancialAccount
            WHERE Id IN :owned
            WITH SYSTEM_MODE
            ORDER BY Status, OpeningDate DESC
        ]) {
            CoreAccountRow r = new CoreAccountRow();
            r.id = fa.Id;
            r.name = fa.Name;
            r.accountNumber = fa.FinancialAccountNumber;
            r.type = fa.Type;
            r.status = fa.Status;
            r.principal = fa.PrincipalAmount;
            r.outstanding = fa.TotalOutstandingAmount;
            r.balance = fa.Balance__c;
            r.installment = fa.AmountDue;
            r.paymentsMade = fa.Payments_Made__c?.intValue();
            r.term = fa.Term;
            r.daysPastDue = fa.Days_Past_Due__c == null ? 0 : fa.Days_Past_Due__c.intValue();
            r.interestRate = fa.InterestRate;
            r.nextPayment = fa.PaymentDueDate;
            r.openingDate = fa.OpeningDate;
            r.maturityDate = fa.MaturityDate;
            r.closingDate = fa.ClosingDate;
            Boolean open = fa.Status != 'Closed';
            if (fa.Type == 'Savings' || fa.Type == 'Time Deposit' || fa.Type == 'Checking') {
                v.deposits.add(r);
                if (open) {
                    Decimal amount = fa.Balance__c == null ? 0 : fa.Balance__c;
                    if (fa.Type == 'Time Deposit') {
                        v.timeDeposits += amount;
                    } else {
                        v.savingsBalance += amount;
                    }
                }
            } else {
                v.loans.add(r);
                if (open) {
                    v.loanBalance += fa.TotalOutstandingAmount == null ? 0 : fa.TotalOutstandingAmount;
                    v.monthlyInstallments += fa.AmountDue == null ? 0 : fa.AmountDue;
                    v.worstDaysPastDue = Math.max(v.worstDaysPastDue, r.daysPastDue);
                }
            }
            if (fa.OpeningDate != null && (firstOpened == null || fa.OpeningDate < firstOpened)) {
                firstOpened = fa.OpeningDate;
            }
            addCoreEvents(v, r);
        }
        for (Non_Financial_Enrollment__c s : [
            SELECT Id, Service__c, Status__c, Completed_Date__c FROM Non_Financial_Enrollment__c
            WHERE Account__c = :a.Id WITH SYSTEM_MODE ORDER BY CreatedDate
        ]) {
            ServiceRow r = new ServiceRow();
            r.id = s.Id;
            r.service = s.Service__c;
            r.status = s.Status__c;
            r.completedDate = s.Completed_Date__c;
            v.services.add(r);
            if (s.Completed_Date__c != null) {
                v.timeline.add(new TimelineRow('svc' + s.Id, s.Completed_Date__c, 'service',
                    OptimaLosI18n.t('Completed {0}', 'Completó: {0}', new List<Object>{ s.Service__c }), null));
            }
        }
        v.hasCore = !owned.isEmpty();
        v.totalRelationship = v.loanBalance + v.savingsBalance + v.timeDeposits;

        if (v.monthlyInstallments > 0 && a.Monthly_Income__c != null && a.Monthly_Income__c > 0) {
            v.paymentLoad = (v.monthlyInstallments * 100 / a.Monthly_Income__c).setScale(1);
        }
        Date since = a.Customer_Since__c != null ? a.Customer_Since__c : firstOpened;
        if (a.Customer_Since__c != null) {
            v.timeline.add(new TimelineRow('since', a.Customer_Since__c, 'customer',
                OptimaLosI18n.t('Became an Optima customer', 'Se convirtió en cliente de Optima'),
                a.Branch__c == null ? null : OptimaLosI18n.t('Branch {0}', 'Agencia {0}', new List<Object>{ a.Branch__c })));
        }
        if (since != null) {
            Datetime coreSince = Datetime.newInstanceGmt(since, Time.newInstance(12, 0, 0, 0));
            if (v.customerSince == null || coreSince < v.customerSince) {
                v.customerSince = coreSince;
            }
        }
        if (v.hasCore) {
            setNextBestAction(v);
        }
    }

    /** Timeline events and alerts for one core account. */
    private static void addCoreEvents(AccountView v, CoreAccountRow r) {
        Boolean loan = r.type != 'Savings' && r.type != 'Time Deposit' && r.type != 'Checking';
        if (r.openingDate != null) {
            String amount = loan && r.principal != null
                ? OptimaLosI18n.t('{0} over {1} months', '{0} a {1} meses', new List<Object>{ '$' + r.principal.format(), String.valueOf(r.term) })
                : r.type == 'Time Deposit' && r.balance != null ? '$' + r.balance.format() : null;
            v.timeline.add(new TimelineRow('open' + r.id, r.openingDate, loan ? 'loan' : 'deposit',
                loan ? OptimaLosI18n.t('Loan disbursed: {0}', 'Préstamo desembolsado: {0}', new List<Object>{ r.name })
                    : OptimaLosI18n.t('Opened {0}', 'Apertura: {0}', new List<Object>{ r.name }), amount));
        }
        if (r.status == 'Closed') {
            if (r.closingDate != null) {
                v.timeline.add(new TimelineRow('close' + r.id, r.closingDate, 'paid',
                    OptimaLosI18n.t('Paid off {0}', 'Cancelado: {0}', new List<Object>{ r.name }), null));
            }
            return;
        }
        Date today = Date.today();
        if (r.type == 'Time Deposit' && r.maturityDate != null && r.maturityDate >= today) {
            v.timeline.add(new TimelineRow('mat' + r.id, r.maturityDate, 'deposit',
                OptimaLosI18n.t('{0} matures', 'Vence {0}', new List<Object>{ r.name }),
                r.balance == null ? null : '$' + r.balance.format()));
            if (r.maturityDate <= today.addDays(45)) {
                v.alerts.add(new AlertRow('mat' + r.id, 'info', OptimaLosI18n.t('Time deposit {0} matures on {1} ({2}).',
                    'El depósito a plazo {0} vence el {1} ({2}).',
                    new List<Object>{ r.accountNumber, r.maturityDate.format(), money(r.balance) })));
            }
        }
        if (!loan) {
            return;
        }
        if (r.daysPastDue > 0) {
            v.alerts.add(new AlertRow('late' + r.id, r.daysPastDue > 30 ? 'danger' : 'warning',
                OptimaLosI18n.t('{0} is {1} days past due (installment {2}).', '{0} tiene {1} días de mora (cuota {2}).',
                    new List<Object>{ r.accountNumber, String.valueOf(r.daysPastDue), money(r.installment) })));
        } else if (r.nextPayment != null && r.nextPayment >= today && r.nextPayment <= today.addDays(7)) {
            v.alerts.add(new AlertRow('due' + r.id, 'info', OptimaLosI18n.t('Installment of {0} on {1} is due on {2}.',
                'La cuota de {0} de {1} vence el {2}.',
                new List<Object>{ money(r.installment), r.accountNumber, r.nextPayment.format() })));
        }
    }

    private static String money(Decimal amount) {
        // Decimal.format() drops trailing zeros ("12,000", "1,338.9"); keep the cents, like the core system.
        String s = (amount == null ? 0 : amount).setScale(2).format();
        Integer dot = s.lastIndexOf('.');
        return '$' + (dot < 0 ? s + '.00' : s.length() - dot == 2 ? s + '0' : s);
    }

    /** Next best action → a follow-up task for the person who clicks it, due in three days. */
    @AuraEnabled
    public static Id createFollowUpTask(Id recordId, String action, String reason) {
        if (String.isBlank(action)) {
            throw new AuraHandledException(OptimaLosI18n.t('There is no suggested action to follow up.',
                'No hay una acción sugerida para dar seguimiento.'));
        }
        if ([SELECT COUNT() FROM Account WHERE Id = :recordId WITH USER_MODE] == 0) {
            throw new AuraHandledException(notFound());
        }
        Task t = new Task(WhatId = recordId, OwnerId = UserInfo.getUserId(), Subject = 'Ofrecer: ' + action,
            Description = OptimaLosI18n.t('Customer 360 next best action. ', 'Siguiente mejor acción de Cliente 360. ')
                + (reason == null ? '' : reason),
            ActivityDate = Date.today().addDays(3), Priority = 'Normal', Status = 'Not Started');
        Database.insert(t, AccessLevel.USER_MODE);
        return t.Id;
    }

    /**
     * One recommendation, in order: nothing while more than 30 days in arrears; a savings account for an active loan
     * without savings; a renewal once half the loan is repaid with no arrears; a financial-education workshop when the
     * customer has no non-financial service. Otherwise a time deposit maturing within 45 days is flagged.
     */
    @TestVisible
    private static void setNextBestAction(AccountView v) {
        CoreAccountRow renewable;
        Boolean activeLoan = false;
        for (CoreAccountRow l : v.loans) {
            if (l.status == 'Closed') {
                continue;
            }
            activeLoan = true;
            if (renewable == null && l.daysPastDue == 0 && l.term != null && l.term > 0 && l.paymentsMade != null
                && l.paymentsMade * 2 >= l.term) {
                renewable = l;
            }
        }
        if (v.worstDaysPastDue > 30) {
            v.nextBestActionReason = OptimaLosI18n.t('{0} days past due: collect before offering anything new.',
                '{0} días de mora: gestione el cobro antes de ofrecer algo nuevo.', new List<Object>{ String.valueOf(v.worstDaysPastDue) });
        } else if (activeLoan && v.savingsBalance == 0) {
            v.nextBestAction = 'Cuenta de Ahorro';
            v.nextBestActionReason = OptimaLosI18n.t('Active loan and no savings account.', 'Préstamo activo y sin cuenta de ahorro.');
        } else if (renewable != null) {
            String product = renewable.name.startsWith('Capital de Trabajo') ? 'Capital de Trabajo'
                : renewable.name.substringBeforeLast(' ');
            v.nextBestAction = 'Renovación ' + product;
            v.nextBestActionReason = OptimaLosI18n.t('{0} of {1} payments made, no arrears.', '{0} de {1} cuotas pagadas, sin mora.',
                new List<Object>{ String.valueOf(renewable.paymentsMade), String.valueOf(renewable.term) });
        } else if (v.services.isEmpty()) {
            v.nextBestAction = 'Taller de Educación Financiera';
            v.nextBestActionReason = OptimaLosI18n.t('No non-financial service yet.', 'Aún no tiene servicios no financieros.');
        } else {
            for (CoreAccountRow d : v.deposits) {
                if (d.type == 'Time Deposit' && d.maturityDate != null && d.maturityDate >= Date.today()
                    && d.maturityDate <= Date.today().addDays(45)) {
                    v.nextBestActionReason = OptimaLosI18n.t('Time deposit {0} matures on {1}: offer to renew it.',
                        'El depósito a plazo {0} vence el {1}: ofrezca renovarlo.',
                        new List<Object>{ d.accountNumber, d.maturityDate.format() });
                    break;
                }
            }
        }
    }

    private static String join(List<String> parts) {
        List<String> kept = new List<String>();
        for (String p : parts) {
            if (String.isNotBlank(p)) {
                kept.add(p.trim());
            }
        }
        return kept.isEmpty() ? null : String.join(kept, ', ');
    }

    @TestVisible
    private static String mask(String value) {
        if (String.isBlank(value)) {
            return null;
        }
        String clean = value.trim();
        return clean.length() <= 4 ? '••••' : '••••' + clean.right(4);
    }
}