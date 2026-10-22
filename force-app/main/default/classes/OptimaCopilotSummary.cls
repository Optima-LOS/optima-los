/**
 * Optima Loan Agent's application summary in Slack ("summarize AF-12"), also shown in the Approve / Reject pop-up.
 * The facts (amounts, status, documents, history, affordability) come straight from Salesforce and are laid out
 * as a Slack card; the AI (Einstein Models API) only adds its judgement: assessment, strengths, risks,
 * recommendation and next step, returned as JSON. If the AI is unavailable the card is sent without that part.
 * Never contains identity numbers, contact details or files.
 */
public without sharing class OptimaCopilotSummary {

    public static final Set<String> RECOMMENDATIONS = new Set<String>{
        'continue_review', 'request_information', 'ready_for_manager', 'approve', 'consider_rejection', 'wait_for_applicant', 'closed'
    };

    public class Data {
        public Id appId;
        public String name;
        public String url;
        public String applicant;
        public String product;
        public String status;
        public String owner;
        public Boolean queueOwned = false;
        public String channel;
        public String purpose;
        public Decimal requested;
        public Decimal approved;
        public Decimal term;
        public Decimal income;
        public String employment;
        public String occupation;
        public String business;
        public Decimal yearsInBusiness;
        public Decimal repayment;
        public Decimal incomeShare;
        public Integer daysSinceSubmitted;
        public Integer docsTotal = 0;
        public Integer docsVerified = 0;
        public Integer docsPending = 0;
        public Integer docsRejected = 0;
        public Integer docsMissing = 0;
        public List<Doc> docs = new List<Doc>();
        public Integer infoRequests = 0;
        public List<String> history = new List<String>();
        public String officerComment;
        public String managerComment;
        public String infoRequested;
        public String rejectionReason;
        public String nextStep;
    }

    public class Doc {
        public String name;
        public String state;
        public Boolean required;
        public String note;
    }

    // ---------- Facts ----------

    public static Data build(Id appId) {
        ApplicationForm a = [
            SELECT Id, Name, Status__c, OwnerId, Owner.Name, Product_Name__c, Requested_Amount__c, Approved_Amount__c,
                Term_Months__c, Loan_Purpose__c, Channel__c, Submitted_Date__c, Information_Requested__c, Rejection_Reason__c,
                Officer_Comments__c, Officer_Reviewed_By__r.Name, Manager_Comments__c, Manager_Reviewed_By__r.Name,
                Primary_Applicant__r.FirstName, Primary_Applicant__r.LastName, Primary_Applicant__r.Employment_Type__c,
                Primary_Applicant__r.Occupation__c, Primary_Applicant__r.Employer_Business_Name__c,
                Primary_Applicant__r.Years_In_Business__c, Primary_Applicant__r.Monthly_Income__c
            FROM ApplicationForm WHERE Id = :appId WITH SYSTEM_MODE
        ];
        Data d = new Data();
        d.appId = a.Id;
        d.name = a.Name;
        d.url = LoanAgentService.recordUrl(a.Id);
        d.applicant = LoanAgentService.applicantName(a);
        d.product = a.Product_Name__c;
        d.status = a.Status__c;
        d.owner = a.Owner?.Name;
        d.queueOwned = a.OwnerId != null && a.OwnerId.getSObjectType() == Group.SObjectType;
        d.channel = a.Channel__c;
        d.purpose = a.Loan_Purpose__c;
        d.requested = a.Requested_Amount__c;
        d.approved = a.Approved_Amount__c;
        d.term = a.Term_Months__c;
        d.daysSinceSubmitted = a.Submitted_Date__c == null ? null
            : Integer.valueOf((Datetime.now().getTime() - a.Submitted_Date__c.getTime()) / 86400000L);
        d.officerComment = a.Officer_Comments__c;
        d.managerComment = a.Manager_Comments__c;
        d.infoRequested = a.Status__c == 'More Information Required' ? a.Information_Requested__c : null;
        d.rejectionReason = a.Rejection_Reason__c;

        Applicant p = a.Primary_Applicant__r;
        if (p != null) {
            d.income = p.Monthly_Income__c;
            d.employment = label(Applicant.Employment_Type__c, p.Employment_Type__c);
            d.occupation = p.Occupation__c;
            d.business = p.Employer_Business_Name__c;
            d.yearsInBusiness = p.Years_In_Business__c;
        }
        // Repayment before interest (no rate is stored on the product): amount / term, and its share of income.
        if (d.requested != null && d.term != null && d.term > 0) {
            d.repayment = (d.requested / d.term).setScale(0, RoundingMode.HALF_UP);
            if (d.income != null && d.income > 0) {
                d.incomeShare = (d.repayment * 100 / d.income).setScale(0, RoundingMode.HALF_UP);
            }
        }

        for (DocumentChecklistItem item : OptimaDocumentChecklistService.itemsForApplication(appId)) {
            Doc doc = new Doc();
            doc.name = item.Name;
            doc.required = item.IsRequired;
            d.docsTotal++;
            switch on item.Status {
                when 'Accepted' {
                    doc.state = 'verified';
                    d.docsVerified++;
                }
                when 'Rejected' {
                    doc.state = 'rejected';
                    d.docsRejected++;
                    doc.note = item.Comments;
                }
                when 'Pending' {
                    doc.state = 'uploaded';
                    d.docsPending++;
                }
                when else {
                    doc.state = 'missing';
                    d.docsMissing++;
                }
            }
            d.docs.add(doc);
        }

        for (Application_Review__c r : [
            SELECT Action__c, Reviewed_By__r.Name, Reviewed_Date__c, Comments__c FROM Application_Review__c
            WHERE Application__c = :appId WITH SYSTEM_MODE ORDER BY Reviewed_Date__c DESC LIMIT 20
        ]) {
            if (r.Action__c == 'More Information Requested') {
                d.infoRequests++;
            }
            if (d.history.size() < 4) {
                d.history.add(r.Action__c + ' · ' + nz(r.Reviewed_By__r?.Name)
                    + (r.Reviewed_Date__c == null ? '' : ' · ' + r.Reviewed_Date__c.format('d MMM')));
            }
        }
        d.nextStep = LoanAgentService.nextSteps(LoanAgentService.findApplication(a.Name)).replace('\n', ' ');
        return d;
    }

    /** The facts as text, for the AI. */
    public static String facts(Data d) {
        List<String> f = new List<String>{
            'Application ' + d.name + ': ' + d.applicant + ', ' + nz(d.product) + ', requested ' + money(d.requested)
                + (d.term == null ? '' : ' over ' + d.term.intValue() + ' months') + (d.approved == null ? '' : ', approved ' + money(d.approved)),
            'Status: ' + nz(d.status) + ', owner ' + nz(d.owner) + (d.queueOwned ? ' (queue, nobody has taken it)' : '')
                + (d.daysSinceSubmitted == null ? '' : ', submitted ' + d.daysSinceSubmitted + ' days ago'),
            'Purpose: ' + nz(d.purpose),
            'Applicant: ' + nz(d.employment) + (d.occupation == null ? '' : ', ' + d.occupation)
                + (d.business == null ? '' : ', business "' + d.business + '"')
                + (d.yearsInBusiness == null ? '' : ', ' + d.yearsInBusiness + ' years in business')
                + ', monthly income ' + (d.income == null ? 'not given' : money(d.income)),
            'Repayment before interest: ' + (d.repayment == null ? 'unknown' : money(d.repayment) + ' per month')
                + (d.incomeShare == null ? '' : ' = ' + d.incomeShare + '% of monthly income'),
            'Documents: ' + d.docsVerified + ' of ' + d.docsTotal + ' verified by the reviewer, ' + d.docsPending
                + ' uploaded and waiting for the reviewer to check them, ' + d.docsRejected + ' rejected by the reviewer, '
                + d.docsMissing + ' not uploaded yet'
        };
        for (Doc doc : d.docs) {
            if (doc.state != 'verified') {
                f.add('- ' + doc.name + (doc.required ? ' (required)' : ' (optional)') + ': '
                    + (doc.state == 'uploaded' ? 'uploaded, reviewer has not checked it yet' : doc.state == 'missing' ? 'not uploaded yet' : doc.state)
                    + (String.isBlank(doc.note) ? '' : ' (' + doc.note.abbreviate(160) + ')'));
            }
        }
        f.add('Information requested from the applicant ' + d.infoRequests + ' time(s)'
            + (d.infoRequested != null ? '; the applicant has NOT answered yet; waiting for: ' + d.infoRequested.abbreviate(250)
                : d.infoRequests > 0 ? '; the applicant has since resubmitted, so those requests are answered' : ''));
        // An old information request is not a current comment once the applicant has resubmitted.
        if (d.officerComment != null && (d.infoRequested != null || !d.officerComment.startsWith('Please provide'))) {
            f.add('Loan officer comment: ' + d.officerComment.abbreviate(250));
        }
        if (d.managerComment != null) {
            f.add('Loan manager comment: ' + d.managerComment.abbreviate(250));
        }
        if (d.rejectionReason != null) {
            f.add('Rejection reason: ' + d.rejectionReason.abbreviate(250));
        }
        f.add('Decisions (latest first): ' + (d.history.isEmpty() ? 'none yet' : String.join(d.history, '; ')));
        f.add('System next step: ' + nz(d.nextStep));
        return String.join(f, '\n');
    }

    public static String prompt(Data d, String language) {
        return String.join(new List<String>{
            'You are a senior credit reviewer at Optima, a microfinance lender in El Salvador, briefing a loan officer or loan manager in Slack.',
            'Use ONLY the facts below; never invent numbers, documents or events; never mention identity numbers.',
            'Return ONLY a JSON object (no markdown) with:',
            '"assessment": 2 short sentences: where the application stands and how strong it looks.',
            '"strengths": 0 to 3 short phrases (e.g. "6 years in business", "repayment is 12% of income").',
            '"risks": 0 to 3 short, concrete phrases (rejected or missing documents, repeated information requests, repayment above 35% of income, long wait, missing income).',
            '"recommendation": one of continue_review, request_information, ready_for_manager, approve, consider_rejection, wait_for_applicant, closed.',
            '"next_step": one short imperative sentence for the reviewer.',
            'Rules:',
            '- "uploaded, reviewer has not checked it yet" is NOT missing: the reviewer must verify it. Never call such documents missing.',
            '- Status Approved or Rejected: recommendation closed.',
            '- Status More Information Required: wait_for_applicant.',
            '- Any required document uploaded but not checked: continue_review, next step is to verify those documents (name how many).',
            '- Any required document rejected or not uploaded (and status is not More Information Required): request_information, naming the documents.',
            '- All required documents verified, status Submitted or Under Review: ready_for_manager. Status Pending Manager Approval: approve.',
            '- Use consider_rejection only for serious problems such as repayment above 50% of income together with no income evidence.',
            '- Answered information requests are history, not a current risk; a high number of them can be mentioned as a minor risk.',
            'Write the text values in ' + (language == 'es' ? 'Spanish as used in El Salvador' : 'English') + '.',
            'Facts:',
            facts(d)
        }, '\n');
    }

    /** The AI's JSON, or null if it isn't usable. */
    public static Map<String, Object> parseAi(String content) {
        try {
            Integer start = content.indexOf('{');
            Integer finish = content.lastIndexOf('}');
            Map<String, Object> ai = (Map<String, Object>) JSON.deserializeUntyped(content.substring(start, finish + 1));
            return ai.get('assessment') == null ? null : ai;
        } catch (Exception e) {
            return null;
        }
    }

    // ---------- Slack card ----------

    private static final Map<String, Map<String, String>> LABELS = new Map<String, Map<String, String>>{
        'en' => new Map<String, String>{
            'title' => 'Summary', 'requested' => 'Requested', 'repayment' => 'Repayment before interest', 'income' => 'Monthly income',
            'business' => 'Business', 'documents' => 'Documents', 'verified' => 'verified', 'assessment' => 'Assessment',
            'strengths' => 'Strengths', 'risks' => 'Watch out', 'next' => 'Next step', 'history' => 'Decisions',
            'none' => 'none yet', 'waiting' => 'waiting', 'days' => 'd', 'owner' => 'owner', 'queue' => 'in queue',
            'ofIncome' => 'of income', 'perMonth' => '/month', 'months' => 'months', 'notGiven' => 'not given',
            'years' => 'years', 'open' => 'Open application', 'btnApprove' => 'Approve', 'btnReject' => 'Reject', 'btnAssign' => 'Assign to me',
            'missing' => 'not uploaded', 'uploaded' => 'waiting to be checked', 'rejected' => 'rejected', 'allVerified' => 'All documents verified',
            'ai' => 'Assessment by Optima Loan Agent (AI) from Salesforce data. Check before deciding.',
            'noAi' => 'AI assessment unavailable right now; facts from Salesforce.',
            'loading' => ':hourglass_flowing_sand: AI assessment loading… the facts above are from Salesforce.',
            'continue_review' => 'Continue the review', 'request_information' => 'Request more information',
            'ready_for_manager' => 'Ready to send to the manager', 'approve' => 'Ready for final approval',
            'consider_rejection' => 'Consider rejecting', 'wait_for_applicant' => 'Waiting for the applicant', 'closed' => 'Decision made'
        },
        'es' => new Map<String, String>{
            'title' => 'Resumen', 'requested' => 'Solicitado', 'repayment' => 'Cuota sin intereses', 'income' => 'Ingreso mensual',
            'business' => 'Negocio', 'documents' => 'Documentos', 'verified' => 'verificados', 'assessment' => 'Evaluación',
            'strengths' => 'Fortalezas', 'risks' => 'Atención', 'next' => 'Siguiente paso', 'history' => 'Decisiones',
            'none' => 'ninguna aún', 'waiting' => 'esperando', 'days' => 'd', 'owner' => 'responsable', 'queue' => 'en cola',
            'ofIncome' => 'del ingreso', 'perMonth' => '/mes', 'months' => 'meses', 'notGiven' => 'no indicado',
            'years' => 'años', 'open' => 'Abrir solicitud', 'btnApprove' => 'Aprobar', 'btnReject' => 'Rechazar', 'btnAssign' => 'Asignarme',
            'missing' => 'no subido', 'uploaded' => 'pendiente de revisión', 'rejected' => 'rechazado', 'allVerified' => 'Todos los documentos verificados',
            'ai' => 'Evaluación de Optima Loan Agent (IA) con datos de Salesforce. Verifique antes de decidir.',
            'noAi' => 'Evaluación de IA no disponible; datos de Salesforce.',
            'loading' => ':hourglass_flowing_sand: Cargando evaluación de IA… los datos de arriba son de Salesforce.',
            'continue_review' => 'Continuar la revisión', 'request_information' => 'Solicitar más información',
            'ready_for_manager' => 'Lista para enviar al gerente', 'approve' => 'Lista para aprobación final',
            'consider_rejection' => 'Considerar rechazo', 'wait_for_applicant' => 'Esperando al solicitante', 'closed' => 'Decisión tomada'
        }
    };

    private static final Map<String, String> STATUS_EMOJI = new Map<String, String>{
        'Submitted' => ':large_blue_circle:', 'Under Review' => ':mag:', 'More Information Required' => ':hourglass_flowing_sand:',
        'Pending Manager Approval' => ':bust_in_silhouette:', 'Approved' => ':white_check_mark:', 'Rejected' => ':x:'
    };

    private static final Map<String, String> RECOMMENDATION_EMOJI = new Map<String, String>{
        'continue_review' => ':large_blue_circle:', 'request_information' => ':large_yellow_circle:',
        'ready_for_manager' => ':large_green_circle:', 'approve' => ':large_green_circle:', 'consider_rejection' => ':red_circle:',
        'wait_for_applicant' => ':hourglass_flowing_sand:', 'closed' => ':white_circle:'
    };

    public static List<Object> blocks(Data d, Map<String, Object> ai, String language) {
        return render(d, ai, language, false, true);
    }

    /** For the Approve / Reject pop-up: no buttons; pending shows that the AI assessment is still loading. */
    public static List<Object> modalBlocks(Data d, Map<String, Object> ai, String language, Boolean pending) {
        return render(d, ai, language, pending, false);
    }

    private static List<Object> render(Data d, Map<String, Object> ai, String language, Boolean pending, Boolean withButtons) {
        Map<String, String> l = LABELS.get(language == 'es' ? 'es' : 'en');
        List<Object> blocks = new List<Object>();
        blocks.add(new Map<String, Object>{ 'type' => 'header', 'text' => new Map<String, Object>{
            'type' => 'plain_text', 'emoji' => true, 'text' => (':clipboard: ' + d.name + ' · ' + l.get('title')).abbreviate(150) } });
        blocks.add(section('*' + d.applicant + '* · ' + nz(d.product) + '\n'
            + (STATUS_EMOJI.containsKey(d.status) ? STATUS_EMOJI.get(d.status) + ' ' : '') + '*' + nz(d.status) + '*'
            + ' · ' + l.get('owner') + ' ' + (d.queueOwned ? nz(d.owner) + ' (' + l.get('queue') + ')' : nz(d.owner))
            + (d.daysSinceSubmitted == null ? '' : ' · ' + l.get('waiting') + ' ' + d.daysSinceSubmitted + l.get('days'))));

        List<String> fields = new List<String>{
            '*' + l.get('requested') + '*\n' + money(d.requested) + (d.term == null ? '' : ' · ' + d.term.intValue() + ' ' + l.get('months')),
            '*' + l.get('repayment') + '*\n' + (d.repayment == null ? '—' : '≈ ' + money(d.repayment) + l.get('perMonth')
                + (d.incomeShare == null ? '' : ' · ' + d.incomeShare + '% ' + l.get('ofIncome') + (d.incomeShare > 35 ? ' :warning:' : ''))),
            '*' + l.get('income') + '*\n' + (d.income == null ? l.get('notGiven') + ' :warning:' : money(d.income)),
            '*' + l.get('business') + '*\n' + nz(d.employment)
                + (d.yearsInBusiness == null ? '' : ' · ' + d.yearsInBusiness.stripTrailingZeros().toPlainString() + ' ' + l.get('years'))
        };
        blocks.add(new Map<String, Object>{ 'type' => 'section', 'fields' => mrkdwnList(fields) });

        // Documents: one square per document, then only the ones that need attention.
        String bar = '';
        List<String> attention = new List<String>();
        for (Doc doc : d.docs) {
            bar += doc.state == 'verified' ? ':large_green_square:' : doc.state == 'rejected' ? ':large_red_square:'
                : doc.state == 'uploaded' ? ':large_yellow_square:' : ':white_large_square:';
            if (doc.state != 'verified' && attention.size() < 5) {
                attention.add('• ' + doc.name + ' — ' + l.get(doc.state) + (String.isBlank(doc.note) ? '' : ': _' + doc.note.abbreviate(120) + '_'));
            }
        }
        if (d.docsTotal > 0) {
            blocks.add(section('*' + l.get('documents') + '*  ' + bar + '  ' + d.docsVerified + '/' + d.docsTotal + ' ' + l.get('verified')
                + '\n' + (attention.isEmpty() ? l.get('allVerified') + ' :white_check_mark:' : String.join(attention, '\n'))));
        }

        blocks.add(new Map<String, Object>{ 'type' => 'divider' });
        if (ai != null) {
            blocks.add(section('*' + l.get('assessment') + '*\n' + String.valueOf(ai.get('assessment')).abbreviate(600)));
            String strengths = bullets(ai.get('strengths'));
            String risks = bullets(ai.get('risks'));
            if (strengths != null || risks != null) {
                List<String> two = new List<String>();
                two.add('*' + l.get('strengths') + '*\n' + (strengths == null ? '—' : strengths));
                two.add('*' + l.get('risks') + '*\n' + (risks == null ? '—' : risks));
                blocks.add(new Map<String, Object>{ 'type' => 'section', 'fields' => mrkdwnList(two) });
            }
            String rec = String.valueOf(ai.get('recommendation'));
            String recLine = RECOMMENDATIONS.contains(rec) ? RECOMMENDATION_EMOJI.get(rec) + ' *' + l.get(rec) + '*' : '';
            String next = ai.get('next_step') == null ? d.nextStep : String.valueOf(ai.get('next_step'));
            blocks.add(section(recLine + (recLine == '' ? '' : '\n') + '*' + l.get('next') + ':* ' + nz(next).abbreviate(300)));
        } else {
            blocks.add(section('*' + l.get('next') + ':* ' + nz(d.nextStep).abbreviate(300)));
        }

        blocks.add(new Map<String, Object>{ 'type' => 'context', 'elements' => mrkdwnList(new List<String>{
            '*' + l.get('history') + ':* ' + (d.history.isEmpty() ? l.get('none') : String.join(d.history, '  ·  ')),
            ai != null ? l.get('ai') : pending ? l.get('loading') : l.get('noAi')
        }) });
        if (!withButtons) {
            return blocks;
        }

        List<Object> buttons = new List<Object>{ new Map<String, Object>{
            'type' => 'button', 'action_id' => 'optima_link_summary', 'url' => d.url,
            'text' => new Map<String, Object>{ 'type' => 'plain_text', 'text' => l.get('open') } } };
        if (d.status == 'Pending Manager Approval') {
            buttons.add(action(l.get('btnApprove'), OptimaSlackActions.APPROVE, d.appId, 'primary'));
            buttons.add(action(l.get('btnReject'), OptimaSlackActions.REJECT, d.appId, 'danger'));
        } else if (d.queueOwned && d.status != 'Approved' && d.status != 'Rejected') {
            buttons.add(action(l.get('btnAssign'), OptimaSlackActions.ASSIGN, d.appId, 'primary'));
        }
        blocks.add(new Map<String, Object>{ 'type' => 'actions', 'elements' => buttons });
        return blocks;
    }

    /** Plain-text version (notifications, and when blocks can't be shown). */
    public static String text(Data d) {
        return d.name + ' · ' + d.applicant + ' · ' + nz(d.product) + ' · ' + money(d.requested) + '\n'
            + nz(d.status) + ' · documents ' + d.docsVerified + '/' + d.docsTotal + ' verified\n'
            + 'Next step: ' + nz(d.nextStep);
    }

    // ---------- helpers ----------

    private static String bullets(Object value) {
        if (!(value instanceof List<Object>)) {
            return null;
        }
        List<String> out = new List<String>();
        for (Object o : (List<Object>) value) {
            if (o != null && String.isNotBlank(String.valueOf(o)) && out.size() < 3) {
                out.add('• ' + String.valueOf(o).abbreviate(140));
            }
        }
        return out.isEmpty() ? null : String.join(out, '\n');
    }

    private static Map<String, Object> action(String label, String actionId, Id value, String style) {
        return new Map<String, Object>{
            'type' => 'button', 'action_id' => actionId, 'value' => String.valueOf(value), 'style' => style,
            'text' => new Map<String, Object>{ 'type' => 'plain_text', 'text' => label } };
    }

    private static Map<String, Object> section(String text) {
        return new Map<String, Object>{ 'type' => 'section', 'text' => new Map<String, Object>{ 'type' => 'mrkdwn', 'text' => text.abbreviate(3000) } };
    }

    private static List<Object> mrkdwnList(List<String> texts) {
        List<Object> out = new List<Object>();
        for (String t : texts) {
            out.add(new Map<String, Object>{ 'type' => 'mrkdwn', 'text' => t.abbreviate(2000) });
        }
        return out;
    }

    private static String money(Decimal value) {
        return value == null ? '—' : LoanAgentService.amount(value);
    }

    private static String nz(Object value) {
        return value == null || String.isBlank(String.valueOf(value)) ? '—' : String.valueOf(value);
    }

    private static String label(Schema.SObjectField field, String value) {
        if (String.isBlank(value)) {
            return null;
        }
        for (Schema.PicklistEntry e : field.getDescribe().getPicklistValues()) {
            if (e.getValue() == value) {
                return e.getLabel();
            }
        }
        return value;
    }
}