/**
 * Manages a product's documents and their verification checks from the product page:
 * add or edit a document together with its checks, switch required / optional, activate,
 * reorder and delete. All changes run with the user's own permissions.
 */
public with sharing class OptimaProductDocumentAdmin {

    public class DocumentInput {
        @AuraEnabled public Id id;
        @AuraEnabled public Id productId;
        @AuraEnabled public String name;
        @AuraEnabled public String nameEs;
        @AuraEnabled public String help;
        @AuraEnabled public String helpEs;
        @AuraEnabled public String code;
        @AuraEnabled public Boolean required;
        @AuraEnabled public Boolean active;
        @AuraEnabled public List<RuleInput> rules;
    }

    public class RuleInput {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public List<String> fields;
        @AuraEnabled public String mismatchReason;
        @AuraEnabled public Boolean mustPass;
        @AuraEnabled public Boolean active;
    }

    /** Creates or updates a document with its checks; checks left out of the list are deleted. */
    @AuraEnabled
    public static Id saveDocument(String payload) {
        DocumentInput input;
        try {
            input = (DocumentInput) JSON.deserialize(payload, DocumentInput.class);
        } catch (Exception e) {
            throw error(OptimaLosI18n.t('The document could not be read. Refresh the page and try again.',
                'No se pudo leer el documento. Actualice la página e intente de nuevo.'));
        }
        if (input == null || String.isBlank(input.name)) {
            throw error(OptimaLosI18n.t('Enter the document name.', 'Ingrese el nombre del documento.'));
        }
        List<RuleInput> rules = input.rules == null ? new List<RuleInput>() : input.rules;
        for (RuleInput r : rules) {
            if (String.isBlank(r.name)) {
                throw error(OptimaLosI18n.t('Every check needs a name.', 'Cada validación necesita un nombre.'));
            }
        }

        Product_Document__c doc;
        if (input.id != null) {
            doc = [SELECT Id, Product__c FROM Product_Document__c WHERE Id = :input.id WITH USER_MODE];
        } else {
            if (input.productId == null) {
                throw error(OptimaLosI18n.t('Choose the product for this document.', 'Elija el producto para este documento.'));
            }
            doc = new Product_Document__c(Product__c = input.productId, Sort_Order__c = nextSortOrder(input.productId));
        }

        String code = String.isBlank(input.code) ? codeFrom(input.name) : input.code.trim();
        for (Product_Document__c other : [
            SELECT Id FROM Product_Document__c
            WHERE Product__c = :doc.Product__c AND Document_Code__c = :code AND Id != :input.id
            WITH USER_MODE LIMIT 1
        ]) {
            throw error(OptimaLosI18n.t('Another document of this product already uses the code {0}.',
                'Otro documento de este producto ya usa el código {0}.', new List<Object>{ code }));
        }

        doc.Name = input.name.trim().left(80);
        doc.Name_EN__c = input.name.trim().left(120);
        doc.Name_ES__c = trimmed(input.nameEs, 120);
        doc.Help_EN__c = trimmed(input.help, 255);
        doc.Help_ES__c = trimmed(input.helpEs, 255);
        doc.Document_Code__c = code;
        doc.Required__c = input.required == true;
        doc.Active__c = input.active != false;

        Savepoint sp = Database.setSavepoint();
        try {
            Database.upsert(doc, AccessLevel.USER_MODE);

            Map<Id, Document_Verification_Rule__c> existing = new Map<Id, Document_Verification_Rule__c>([
                SELECT Id FROM Document_Verification_Rule__c WHERE Product_Document__c = :doc.Id WITH USER_MODE
            ]);
            List<Document_Verification_Rule__c> toInsert = new List<Document_Verification_Rule__c>();
            List<Document_Verification_Rule__c> toUpdate = new List<Document_Verification_Rule__c>();
            Integer sortOrder = 10;
            for (RuleInput r : rules) {
                Document_Verification_Rule__c rule = new Document_Verification_Rule__c(
                    Name = r.name.trim().left(80),
                    Compare_With__c = r.fields == null || r.fields.isEmpty() ? null : String.join(r.fields, ';'),
                    Mismatch_Reason__c = trimmed(r.mismatchReason, 255),
                    Required_to_Verify__c = r.mustPass != false,
                    Active__c = r.active != false,
                    Sort_Order__c = sortOrder
                );
                sortOrder += 10;
                if (r.id != null && existing.containsKey(r.id)) {
                    rule.Id = r.id;
                    existing.remove(r.id);
                    toUpdate.add(rule);
                } else {
                    rule.Product_Document__c = doc.Id;
                    toInsert.add(rule);
                }
            }
            Database.delete(existing.values(), AccessLevel.USER_MODE);
            Database.update(toUpdate, AccessLevel.USER_MODE);
            Database.insert(toInsert, AccessLevel.USER_MODE);
        } catch (Exception e) {
            Database.rollback(sp);
            throw error(friendly(e));
        }
        return doc.Id;
    }

    @AuraEnabled
    public static void setRequired(Id documentId, Boolean required) {
        saveChange(new Product_Document__c(Id = documentId, Required__c = required == true));
    }

    @AuraEnabled
    public static void setActive(Id documentId, Boolean active) {
        saveChange(new Product_Document__c(Id = documentId, Active__c = active == true));
    }

    /** Moves a document one place up (direction -1) or down (+1) and renumbers the list 10, 20, 30... */
    @AuraEnabled
    public static void move(Id documentId, Integer direction) {
        Product_Document__c doc = [SELECT Product__c FROM Product_Document__c WHERE Id = :documentId WITH USER_MODE];
        List<Product_Document__c> docs = [
            SELECT Id, Sort_Order__c FROM Product_Document__c
            WHERE Product__c = :doc.Product__c
            WITH USER_MODE
            ORDER BY Active__c DESC, Sort_Order__c NULLS LAST, Name
        ];
        Integer index = -1;
        for (Integer i = 0; i < docs.size(); i++) {
            if (docs[i].Id == documentId) {
                index = i;
            }
        }
        Integer target = index + (direction < 0 ? -1 : 1);
        if (index < 0 || target < 0 || target >= docs.size()) {
            return;
        }
        Product_Document__c moved = docs.remove(index);
        docs.add(target, moved);
        List<Product_Document__c> changes = new List<Product_Document__c>();
        for (Integer i = 0; i < docs.size(); i++) {
            changes.add(new Product_Document__c(Id = docs[i].Id, Sort_Order__c = (i + 1) * 10));
        }
        try {
            Database.update(changes, AccessLevel.USER_MODE);
        } catch (Exception e) {
            throw error(friendly(e));
        }
    }

    /** Deletes a document and its checks, unless applications already use it (deactivate it instead). */
    @AuraEnabled
    public static void deleteDocument(Id documentId) {
        Integer used = [SELECT COUNT() FROM DocumentChecklistItem WHERE Product_Document__c = :documentId WITH SYSTEM_MODE];
        if (used > 0) {
            throw error(OptimaLosI18n.t('Applications already use this document ({0}). Deactivate it instead so new applications no longer ask for it.',
                'Ya hay solicitudes que usan este documento ({0}). Desactívelo para que las nuevas solicitudes ya no lo pidan.',
                new List<Object>{ String.valueOf(used) }));
        }
        try {
            Database.delete([SELECT Id FROM Document_Verification_Rule__c WHERE Product_Document__c = :documentId WITH USER_MODE], AccessLevel.USER_MODE);
            Database.delete(new Product_Document__c(Id = documentId), AccessLevel.USER_MODE);
        } catch (Exception e) {
            throw error(friendly(e));
        }
    }

    // ---------- helpers ----------

    private static void saveChange(Product_Document__c doc) {
        try {
            Database.update(doc, AccessLevel.USER_MODE);
        } catch (Exception e) {
            throw error(friendly(e));
        }
    }

    private static Decimal nextSortOrder(Id productId) {
        AggregateResult ar = [SELECT MAX(Sort_Order__c) m FROM Product_Document__c WHERE Product__c = :productId WITH USER_MODE];
        Decimal max = (Decimal) ar.get('m');
        return (max == null ? 0 : max) + 10;
    }

    @TestVisible
    private static String codeFrom(String name) {
        String code = name.trim().replaceAll('[^A-Za-z0-9]+', '_').replaceAll('^_+|_+$', '');
        return code.left(80);
    }

    private static String trimmed(String value, Integer max) {
        return String.isBlank(value) ? null : value.trim().left(max);
    }

    private static String friendly(Exception e) {
        if (e instanceof DmlException) {
            return ((DmlException) e).getDmlMessage(0);
        }
        if (e instanceof System.NoAccessException || e.getMessage().contains('access')) {
            return OptimaLosI18n.t('You do not have permission to change product documents.',
                'No tiene permiso para modificar los documentos del producto.');
        }
        return e.getMessage();
    }

    private static AuraHandledException error(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }
}