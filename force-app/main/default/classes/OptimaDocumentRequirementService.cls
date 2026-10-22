/**
 * Lets a reviewer make an optional document required for one application (for example, ask this applicant
 * for proof of address), or optional again. Only that application's checklist item changes; the product's
 * document list does not. A required document that is missing is then included when the reviewer requests
 * more information, and blocks approval until it is uploaded and verified.
 *
 * Salesforce sets DocumentChecklistItem.IsRequired only when an item is created (later updates are ignored),
 * so the item is replaced: a copy with the new setting is created and the old one deleted. This is allowed
 * only while nothing is uploaded, so no file or review history is lost.
 *
 * The reviewer must be able to see the application and hold the Loan Officer or Loan Manager permission,
 * and the application must still be open. Items are then written in system mode, because checklist items
 * are owned by whoever created them (often the website).
 */
public with sharing class OptimaDocumentRequirementService {

    private static final Set<String> CLOSED = new Set<String>{ 'Approved', 'Rejected' };
    // What the replacement keeps. Nothing is uploaded yet, so there is no file, reviewer or validation to carry over.
    private static final List<String> COPIED = new List<String>{
        'Name', 'Instruction', 'Status', 'Comments', 'ParentRecordId', 'WhoId', 'DocumentTypeId', 'DocumentCategoryId',
        'Application_Applicant__c', 'Product_Document__c', 'Document_Code__c', 'Sort_Order__c'
    };

    public class Result {
        @AuraEnabled public Boolean success;
        @AuraEnabled public String message;
        @AuraEnabled public Id documentId;

        Result(Boolean success, String message) {
            this.success = success;
            this.message = message;
        }
    }

    @AuraEnabled
    public static Result setRequired(Id documentId, Boolean required) {
        Savepoint sp = Database.setSavepoint();
        try {
            DocumentChecklistItem doc = (DocumentChecklistItem) Database.query(
                'SELECT ' + String.join(COPIED, ', ') + ', Id, IsRequired, Content_Document_Id__c FROM DocumentChecklistItem WHERE Id = :documentId',
                AccessLevel.SYSTEM_MODE);
            // Visibility is checked as the reviewer; the status is then read in system mode.
            if ([SELECT COUNT() FROM ApplicationForm WHERE Id = :doc.ParentRecordId WITH USER_MODE] == 0) {
                return new Result(false, OptimaLosI18n.t('Not completed. You do not have access to this application.',
                    'No se completó. No tiene acceso a esta solicitud.'));
            }
            ApplicationForm app = [SELECT Name, Status__c FROM ApplicationForm WHERE Id = :doc.ParentRecordId WITH SYSTEM_MODE];
            if (CLOSED.contains(app.Status__c)) {
                return new Result(false, OptimaLosI18n.t('Not completed. {0} is {1} and can no longer change.',
                    'No se completó. {0} está {1} y ya no puede modificarse.',
                    new List<Object>{ app.Name, OptimaLosI18n.valueLabel(app.Status__c) }));
            }
            if (!OptimaActor.hasPermission(LoanReviewService.OFFICER_PERMISSION)
                    && !OptimaActor.hasPermission(LoanReviewService.MANAGER_PERMISSION)) {
                return new Result(false, OptimaLosI18n.t('Not completed. Only loan reviewers can change which documents are required.',
                    'No se completó. Solo los revisores de crédito pueden cambiar qué documentos son obligatorios.'));
            }
            Boolean value = required == true;
            Result ok = new Result(true, value
                ? OptimaLosI18n.t('{0} is now required for {1}.', '{0} ahora es obligatorio para {1}.', new List<Object>{ doc.Name, app.Name })
                : OptimaLosI18n.t('{0} is now optional for {1}.', '{0} ahora es opcional para {1}.', new List<Object>{ doc.Name, app.Name }));
            ok.documentId = doc.Id;
            if (doc.IsRequired == value) {
                return ok;
            }
            if (String.isNotBlank(doc.Content_Document_Id__c)) {
                return new Result(false, OptimaLosI18n.t('Not completed. {0} is already uploaded; verify or reject it instead.',
                    'No se completó. {0} ya fue cargado; verifíquelo o recházelo en su lugar.', new List<Object>{ doc.Name }));
            }

            DocumentChecklistItem copy = new DocumentChecklistItem(IsRequired = value);
            for (String field : COPIED) {
                copy.put(field, doc.get(field));
            }
            Database.insert(copy, AccessLevel.SYSTEM_MODE);
            Database.delete(new DocumentChecklistItem(Id = doc.Id), AccessLevel.SYSTEM_MODE);
            ok.documentId = copy.Id;
            return ok;
        } catch (Exception e) {
            Database.rollback(sp);
            return new Result(false, OptimaLosI18n.t('Not completed. ', 'No se completó. ') + e.getMessage());
        }
    }
}
