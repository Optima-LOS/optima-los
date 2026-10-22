/**
 * Drafts the reviewer's comment for Submit for Manager Review (Loan Officer) and Final Approval (Loan Manager).
 *
 * Reads a few facts from the application (amount, term, credit grade, income, documents, the officer's note)
 * and asks the Einstein Models API for a 2-3 sentence comment, the same model call Optima Copilot uses.
 * Only amounts, grades and counts go to the model: never names, identity numbers, emails or files.
 * If the model is unavailable the draft is built from a template, so the reviewer always gets a starting text.
 * It is only a draft: the reviewer edits it, and nothing is saved until they confirm the decision.
 */
public with sharing class OptimaReviewDraftService {

    public static final String SUBMIT = 'Pending Manager Approval';
    public static final String APPROVE = 'Approved';
    public static final String REJECT = 'Rejected';
    public static final String MORE_INFO = 'More Information Required';
    private static final Set<String> DRAFTED = new Set<String>{ SUBMIT, APPROVE, REJECT, MORE_INFO };

    public class Draft {
        @AuraEnabled public String text;
        @AuraEnabled public Boolean aiGenerated;
    }

    /**
     * status is the decision being made: SUBMIT, APPROVE, REJECT (internal rejection reason) or MORE_INFO
     * (message to the applicant). approvedAmount is the manager's amount, if set.
     */
    @AuraEnabled
    public static Draft draftComment(Id applicationId, String status, Decimal approvedAmount) {
        if (!DRAFTED.contains(status)) {
            throw new AuraHandledException('Drafts are not available for this decision.');
        }
        // Throws if the reviewer can't see the application; the facts below are then read in system mode.
        Id visibleId = [SELECT Id FROM ApplicationForm WHERE Id = :applicationId WITH USER_MODE].Id;
        if (status == MORE_INFO) {
            return draftInformationRequest(visibleId, outstandingItems(visibleId));
        }
        Facts f = facts(visibleId, status == APPROVE && approvedAmount != null ? approvedAmount : null);
        return draft(f, status, UserInfo.getLanguage().startsWith('es'));
    }

    /**
     * Rejection reason from the document review panel. pendingRejections are documents rejected in this review but
     * not saved yet, one line each, e.g. "Proof of income: Blurry, cropped or unreadable".
     */
    @AuraEnabled
    public static Draft draftRejectionReason(Id applicationId, List<String> pendingRejections) {
        Id visibleId = [SELECT Id FROM ApplicationForm WHERE Id = :applicationId WITH USER_MODE].Id;
        Facts f = facts(visibleId, null);
        if (pendingRejections != null) {
            f.pendingRejections.addAll(pendingRejections);
        }
        return draft(f, REJECT, UserInfo.getLanguage().startsWith('es'));
    }

    private static Draft draft(Facts f, String status, Boolean spanish) {
        Draft d = new Draft();
        try {
            String text = OptimaCopilotService.generate(prompt(f, status, spanish));
            d.text = clean(text);
            // When the facts show no problem, always give the reviewer the full instruction to write their own reason.
            // If the model says "no risk" anyway, use the reason built from the facts (or the instruction to write one).
            if (status == REJECT && d.text != null && (d.text.containsIgnoreCase('no risk') || d.text.containsIgnoreCase('no muestran'))) {
                d.text = template(f, status, spanish);
            }
            d.aiGenerated = String.isNotBlank(d.text);
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'AI draft unavailable, using the template: ' + e.getMessage());
            d.aiGenerated = false;
        }
        if (!d.aiGenerated) {
            d.text = template(f, status, spanish);
        }
        return d;
    }

    /**
     * Drafts the message sent to the applicant with a request for more information.
     * items are the lines the reviewer's screen built: one per document, e.g. "Proof of income: Blurry (please upload again)".
     * Written in the applicant's language, because the message goes into their email.
     */
    @AuraEnabled
    public static Draft draftInformationRequest(Id applicationId, List<String> items) {
        // Throws if the reviewer can't see the application; the two fields are then read in system mode.
        Id visibleId = [SELECT Id FROM ApplicationForm WHERE Id = :applicationId WITH USER_MODE].Id;
        ApplicationForm a = [
            SELECT Product_Name__c, Preferred_Language__c FROM ApplicationForm WHERE Id = :visibleId WITH SYSTEM_MODE
        ];
        Boolean spanish = a.Preferred_Language__c == null || a.Preferred_Language__c.startsWith('es');
        List<String> lines = items == null ? new List<String>() : items;

        Draft d = new Draft();
        d.aiGenerated = false;
        if (!lines.isEmpty()) {
            try {
                d.text = clean(OptimaCopilotService.generate(String.join(new List<String>{
                    'You are a loan officer at Optima, a microfinance lender in El Salvador. Write the message to a loan applicant '
                        + 'asking for what is needed to continue reviewing their ' + value(a.Product_Name__c) + ' application.',
                    'Rules: one short friendly opening sentence, then one line per item starting with "• ", saying in plain words '
                        + 'what to send and, if given, what was wrong. Then one closing sentence saying they can upload it with the '
                        + 'link in this email. An item marked "additional document we need" is a new request from Optima, not '
                        + 'something the applicant forgot: word it as "we also need …", never as missing or not received. '
                        + 'No greeting with a name, no sign-off, no other text. Do not add items. '
                        + 'Write in ' + (spanish ? 'Spanish' : 'English') + '.',
                    'Items:',
                    '- ' + String.join(lines, '\n- ')
                }, '\n')));
                d.aiGenerated = String.isNotBlank(d.text);
            } catch (Exception e) {
                System.debug(LoggingLevel.WARN, 'AI draft unavailable, using the template: ' + e.getMessage());
            }
        }
        if (!d.aiGenerated) {
            d.text = lines.isEmpty() ? '' : (spanish
                    ? 'Para continuar con la revisión de tu solicitud, necesitamos lo siguiente:\n• '
                    : 'Please provide the following so we can continue reviewing your application:\n• ')
                + String.join(lines, '\n• ');
        }
        return d;
    }

    // ---------- facts ----------

    @TestVisible
    private class Facts {
        String product;
        Decimal requested;
        Decimal approved;
        Integer term;
        String grade;
        String category;
        Decimal capacity;
        String outcome;
        Decimal income;
        String employment;
        Decimal years;
        Integer docsRequired = 0;
        Integer docsVerified = 0;
        Integer docsRejected = 0;
        String officerComments;
        List<String> pendingRejections = new List<String>();
    }

    @TestVisible
    private static Facts facts(Id applicationId, Decimal approvedAmount) {
        ApplicationForm a = [
            SELECT Product_Name__c, Requested_Amount__c, Term_Months__c, Credit_Grade__c, Credit_Category__c,
                Repayment_Capacity__c, Credit_Grade_Outcome__c, Officer_Comments__c,
                Primary_Applicant__r.Monthly_Income__c, toLabel(Primary_Applicant__r.Employment_Type__c),
                Primary_Applicant__r.Years_In_Business__c
            FROM ApplicationForm WHERE Id = :applicationId WITH SYSTEM_MODE
        ];
        Facts f = new Facts();
        f.product = a.Product_Name__c;
        f.requested = a.Requested_Amount__c;
        f.approved = approvedAmount;
        f.term = a.Term_Months__c == null ? null : a.Term_Months__c.intValue();
        f.grade = a.Credit_Grade__c;
        f.category = a.Credit_Category__c;
        f.capacity = a.Repayment_Capacity__c;
        f.outcome = a.Credit_Grade_Outcome__c;
        f.income = a.Primary_Applicant__r?.Monthly_Income__c;
        f.employment = a.Primary_Applicant__r?.Employment_Type__c;
        f.years = a.Primary_Applicant__r?.Years_In_Business__c;
        f.officerComments = a.Officer_Comments__c;
        for (DocumentChecklistItem doc : [
            SELECT Status, IsRequired FROM DocumentChecklistItem WHERE ParentRecordId = :applicationId WITH SYSTEM_MODE
        ]) {
            if (doc.IsRequired) {
                f.docsRequired++;
                if (doc.Status == 'Accepted') {
                    f.docsVerified++;
                }
            }
            if (doc.Status == 'Rejected') {
                f.docsRejected++;
            }
        }
        return f;
    }

    // ---------- model prompt ----------

    @TestVisible
    private static String prompt(Facts f, String status, Boolean spanish) {
        if (status == REJECT) {
            List<String> lines = new List<String>{
                'You are a loan reviewer at Optima, a microfinance lender in El Salvador. Write the internal reason for rejecting '
                    + 'this loan application. It is kept in Salesforce and is not sent to the applicant.',
                'Rules: one sentence, at most 25 words, plain text. Start with "Rejected:" and give the main reason taken from '
                    + 'the facts: repayment capacity above the 50% limit, credit grade C or D, a weak bureau category, rejected or '
                    + 'unverified documents. Every "Rejected document" line is a problem and MUST be named in the '
                    + 'reason in your own words with what was wrong (do not copy the label). A LOWER capacity percentage is BETTER. Do not invent problems: if no fact shows one, '
                    + 'write exactly "' + noReasonText(spanish) + '". Write in ' + (spanish ? 'Spanish' : 'English') + '.',
                'Facts:'
            };
            lines.addAll(factLines(f, status));
            return String.join(lines, '\n');
        }
        List<String> lines = new List<String>{
            status == SUBMIT
                ? 'You are a Loan Officer at Optima, a microfinance lender in El Salvador. Write your comment for the Loan Manager '
                    + 'when sending this loan application for final approval.'
                : 'You are the Loan Manager at Optima, a microfinance lender in El Salvador. Write your comment recording the final '
                    + 'approval of this loan application.',
            'Rules: at most 2 short sentences and 35 words, plain text, no greeting, no sign-off, no bullet points. '
                + (status == SUBMIT
                    ? 'Lead with your recommendation to the Loan Manager (for example "Recommend approval."), then the key reasons: '
                        + 'grade, capacity, documents. '
                    : 'This is the FINAL decision, not a recommendation: start with "Approved" and the amount being approved and '
                        + 'the term, then the key reasons in a few words, and say it agrees with the Loan Officer if their comment '
                        + 'recommends approval. Never write "I recommend". ')
                + 'Use only the facts below; '
                + 'do not invent figures or repeat the amount if not needed. A LOWER capacity percentage is BETTER '
                + '(less of the income goes to the loan); only capacity above the 50% limit is a risk. '
                + 'Mention a risk only if a fact shows one. '
                + 'Write in ' + (spanish ? 'Spanish' : 'English') + '. Amounts are in USD.',
            'Facts:'
        };
        lines.addAll(factLines(f, status));
        return String.join(lines, '\n');
    }

    private static List<String> factLines(Facts f, String status) {
        List<String> out = new List<String>();
        out.add('- Product: ' + value(f.product));
        out.add('- Requested amount: ' + money(f.requested) + ' over ' + (f.term == null ? 'an unknown term' : f.term + ' months'));
        if (f.approved != null) {
            out.add('- Amount being approved: ' + money(f.approved));
        }
        out.add('- Credit grade: ' + value(f.grade) + ', bureau category ' + value(f.category)
            + ', repayment capacity ' + (f.capacity == null ? 'not calculated' : f.capacity.setScale(1) + '% of monthly income')
            + ', outcome ' + value(f.outcome) + (f.capacity == null ? '. The credit grade has not been fetched yet.'
                : '. Policy limit for capacity is 50%.'));
        out.add('- Applicant monthly income: ' + money(f.income) + ', employment ' + value(f.employment)
            + (f.years == null ? '' : ', ' + f.years + ' years in business'));
        out.add('- Required documents verified: ' + f.docsVerified + ' of ' + f.docsRequired
            + (f.docsRejected > 0 ? ' (' + f.docsRejected + ' rejected)' : ''));
        for (String doc : f.pendingRejections) {
            out.add('- Rejected document (problem found in this review): ' + doc.abbreviate(300));
        }
        // Only the manager sees the officer's recommendation. Before submission this field can still hold an
        // earlier information request sent to the applicant, which is not current.
        if (status == APPROVE && String.isNotBlank(f.officerComments)) {
            out.add('- Loan Officer comment: ' + f.officerComments.abbreviate(500));
        }
        return out;
    }

    // ---------- fallback template ----------

    @TestVisible
    private static String template(Facts f, String status, Boolean spanish) {
        if (status == REJECT) {
            List<String> reasons = new List<String>();
            if (f.capacity != null && f.capacity > 50) {
                reasons.add((spanish ? 'capacidad de pago ' : 'repayment capacity ') + f.capacity.setScale(1)
                    + (spanish ? '% sobre el límite de 50%' : '% above the 50% limit'));
            }
            if (f.grade == 'C' || f.grade == 'D') {
                reasons.add((spanish ? 'calificación ' : 'credit grade ') + f.grade);
            }
            if (f.docsRejected > 0) {
                reasons.add(f.docsRejected + (spanish ? ' documento(s) rechazado(s)' : ' rejected document(s)'));
            }
            for (String doc : f.pendingRejections) {
                reasons.add(doc);
            }
            return reasons.isEmpty() ? noReasonText(spanish)
                : (spanish ? 'Rechazada: ' : 'Rejected: ') + String.join(reasons, '; ') + '.';
        }
        String docs = f.docsVerified + (spanish ? ' de ' : ' of ') + f.docsRequired;
        String grade = String.isBlank(f.grade) ? (spanish ? 'sin calificación' : 'not graded')
            : (spanish ? 'calificación ' : 'grade ') + f.grade + (String.isBlank(f.category) ? '' : ' (' + f.category + ')');
        String capacity = f.capacity == null ? '' : (spanish ? ', capacidad ' : ', capacity ') + f.capacity.setScale(1) + '%';
        String loan = money(f.approved != null ? f.approved : f.requested) + (f.term == null ? '' : ' / ' + f.term + (spanish ? ' meses' : ' months'));
        if (status == SUBMIT) {
            return spanish
                ? 'Recomiendo aprobar ' + loan + '. ' + capitalize(grade) + capacity + '; ingreso mensual ' + money(f.income)
                    + '. Documentos requeridos verificados: ' + docs + '.'
                : 'Recommend approval of ' + loan + '. ' + capitalize(grade) + capacity + '; monthly income ' + money(f.income)
                    + '. Required documents verified: ' + docs + '.';
        }
        return spanish
            ? 'Aprobado por ' + loan + ', en línea con la recomendación del Asesor. ' + capitalize(grade) + capacity
                + '; documentos verificados: ' + docs + '.'
            : 'Approved at ' + loan + ', in line with the Loan Officer\'s recommendation. ' + capitalize(grade) + capacity
                + '; documents verified: ' + docs + '.';
    }

    // ---------- helpers ----------

    private static String noReasonText(Boolean spanish) {
        return spanish
            ? 'Los datos de la solicitud no muestran un riesgo. Escribe el motivo del rechazo.'
            : 'The application facts show no risk. Write the reason for rejecting.';
    }

    /** What the applicant still has to send, from the saved review: rejected documents and required ones not uploaded. */
    @TestVisible
    private static List<String> outstandingItems(Id applicationId) {
        List<String> items = new List<String>();
        for (DocumentChecklistItem doc : [
            SELECT Name, Status, IsRequired, Comments, Content_Document_Id__c
            FROM DocumentChecklistItem WHERE ParentRecordId = :applicationId WITH SYSTEM_MODE
            ORDER BY Sort_Order__c ASC NULLS LAST
        ]) {
            if (doc.Status == 'Rejected') {
                items.add(doc.Name + (String.isBlank(doc.Comments) ? '' : ': ' + doc.Comments) + ' (please upload again)');
            } else if (doc.IsRequired && doc.Status != 'Accepted' && String.isBlank(doc.Content_Document_Id__c)) {
                items.add(doc.Name + ' (not uploaded yet)');
            }
        }
        return items;
    }

    @TestVisible
    private static String clean(String text) {
        if (text == null) {
            return null;
        }
        String t = text.trim();
        if (t.length() > 1 && t.startsWith('"') && t.endsWith('"')) {
            t = t.substring(1, t.length() - 1).trim();
        }
        return t.abbreviate(2000);
    }

    private static String value(String s) {
        return String.isBlank(s) ? 'not recorded' : s;
    }

    private static String capitalize(String s) {
        return String.isBlank(s) ? s : s.substring(0, 1).toUpperCase() + s.substring(1);
    }

    private static String money(Decimal d) {
        return d == null ? 'not recorded' : '$' + d.setScale(2).format();
    }
}
