/**
 * "Create a lead" in Slack (OptiAsistente), typed or by voice note.
 *
 * The officer gives the customer's details in one message or over several: the agent keeps a draft, checks each
 * detail as it arrives, asks for what is still missing (two items at a time), then shows everything for
 * confirmation. On "yes" the customer is registered exactly like on the website (OptimaPortalService
 * validateRegistration + register): Lead, application, primary applicant, document checklist and the email with
 * the secure link. The only differences are the source (Lead source and Channel "Slack") and the owner (the officer).
 * An email that already belongs to a customer starts a new application on that customer (registerExistingCustomer),
 * as on the website.
 *
 * The draft is an Optima_Copilot_Pending__c row (Action__c 'create_lead', Detail__c = Draft as JSON) that expires
 * after DRAFT_MINUTES. Nothing is written to the CRM until the officer confirms.
 */
public without sharing class OptimaCopilotLeads {

    public static final String ACTION = 'create_lead';
    public static final Integer DRAFT_MINUTES = 30;
    private static final String SOURCE = 'Slack';
    private static final String TYPE_LOAN = 'Loan';

    /** Language the reply should use (the draft's), or null; read by OptimaCopilotService.decide. */
    public static String replyLanguage;

    public class Draft {
        public String firstName;
        public String lastName;
        public String email;
        public String mobile;
        public String productCode;
        public Decimal amount;
        public Integer term;
        /** The amount question was asked (or skipped): it is optional, so it is asked once. */
        public Boolean amountAsked = false;
        /** Language the officer is using with the agent. */
        public String language = 'en';
        /** The customer's preferred language for emails and the website: Spanish unless the officer says otherwise. */
        public String customerLanguage = 'es';
    }

    // ---------- Entry points (called from OptimaCopilotService.answer) ----------

    /** A new lead: from "create a lead for ...", with whatever details the message already had. */
    public static String start(User user, String slackUser, Map<String, Object> intent, Boolean officer) {
        if (!officer) {
            return 'Only loan officers can create leads.';
        }
        Draft draft = new Draft();
        draft.language = language(intent, 'en');
        List<String> problems = applyDetails(draft, lead(intent));
        return save(slackUser, draft, nextStep(draft, problems, true));
    }

    /**
     * A message while a lead is being created. Returns the reply, or null when the message is about something else
     * (the caller answers it and the draft stays).
     */
    public static String handle(User user, String slackUser, Optima_Copilot_Pending__c pending, Map<String, Object> intent,
            Boolean officer) {
        String name = String.valueOf(intent.get('intent'));
        if (name == 'create_lead') {
            return start(user, slackUser, intent, officer);
        }
        Draft draft = load(pending);
        // Reply in the language of the officer's latest sentence; a message that is only data
        // ("maria@gmail.com, 7000 1234") has no language and keeps the conversation's.
        Object said = intent.get('language');
        if (said == 'en' || said == 'es') {
            draft.language = (String) said;
        }
        replyLanguage = draft.language;
        switch on name {
            when 'cancel' {
                Database.delete(pending, AccessLevel.SYSTEM_MODE);
                return 'OK, cancelled. No lead was created.';
            }
            when 'skip' {
                draft.amountAsked = true;
                return save(slackUser, draft, nextStep(draft, new List<String>(), false));
            }
            when 'lead_update' {
                List<String> problems = applyDetails(draft, lead(intent));
                return save(slackUser, draft, nextStep(draft, problems, false));
            }
            when 'confirm' {
                if (!ready(draft)) {
                    return save(slackUser, draft, nextStep(draft, new List<String>(), false));
                }
                return create(user, slackUser, pending, draft);
            }
            when else {
                return null;
            }
        }
    }

    /** One line added under another answer, so the officer knows the lead is still waiting. */
    public static String reminder(Optima_Copilot_Pending__c pending) {
        Draft draft = load(pending);
        String who = String.isBlank(draft.firstName) ? 'a new customer' : fullName(draft);
        return '_You\'re still creating a lead for ' + who + '. Reply with the missing details, or *cancel*._';
    }

    /** The draft as JSON for the model's context, or null when this person isn't creating a lead. */
    public static String draftContext(String slackUser) {
        List<Optima_Copilot_Pending__c> rows = [
            SELECT Detail__c FROM Optima_Copilot_Pending__c
            WHERE Slack_User_Id__c = :slackUser AND Action__c = :ACTION AND Expires__c > :Datetime.now()
            WITH SYSTEM_MODE LIMIT 1
        ];
        return rows.isEmpty() ? null : rows[0].Detail__c;
    }

    /** "Working Capital Loan, Seasonal Loan, ..." for the model prompt and the product question. */
    public static String productNames() {
        List<String> names = new List<String>();
        for (Optima_Product__mdt p : products()) {
            names.add(p.Name_EN__c);
        }
        return String.join(names, ', ');
    }

    // ---------- Collecting the details ----------

    /** Applies the details the model read from one message; returns what was wrong with them. */
    @TestVisible
    private static List<String> applyDetails(Draft draft, Map<String, Object> lead) {
        List<String> problems = new List<String>();
        String first = text(lead, 'firstName');
        String last = text(lead, 'lastName');
        if (first != null && last == null && first.contains(' ')) {
            last = first.substringAfter(' ').trim();
            first = first.substringBefore(' ');
        }
        if (first != null) {
            draft.firstName = first.left(40);
        }
        if (last != null) {
            draft.lastName = last.left(80);
        }

        String email = text(lead, 'email');
        if (email != null) {
            try {
                draft.email = OptimaPortalService.normalizeEmail(email.replace(' ', ''));
            } catch (OptimaPortalException e) {
                problems.add(':warning: *' + email + '* doesn\'t look like a valid email address.');
            }
        }
        String mobile = text(lead, 'mobile');
        if (mobile != null) {
            try {
                draft.mobile = OptimaPortalService.normalizePhone(mobile);
            } catch (OptimaPortalException e) {
                problems.add(':warning: *' + mobile + '* isn\'t a Salvadoran phone number (8 digits, starting with 2, 6 or 7).');
            }
        }
        String product = text(lead, 'product');
        if (product != null) {
            Optima_Product__mdt match = matchProduct(product);
            if (match == null) {
                problems.add(':warning: I don\'t know the product *' + product + '*. Optima offers: ' + productNames() + '.');
            } else if (match.DeveloperName != draft.productCode) {
                draft.productCode = match.DeveloperName;
                // Amounts were checked against the old product.
                if (draft.amount != null && !fits(match, draft.amount, draft.term)) {
                    draft.amount = null;
                    draft.term = null;
                    draft.amountAsked = false;
                }
            }
        }
        String customerLanguage = text(lead, 'customerLanguage');
        if (customerLanguage != null) {
            draft.customerLanguage = OptimaPortalService.normalizeLanguage(customerLanguage);
        }

        Decimal amount = number(lead, 'amount');
        Decimal term = number(lead, 'term');
        if (amount != null || term != null) {
            Optima_Product__mdt p = productByCode(draft.productCode);
            Decimal newAmount = amount != null ? amount : draft.amount;
            Integer newTerm = term != null ? term.intValue() : draft.term;
            if (p != null && p.Product_Type__c != TYPE_LOAN) {
                problems.add(':information_source: ' + p.Name_EN__c + ' isn\'t a loan, so there is no amount or term to set.');
            } else if (p != null && newAmount != null && !isWithin(newAmount, p.Min_Amount__c, p.Max_Amount__c)) {
                problems.add(':warning: ' + p.Name_EN__c + ' lends ' + range(p.Min_Amount__c, p.Max_Amount__c, true) + '.');
            } else if (p != null && newTerm != null && !isWithin(newTerm, p.Min_Term_Months__c, p.Max_Term_Months__c)) {
                problems.add(':warning: ' + p.Name_EN__c + ' runs ' + range(p.Min_Term_Months__c, p.Max_Term_Months__c, false) + ' months.');
            } else {
                draft.amount = newAmount == null ? null : newAmount.setScale(2);
                draft.term = newTerm;
            }
        }
        return problems;
    }

    /** The next question, or the summary to confirm when everything required is there. */
    @TestVisible
    private static String nextStep(Draft draft, List<String> problems, Boolean firstMessage) {
        List<String> lines = new List<String>(problems);
        List<String> missing = missing(draft);
        if (!missing.isEmpty()) {
            String have = known(draft);
            if (firstMessage) {
                lines.add(have == null ? 'Let\'s create a new lead.' : 'Got it: *' + have + '*.');
            }
            List<String> ask = new List<String>();
            for (Integer i = 0; i < missing.size() && i < 2; i++) {
                ask.add(missing[i]);
            }
            String question = 'What\'s the customer\'s ' + String.join(ask, ' and ') + '?';
            if (ask.contains('*product*')) {
                question += ' Optima offers: ' + productNames() + '.';
            }
            lines.add(question);
            return String.join(lines, '\n');
        }
        Optima_Product__mdt p = productByCode(draft.productCode);
        Boolean loan = p != null && p.Product_Type__c == TYPE_LOAN;
        if (loan && needsTerm(draft)) {
            lines.add(draft.amount == null
                ? 'For ' + p.Name_EN__c + ', how much does ' + draft.firstName + ' want to borrow?'
                : 'Over how many months? ' + p.Name_EN__c + ' runs ' + range(p.Min_Term_Months__c, p.Max_Term_Months__c, false) + ' months.');
            return String.join(lines, '\n');
        }
        if (loan && draft.amount == null && !draft.amountAsked) {
            draft.amountAsked = true;
            lines.add('How much does ' + draft.firstName + ' want to borrow, and over how many months? ' + p.Name_EN__c + ': '
                + range(p.Min_Amount__c, p.Max_Amount__c, true) + ', ' + range(p.Min_Term_Months__c, p.Max_Term_Months__c, false)
                + ' months. Say *skip* if you don\'t know yet; ' + draft.firstName + ' can add it on the website.');
            return String.join(lines, '\n');
        }
        lines.add(summary(draft, p));
        return String.join(lines, '\n');
    }

    /** Everything asked: the summary has been shown, so "yes" creates the lead. */
    @TestVisible
    private static Boolean ready(Draft draft) {
        Optima_Product__mdt p = productByCode(draft.productCode);
        Boolean loan = p != null && p.Product_Type__c == TYPE_LOAN;
        return missing(draft).isEmpty() && !needsTerm(draft) && !(loan && draft.amount == null && !draft.amountAsked);
    }

    /** Amount given without a term, or a term without an amount: one more question before the summary. */
    private static Boolean needsTerm(Draft draft) {
        return (draft.amount == null) != (draft.term == null);
    }

    @TestVisible
    private static List<String> missing(Draft draft) {
        List<String> missing = new List<String>();
        if (String.isBlank(draft.firstName) || String.isBlank(draft.lastName)) {
            missing.add('*full name*');
        }
        if (String.isBlank(draft.email)) {
            missing.add('*email*');
        }
        if (String.isBlank(draft.mobile)) {
            missing.add('*mobile number*');
        }
        if (String.isBlank(draft.productCode)) {
            missing.add('*product*');
        }
        return missing;
    }

    private static String summary(Draft draft, Optima_Product__mdt p) {
        List<String> lines = new List<String>{
            '*New lead, please check:*',
            '• *Name:* ' + fullName(draft),
            '• *Email:* ' + draft.email,
            '• *Mobile:* ' + draft.mobile,
            '• *Product:* ' + p.Name_EN__c
        };
        if (p.Product_Type__c == TYPE_LOAN) {
            lines.add('• *Request:* ' + (draft.amount == null
                ? 'not given yet (' + draft.firstName + ' adds it on the website)'
                : '$' + LoanAgentService.amount(draft.amount) + ' over ' + draft.term + ' months'));
        }
        lines.add('• *Emails and website in:* ' + (draft.customerLanguage == 'en' ? 'English' : 'Spanish'));
        if (OptimaPortalService.isExistingCustomer(draft.email)) {
            lines.add(':information_source: ' + draft.email + ' already belongs to an Optima customer, so this starts a new '
                + 'application on their customer record instead of a new lead.');
        }
        lines.add('Did ' + draft.firstName + ' agree to Optima\'s privacy notice? Reply *yes* to create it and email '
            + draft.firstName + ' the link to the application, tell me what to change, or *cancel*.');
        return String.join(lines, '\n');
    }

    // ---------- Creating it (same as the website) ----------

    private static String create(User user, String slackUser, Optima_Copilot_Pending__c pending, Draft draft) {
        Datetime started = Datetime.now();
        Savepoint sp = Database.setSavepoint();
        OptimaPortalService.RegistrationOutcome outcome;
        Boolean existingCustomer = OptimaPortalService.isExistingCustomer(draft.email);
        try {
            if (existingCustomer) {
                Id accountId = [
                    SELECT Id FROM Account WHERE IsPersonAccount = TRUE AND PersonEmail = :draft.email
                    WITH SYSTEM_MODE ORDER BY CreatedDate ASC LIMIT 1
                ].Id;
                outcome = OptimaPortalService.registerExistingCustomer(accountId, draft.productCode, draft.customerLanguage, null, null);
            } else {
                OptimaPortalService.RegistrationRequest request = OptimaPortalService.validateRegistration(JSON.serialize(new Map<String, Object>{
                    'productCode' => draft.productCode,
                    'firstName' => draft.firstName,
                    'lastName' => draft.lastName,
                    'email' => draft.email,
                    'mobilePhone' => draft.mobile,
                    'privacyConsent' => true,
                    'language' => draft.customerLanguage,
                    'requestedAmount' => draft.amount,
                    'termMonths' => draft.term
                }));
                request.leadSource = SOURCE;
                request.channel = SOURCE;
                outcome = OptimaPortalService.register(request);
            }
            // The officer who created it owns the application (and a new lead), instead of the website default.
            ApplicationForm form = [
                SELECT Id, Name, Lead__c, Lead__r.CreatedDate FROM ApplicationForm WHERE Id = :outcome.formId WITH SYSTEM_MODE
            ];
            ApplicationForm change = new ApplicationForm(Id = form.Id, OwnerId = user.Id, Channel__c = SOURCE);
            if (existingCustomer && draft.amount != null) {
                change.Requested_Amount__c = draft.amount;
                change.Term_Months__c = draft.term;
            }
            Database.update(change, AccessLevel.SYSTEM_MODE);
            if (form.Lead__c != null && form.Lead__r.CreatedDate >= started.addSeconds(-1)) {
                Database.update(new Lead(Id = form.Lead__c, OwnerId = user.Id), false, AccessLevel.SYSTEM_MODE);
            }
            Database.delete(pending, AccessLevel.SYSTEM_MODE);
            OptimaCopilotService.rememberApplication(slackUser, form.Name);

            String done = ':white_check_mark: ' + (existingCustomer ? 'New application' : 'Lead and application') + ' *' + form.Name
                + '* created for *' + fullName(draft) + '*. ';
            done += outcome.result.emailSent == true
                ? draft.firstName + ' got an email at ' + draft.email + ' with the link to finish the application.'
                : ':warning: The email with the link couldn\'t be sent; resend it from the application page.';
            return done + '\n<' + LoanAgentService.recordUrl(form.Id) + '|Open ' + form.Name + ' in Salesforce>';
        } catch (OptimaPortalException e) {
            Database.rollback(sp);
            return problemText(e.getMessage()) + ' Tell me the correct details, or *cancel*.';
        }
    }

    @TestVisible
    private static String problemText(String code) {
        switch on code {
            when 'INVALID_EMAIL' { return ':warning: The email address isn\'t valid.'; }
            when 'INVALID_PHONE' { return ':warning: The mobile number isn\'t valid.'; }
            when 'INVALID_PRODUCT' { return ':warning: That product isn\'t available any more.'; }
            when 'AMOUNT_OUT_OF_RANGE' { return ':warning: The amount is outside the product\'s limits.'; }
            when 'TERM_OUT_OF_RANGE' { return ':warning: The term is outside the product\'s limits.'; }
            when 'REQUEST_INCOMPLETE' { return ':warning: Give both the amount and the term, or neither.'; }
            when 'UNDERAGE' { return ':warning: The customer is too young for this product.'; }
            when else { return ':warning: The lead couldn\'t be created (' + code + ').'; }
        }
    }

    // ---------- Draft storage ----------

    private static String save(String slackUser, Draft draft, String reply) {
        Database.upsert(new Optima_Copilot_Pending__c(
            Slack_User_Id__c = slackUser, Action__c = ACTION, Application__c = null, Amount__c = null,
            Detail__c = JSON.serialize(draft), Expires__c = Datetime.now().addMinutes(DRAFT_MINUTES)
        ), Optima_Copilot_Pending__c.Slack_User_Id__c, AccessLevel.SYSTEM_MODE);
        replyLanguage = draft.language;
        return reply;
    }

    private static Draft load(Optima_Copilot_Pending__c pending) {
        return String.isBlank(pending.Detail__c) ? new Draft() : (Draft) JSON.deserialize(pending.Detail__c, Draft.class);
    }

    // ---------- Products ----------

    private static List<Optima_Product__mdt> productCache;

    private static List<Optima_Product__mdt> products() {
        // The website's catalogue (Product records shown on the portal), so Slack offers exactly what customers can apply for.
        if (productCache == null) {
            productCache = OptimaPortalService.activePortalProducts();
        }
        return productCache;
    }

    private static Optima_Product__mdt productByCode(String code) {
        for (Optima_Product__mdt p : products()) {
            if (p.DeveloperName == code) {
                return p;
            }
        }
        return null;
    }

    /** The product by its English or Spanish name, or by a distinctive part of it ("working capital", "temporada"). */
    @TestVisible
    private static Optima_Product__mdt matchProduct(String said) {
        String wanted = plain(said);
        if (String.isBlank(wanted)) {
            return null;
        }
        for (Optima_Product__mdt p : products()) {
            if (wanted == plain(p.Name_EN__c) || wanted == plain(p.Name_ES__c) || wanted == plain(p.DeveloperName)) {
                return p;
            }
        }
        Optima_Product__mdt only;
        for (Optima_Product__mdt p : products()) {
            String en = plain(p.Name_EN__c);
            String es = plain(p.Name_ES__c);
            if ((String.isNotBlank(en) && (en.contains(wanted) || wanted.contains(en)))
                    || (String.isNotBlank(es) && (es.contains(wanted) || wanted.contains(es)))) {
                if (only != null && only.DeveloperName != p.DeveloperName) {
                    return null; // ambiguous
                }
                only = p;
            }
        }
        return only;
    }

    private static final Set<String> FILLER = new Set<String>{
        'loan', 'loans', 'credit', 'credito', 'creditos', 'prestamo', 'prestamos', 'de', 'del', 'la', 'el', 'para',
        'the', 'a', 'an', 'y', 'and', 'account', 'cuenta', 'product', 'producto'
    };

    /** Lower case, no accents, without the words every product name shares ("loan", "credito", "de"...). */
    private static String plain(String value) {
        if (value == null) {
            return null;
        }
        String s = value.toLowerCase()
            .replace('á', 'a').replace('é', 'e').replace('í', 'i').replace('ó', 'o').replace('ú', 'u').replace('ñ', 'n')
            .replaceAll('[^a-z0-9]', ' ');
        List<String> kept = new List<String>();
        for (String word : s.split(' ')) {
            if (String.isNotBlank(word) && !FILLER.contains(word)) {
                kept.add(word);
            }
        }
        return String.join(kept, ' ');
    }

    // ---------- Helpers ----------

    private static Map<String, Object> lead(Map<String, Object> intent) {
        Object value = intent.get('lead');
        return value instanceof Map<String, Object> ? (Map<String, Object>) value : new Map<String, Object>();
    }

    private static String language(Map<String, Object> intent, String fallback) {
        return intent.get('language') == 'es' ? 'es' : fallback;
    }

    private static String text(Map<String, Object> m, String key) {
        Object value = m.get(key);
        String s = value == null ? null : String.valueOf(value).trim();
        return String.isBlank(s) || s == 'null' ? null : s;
    }

    private static Decimal number(Map<String, Object> m, String key) {
        String s = text(m, key);
        if (s == null) {
            return null;
        }
        s = s.replaceAll('[^0-9.]', '');
        try {
            return String.isBlank(s) ? null : Decimal.valueOf(s);
        } catch (Exception e) {
            return null;
        }
    }

    private static Boolean fits(Optima_Product__mdt p, Decimal amount, Integer term) {
        return p.Product_Type__c == TYPE_LOAN && isWithin(amount, p.Min_Amount__c, p.Max_Amount__c)
            && (term == null || isWithin(term, p.Min_Term_Months__c, p.Max_Term_Months__c));
    }

    private static Boolean isWithin(Decimal value, Decimal minValue, Decimal maxValue) {
        return value != null && value > 0 && (minValue == null || value >= minValue) && (maxValue == null || value <= maxValue);
    }

    private static String range(Decimal minValue, Decimal maxValue, Boolean money) {
        String low = minValue == null ? null : (money ? '$' + LoanAgentService.amount(minValue) : String.valueOf(minValue.intValue()));
        String high = maxValue == null ? null : (money ? '$' + LoanAgentService.amount(maxValue) : String.valueOf(maxValue.intValue()));
        if (low != null && high != null) {
            return low + ' to ' + high;
        }
        return low != null ? 'from ' + low : (high != null ? 'up to ' + high : 'any amount');
    }

    private static String fullName(Draft draft) {
        return ((draft.firstName == null ? '' : draft.firstName) + ' ' + (draft.lastName == null ? '' : draft.lastName)).trim();
    }

    /** What we already know, for "Got it: María López, Working Capital Loan". */
    private static String known(Draft draft) {
        List<String> parts = new List<String>();
        if (String.isNotBlank(fullName(draft))) {
            parts.add(fullName(draft));
        }
        if (draft.email != null) {
            parts.add(draft.email);
        }
        if (draft.mobile != null) {
            parts.add(draft.mobile);
        }
        Optima_Product__mdt p = productByCode(draft.productCode);
        if (p != null) {
            parts.add(p.Name_EN__c);
        }
        return parts.isEmpty() ? null : String.join(parts, ', ');
    }
}
