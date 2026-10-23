/**
 * Application documents are standard Document Checklist Items (ParentRecordId = ApplicationForm).
 * Each item links to the Product Document it was created from; that product document's
 * Document Verification Rules define what reviewers check, with expected values from the applicant.
 *
 * Checklist items are owned by whoever created them (often the portal), and View All is not licensed for
 * them, so this class reads without sharing. Callers must load the parent application or applicant
 * with the user's own access first.
 */
public without sharing class OptimaDocumentChecklistService {

    // Document Checklist Item status -> wording used on Optima screens.
    public static final Map<String, String> UI_STATUS = new Map<String, String>{
        'New' => 'Pending',
        'Pending' => 'Uploaded',
        'Accepted' => 'Verified',
        'Rejected' => 'Rejected'
    };

    // Optima screen wording -> Document Checklist Item status.
    public static final Map<String, String> ITEM_STATUS = new Map<String, String>{
        'Pending' => 'New',
        'Uploaded' => 'Pending',
        'Verified' => 'Accepted',
        'Rejected' => 'Rejected'
    };

    // Identity fields are shown masked unless the reviewer can read them.
    private static final Set<String> SENSITIVE_FIELDS = new Set<String>{ 'dui_number__c', 'nit_number__c' };

    public class CheckItem {
        @AuraEnabled public String key;
        @AuraEnabled public String label;
        @AuraEnabled public String expected;
        @AuraEnabled public String mismatchReason;
        @AuraEnabled public Boolean required;
    }

    public static String uiStatus(String itemStatus) {
        return UI_STATUS.containsKey(itemStatus) ? UI_STATUS.get(itemStatus) : itemStatus;
    }

    public static List<DocumentChecklistItem> itemsForApplication(Id applicationId) {
        return [
            SELECT Id, Name, Status, IsRequired, Document_Code__c, Sort_Order__c, File_Name__c, Content_Document_Id__c,
                Uploaded_Date__c, Comments, Application_Applicant__c, Product_Document__c, Product_Document__r.Name_ES__c,
                ValidatedBy.Name, ValidationDateTime
            FROM DocumentChecklistItem
            WHERE ParentRecordId = :applicationId
            WITH SYSTEM_MODE
            ORDER BY Sort_Order__c ASC NULLS LAST, Name ASC
        ];
    }

    /** Names of required documents that are not verified yet (not uploaded, waiting for review, or rejected). */
    public static List<String> unverifiedRequired(Id applicationId) {
        List<String> names = new List<String>();
        for (DocumentChecklistItem item : itemsForApplication(applicationId)) {
            if (item.IsRequired && item.Status != 'Accepted') {
                names.add(item.Name + ' (' + uiStatus(item.Status) + ')');
            }
        }
        return names;
    }

    public static DocumentChecklistItem itemById(Id itemId) {
        List<DocumentChecklistItem> rows = [
            SELECT Id, Name, Status, IsRequired, Content_Document_Id__c, ParentRecordId
            FROM DocumentChecklistItem WHERE Id = :itemId WITH SYSTEM_MODE
        ];
        return rows.isEmpty() ? null : rows[0];
    }

    public static List<DocumentChecklistItem> itemsForApplicant(Id applicantId) {
        return [
            SELECT Id, Name, Status, IsRequired, Document_Code__c, Sort_Order__c, File_Name__c, Content_Document_Id__c,
                Uploaded_Date__c, Comments, Application_Applicant__c, Product_Document__c, Product_Document__r.Name_ES__c,
                ValidatedBy.Name, ValidationDateTime
            FROM DocumentChecklistItem
            WHERE Application_Applicant__c = :applicantId
            WITH SYSTEM_MODE
            ORDER BY Sort_Order__c ASC NULLS LAST, Name ASC
        ];
    }

    /** Checks per checklist item, from its product document's active rules. Items without rules get none. */
    public static Map<Id, List<CheckItem>> checksFor(List<DocumentChecklistItem> items, Id fallbackApplicantId) {
        Map<Id, List<CheckItem>> result = new Map<Id, List<CheckItem>>();
        Set<Id> productDocumentIds = new Set<Id>();
        Set<Id> applicantIds = new Set<Id>();
        for (DocumentChecklistItem item : items) {
            if (item.Product_Document__c != null) {
                productDocumentIds.add(item.Product_Document__c);
            }
            Id applicantId = item.Application_Applicant__c != null ? item.Application_Applicant__c : fallbackApplicantId;
            if (applicantId != null) {
                applicantIds.add(applicantId);
            }
        }
        if (productDocumentIds.isEmpty()) {
            return result;
        }

        Map<Id, List<Document_Verification_Rule__c>> rulesByDocument = new Map<Id, List<Document_Verification_Rule__c>>();
        Set<String> compareFields = new Set<String>();
        Map<String, Schema.SObjectField> applicantFields = Schema.SObjectType.Applicant.fields.getMap();
        for (Document_Verification_Rule__c rule : [
            SELECT Id, Name, Product_Document__c, Compare_With__c, Mismatch_Reason__c, Required_to_Verify__c
            FROM Document_Verification_Rule__c
            WHERE Product_Document__c IN :productDocumentIds AND Active__c = TRUE
            WITH SYSTEM_MODE
            ORDER BY Sort_Order__c ASC NULLS LAST, Name ASC
        ]) {
            if (!rulesByDocument.containsKey(rule.Product_Document__c)) {
                rulesByDocument.put(rule.Product_Document__c, new List<Document_Verification_Rule__c>());
            }
            rulesByDocument.get(rule.Product_Document__c).add(rule);
            for (String api : splitFields(rule.Compare_With__c)) {
                if (applicantFields.containsKey(api)) {
                    compareFields.add(api);
                }
            }
        }

        Map<Id, SObject> applicants = new Map<Id, SObject>();
        if (!applicantIds.isEmpty() && !compareFields.isEmpty()) {
            String soql = 'SELECT Id, ' + String.join(new List<String>(compareFields), ', ')
                + ' FROM Applicant WHERE Id IN :applicantIds';
            applicants = new Map<Id, SObject>(Database.queryWithBinds(
                soql, new Map<String, Object>{ 'applicantIds' => applicantIds }, AccessLevel.SYSTEM_MODE));
        }

        for (DocumentChecklistItem item : items) {
            List<Document_Verification_Rule__c> rules = rulesByDocument.get(item.Product_Document__c);
            if (rules == null) {
                continue;
            }
            SObject applicant = applicants.get(item.Application_Applicant__c != null ? item.Application_Applicant__c : fallbackApplicantId);
            List<CheckItem> checks = new List<CheckItem>();
            for (Document_Verification_Rule__c rule : rules) {
                CheckItem c = new CheckItem();
                c.key = rule.Id;
                c.label = rule.Name;
                c.expected = applicant == null ? '' : expectedValue(applicant, rule.Compare_With__c, applicantFields);
                c.mismatchReason = String.isBlank(rule.Mismatch_Reason__c) ? rule.Name + ' failed' : rule.Mismatch_Reason__c;
                c.required = rule.Required_to_Verify__c;
                checks.add(c);
            }
            result.put(item.Id, checks);
        }
        return result;
    }

    @TestVisible
    private static List<String> splitFields(String value) {
        List<String> fields = new List<String>();
        if (String.isBlank(value)) {
            return fields;
        }
        // Multi-select picklist values are separated by ';'.
        for (String part : value.split('[;,]')) {
            if (String.isNotBlank(part)) {
                fields.add(part.trim().toLowerCase());
            }
        }
        return fields;
    }

    @TestVisible
    private static String expectedValue(SObject applicant, String compareField, Map<String, Schema.SObjectField> fieldMap) {
        List<String> parts = new List<String>();
        for (String api : splitFields(compareField)) {
            if (!fieldMap.containsKey(api)) {
                continue;
            }
            Object value = applicant.get(api);
            if (value == null || String.valueOf(value) == '') {
                continue;
            }
            Schema.DescribeFieldResult d = fieldMap.get(api).getDescribe();
            if (SENSITIVE_FIELDS.contains(api) && !d.isAccessible()) {
                parts.add(mask(String.valueOf(value)));
            } else if (value instanceof Date) {
                parts.add(((Date) value).format());
            } else if (value instanceof Datetime) {
                parts.add(((Datetime) value).format());
            } else if (value instanceof Decimal) {
                parts.add(((Decimal) value).format());
            } else {
                parts.add(String.valueOf(value));
            }
        }
        return String.join(parts, ' ');
    }

    @TestVisible
    private static String mask(String value) {
        String clean = value.trim();
        return clean.length() <= 3 ? '•••' : '••••' + clean.right(3);
    }
}