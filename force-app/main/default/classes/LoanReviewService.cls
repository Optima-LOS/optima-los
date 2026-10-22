/**
 * Two-level loan review decisions (Loan Officer, then Loan Manager).
 * Shared by the Optima Loan Review Assistant agent and any Salesforce screen.
 *
 * The caller must be able to see the application (read in user mode) and hold the
 * custom permission for the current review stage. Once both checks pass, the
 * service writes the decision, audit entry and Lead changes in system mode, so
 * reviewers don't need edit access to every application.
 * Every decision is all-or-nothing: on any failure nothing is saved.
 * Slack messages are sent by ApplicationFormTrigger when the status changes.
 */
public with sharing class LoanReviewService {

    public static final String OFFICER_PERMISSION = 'Loan_Officer_Review';
    public static final String MANAGER_PERMISSION = 'Loan_Manager_Decision';

    private static final String OFFICER_STAGE = 'Loan Officer';
    private static final String MANAGER_STAGE = 'Loan Manager';

    private static final Set<String> OFFICER_STATUSES = new Set<String>{ 'Submitted', 'Under Review' };
    private static final String PENDING_MANAGER = 'Pending Manager Approval';
    private static final String MORE_INFO = 'More Information Required';
    private static final String APPROVED = 'Approved';
    private static final String REJECTED = 'Rejected';

    // The org's Lead status that represents the spec's "Disqualified".
    @TestVisible private static final String LEAD_DISQUALIFIED_STATUS = 'Unqualified';

    public class ReviewException extends Exception {}

    /**
     * Set to true by OptimaApplicationRecordController, so outcome messages shown on the internal record page follow
     * the user's Salesforce language (OptimaLosI18n). The agent, Slack and Copilot callers leave it false and always
     * get the English text below, unchanged.
     */
    public static Boolean localizeMessages = false;

    public class Outcome {
        public Boolean success;
        public String message;

        Outcome(Boolean success, String message) {
            this.success = success;
            this.message = message;
        }
    }

    // ---------- Decisions ----------

    // Loan Officer: Submitted / Under Review -> Pending Manager Approval.
    public static Outcome approveForManagerReview(String applicationKey, String comments) {
        Savepoint sp = Database.setSavepoint();
        try {
            ApplicationForm app = load(applicationKey);
            if (!OFFICER_STATUSES.contains(app.Status__c)) {
                throw new ReviewException(msg(app.Name + ' is ' + app.Status__c
                    + '. Only Submitted or Under Review applications can be approved for manager review.',
                    '{0} está {1}. Solo las solicitudes Enviadas o En revisión se pueden enviar al gerente.',
                    new List<Object>{ app.Name, OptimaLosI18n.valueLabel(app.Status__c) }));
            }
            requirePermission(OFFICER_STAGE);
            requireVerifiedDocuments(app);
            requireCreditGrade(app);

            String previous = app.Status__c;
            app.Status__c = PENDING_MANAGER;
            stampReviewer(app, OFFICER_STAGE, comments);
            WRITER.logReview(app, OFFICER_STAGE, 'Approved for Manager Review', previous, comments);
            WRITER.save(app);
            return new Outcome(true, msg(app.Name + ' approved for manager review. Status is now '
                + PENDING_MANAGER + ' and the Loan Manager has been notified.',
                '{0} se envió al gerente para su revisión. El estado ahora es Pendiente de aprobación del gerente '
                + 'y se notificó al gerente de crédito.', new List<Object>{ app.Name }));
        } catch (Exception e) {
            return fail(sp, e);
        }
    }

    // Loan Officer or Loan Manager, depending on the current stage. Reason is mandatory.
    public static Outcome reject(String applicationKey, String rejectionReason) {
        Savepoint sp = Database.setSavepoint();
        try {
            if (String.isBlank(rejectionReason)) {
                throw new ReviewException(msg('A rejection reason is required.', 'Se requiere un motivo de rechazo.', null));
            }
            ApplicationForm app = load(applicationKey);
            String stage = currentStage(app);
            requirePermission(stage);

            String previous = app.Status__c;
            app.Status__c = REJECTED;
            app.Rejection_Reason__c = rejectionReason.trim();
            stampReviewer(app, stage, rejectionReason);
            WRITER.logReview(app, stage, 'Rejected', previous, rejectionReason);
            Boolean leadDisqualified = WRITER.disqualifyLead(app);
            WRITER.save(app);
            return new Outcome(true, msg(app.Name + ' rejected at the ' + stage + ' stage and closed.'
                + (leadDisqualified ? ' The Lead is now ' + LEAD_DISQUALIFIED_STATUS + '.' : ''),
                '{0} fue rechazada en la etapa de {1} y se cerró.'
                + (leadDisqualified ? ' El prospecto ahora está {2}.' : ''),
                new List<Object>{ app.Name, OptimaLosI18n.valueLabel(stage), leadStatusLabel(LEAD_DISQUALIFIED_STATUS) }));
        } catch (Exception e) {
            return fail(sp, e);
        }
    }

    // Loan Officer or Loan Manager, depending on the current stage. Items are mandatory.
    public static Outcome requestMoreInformation(String applicationKey, String requestedItems) {
        Savepoint sp = Database.setSavepoint();
        try {
            if (String.isBlank(requestedItems)) {
                throw new ReviewException(msg('List the documents or corrections needed from the applicant.',
                    'Indique los documentos o correcciones que necesita del solicitante.', null));
            }
            ApplicationForm app = load(applicationKey);
            String stage = currentStage(app);
            requirePermission(stage);

            String previous = app.Status__c;
            app.Status__c = MORE_INFO;
            app.Information_Requested__c = requestedItems.trim();
            stampReviewer(app, stage, requestedItems);
            WRITER.logReview(app, stage, 'More Information Requested', previous, requestedItems);
            WRITER.save(app);
            return new Outcome(true, msg('More information requested for ' + app.Name
                + '. Status is now ' + MORE_INFO + ' and the application stays open.',
                'Se solicitó más información para {0}. El estado ahora es Se requiere más información '
                + 'y la solicitud permanece abierta.', new List<Object>{ app.Name }));
        } catch (Exception e) {
            return fail(sp, e);
        }
    }

    // Loan Manager: Pending Manager Approval -> Approved. Converts the Lead and records the amount.
    public static Outcome finalApprove(String applicationKey, Decimal approvedAmount, String comments) {
        Savepoint sp = Database.setSavepoint();
        try {
            ApplicationForm app = load(applicationKey);
            if (app.Status__c != PENDING_MANAGER) {
                throw new ReviewException(msg(app.Name + ' is ' + app.Status__c
                    + '. Only applications Pending Manager Approval can be given final approval.',
                    '{0} está {1}. Solo las solicitudes Pendientes de aprobación del gerente pueden recibir la aprobación final.',
                    new List<Object>{ app.Name, OptimaLosI18n.valueLabel(app.Status__c) }));
            }
            requirePermission(MANAGER_STAGE);
            requireVerifiedDocuments(app);

            Decimal amount = approvedAmount != null ? approvedAmount : app.Requested_Amount__c;
            if (amount == null || amount <= 0) {
                throw new ReviewException(msg('Provide the approved loan amount.', 'Indique el monto aprobado del préstamo.', null));
            }

            String previous = app.Status__c;
            app.Status__c = APPROVED;
            app.Approved_Amount__c = amount;
            // Normally created at submission; older applications get their customer and Opportunity now.
            app.AccountId = OptimaCustomerService.ensureCustomerOrRequest(app.Id);
            if (app.AccountId != null) {
                OptimaLendingRecords.linkCustomer(app.Primary_Applicant__c, app.AccountId);
            }
            stampReviewer(app, MANAGER_STAGE, comments);
            WRITER.logReview(app, MANAGER_STAGE, 'Final Approval', previous,
                'Approved amount ' + LoanAgentService.amount(amount)
                + (String.isBlank(comments) ? '' : '. ' + comments));
            // Saved last: the status change fires the Slack trigger, so nothing may fail after it.
            WRITER.save(app);
            return new Outcome(true, msg(app.Name + ' approved for ' + LoanAgentService.amount(amount) + '.'
                + ' The opportunity is won and the customer record is up to date.',
                '{0} fue aprobada por {1}. La oportunidad está ganada y el registro del cliente está actualizado.',
                new List<Object>{ app.Name, LoanAgentService.amount(amount) }));
        } catch (Exception e) {
            return fail(sp, e);
        }
    }

    // ---------- Steps ----------

    private static ApplicationForm load(String applicationKey) {
        // Throws if the user can't see the application.
        Id visibleId = LoanAgentService.findApplication(applicationKey).Id;
        return [
            SELECT Id, Name, Status__c, Requested_Amount__c, Lead__c, Lead__r.IsConverted,
                Lead__r.ConvertedAccountId, Primary_Applicant__c, Primary_Applicant__r.FirstName,
                Primary_Applicant__r.LastName, Credit_Grade__c
            FROM ApplicationForm
            WHERE Id = :visibleId
            WITH SYSTEM_MODE
            FOR UPDATE
        ];
    }

    private static String currentStage(ApplicationForm app) {
        if (OFFICER_STATUSES.contains(app.Status__c)) {
            return OFFICER_STAGE;
        }
        if (app.Status__c == PENDING_MANAGER) {
            return MANAGER_STAGE;
        }
        throw new ReviewException(msg(app.Name + ' is ' + app.Status__c
            + '. Review decisions are only possible when it is Submitted, Under Review or '
            + PENDING_MANAGER + '.',
            '{0} está {1}. Las decisiones de revisión solo son posibles cuando está Enviada, En revisión '
            + 'o Pendiente de aprobación del gerente.',
            new List<Object>{ app.Name, OptimaLosI18n.valueLabel(app.Status__c) }));
    }

    // Approvals need every required document verified; reject and request-information do not.
    private static void requireVerifiedDocuments(ApplicationForm app) {
        List<String> open = OptimaDocumentChecklistService.unverifiedRequired(app.Id);
        if (!open.isEmpty()) {
            throw new ReviewException(msg(app.Name + ' cannot be approved until every required document is verified. '
                + 'Not verified: ' + String.join(open, ', ') + '.',
                '{0} no se puede aprobar hasta que todos los documentos obligatorios estén verificados. Sin verificar: {1}.',
                new List<Object>{ app.Name, String.join(open, ', ') }));
        }
    }

    // The officer must fetch a credit grade (Fetch Credit Grade button) before sending to the manager.
    private static void requireCreditGrade(ApplicationForm app) {
        if (String.isBlank(app.Credit_Grade__c)) {
            throw new ReviewException(msg(app.Name + ' cannot be sent for manager review until the credit grade is fetched.',
                '{0} no se puede enviar al gerente hasta que se consulte la calificación crediticia.',
                new List<Object>{ app.Name }));
        }
    }

    private static void requirePermission(String stage) {
        String permission = stage == OFFICER_STAGE ? OFFICER_PERMISSION : MANAGER_PERMISSION;
        if (!OptimaActor.hasPermission(permission)) {
            throw new ReviewException(msg('You are not authorized to make ' + stage + ' decisions.',
                'No está autorizado para tomar decisiones de {0}.',
                new List<Object>{ OptimaLosI18n.valueLabel(stage) }));
        }
    }

    private static void stampReviewer(ApplicationForm app, String stage, String comments) {
        String text = String.isBlank(comments) ? null : comments.trim();
        if (stage == OFFICER_STAGE) {
            app.Officer_Comments__c = text;
            app.Officer_Reviewed_By__c = OptimaActor.id();
            app.Officer_Reviewed_Date__c = Datetime.now();
        } else {
            app.Manager_Comments__c = text;
            app.Manager_Reviewed_By__c = OptimaActor.id();
            app.Manager_Reviewed_Date__c = Datetime.now();
        }
    }

    // Writes run only after load(), currentStage() and requirePermission() have passed,
    // so they bypass record sharing: reviewers don't need edit access to every application.
    private static final Writer WRITER = new Writer();

    private without sharing class Writer {
        public void save(ApplicationForm app) {
            Database.update(app, AccessLevel.SYSTEM_MODE);
        }

        public void logReview(
            ApplicationForm app, String stage, String action, String previousStatus, String comments
        ) {
            Database.insert(new Application_Review__c(
                Application__c = app.Id,
                Review_Stage__c = stage,
                Action__c = action,
                Previous_Status__c = previousStatus,
                New_Status__c = app.Status__c,
                Comments__c = String.isBlank(comments) ? null : comments.trim(),
                Reviewed_By__c = OptimaActor.id(),
                Reviewed_Date__c = Datetime.now()
            ), AccessLevel.SYSTEM_MODE);
        }

        public Boolean disqualifyLead(ApplicationForm app) {
            if (app.Lead__c == null || app.Lead__r.IsConverted) {
                return false;
            }
            Database.update(new Lead(Id = app.Lead__c, Status = LEAD_DISQUALIFIED_STATUS), AccessLevel.SYSTEM_MODE);
            return true;
        }

    }

    private static Outcome fail(Savepoint sp, Exception e) {
        Database.rollback(sp);
        String reason = (e instanceof ReviewException || e instanceof LoanAgentService.LoanAgentException)
            ? e.getMessage()
            : msg('Salesforce could not save the decision: ' + e.getMessage(),
                'Salesforce no pudo guardar la decisión: {0}', new List<Object>{ e.getMessage() });
        return new Outcome(false, msg('Not completed. ' + reason + ' No changes were made.',
            'No completado. {0} No se realizó ningún cambio.', new List<Object>{ reason }));
    }

    /**
     * The English text exactly as before, or the Spanish template ({0} placeholders) when the record page asked for
     * localized messages and the user's language is Spanish.
     */
    @TestVisible
    private static String msg(String english, String spanish, List<Object> args) {
        if (localizeMessages != true || !OptimaLosI18n.isSpanish()) {
            return english;
        }
        return OptimaLosI18n.t(english, spanish, args);
    }

    private static String leadStatusLabel(String status) {
        return status == 'Unqualified' ? 'No calificado' : status;
    }
}