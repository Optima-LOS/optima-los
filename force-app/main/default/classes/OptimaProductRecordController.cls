/**
 * Backs the optimaProductRecord component on the Product record page:
 * product setup (limits, rate, website content in both languages), the documents applicants
 * must upload with their verification rules, and how many applications use the product.
 */
public with sharing class OptimaProductRecordController {

    public class ProductView {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String nameEs;
        @AuraEnabled public String code;
        @AuraEnabled public String family;
        @AuraEnabled public String productType;
        @AuraEnabled public String category;
        @AuraEnabled public Boolean isActive;
        @AuraEnabled public Boolean onPortal;
        @AuraEnabled public Decimal sortOrder;
        @AuraEnabled public String imagePath;
        @AuraEnabled public Decimal rate;
        @AuraEnabled public Decimal minAmount;
        @AuraEnabled public Decimal maxAmount;
        @AuraEnabled public Decimal minTerm;
        @AuraEnabled public Decimal maxTerm;
        @AuraEnabled public Decimal minAge;
        @AuraEnabled public String currencyCode;
        @AuraEnabled public Content en;
        @AuraEnabled public Content es;
        @AuraEnabled public List<DocumentRequirement> documents;
        @AuraEnabled public List<Option> compareOptions;
        @AuraEnabled public Boolean canManageDocuments;
        @AuraEnabled public Boolean canEditProduct;
        @AuraEnabled public Integer applicationCount;
        @AuraEnabled public List<StatusCount> statusCounts;
        @AuraEnabled public List<ApplicationRow> recentApplications;
    }

    public class Content {
        @AuraEnabled public String name;
        @AuraEnabled public String tagline;
        @AuraEnabled public String description;
        @AuraEnabled public String benefits;
        @AuraEnabled public String requirements;
    }

    public class DocumentRequirement {
        @AuraEnabled public Id id;
        @AuraEnabled public String code;
        @AuraEnabled public String name;
        @AuraEnabled public String nameEs;
        @AuraEnabled public String help;
        @AuraEnabled public String helpEs;
        @AuraEnabled public Boolean required;
        @AuraEnabled public Boolean active;
        @AuraEnabled public Decimal sortOrder;
        @AuraEnabled public Integer usedCount;
        @AuraEnabled public List<String> checks;
        @AuraEnabled public List<CheckRule> rules;
    }

    /** One verification check of a document: data fields it compares (none = visual check) and what happens on mismatch. */
    public class CheckRule {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public List<String> fields;
        @AuraEnabled public List<String> fieldLabels;
        @AuraEnabled public String mismatchReason;
        @AuraEnabled public Boolean mustPass;
        @AuraEnabled public Boolean active;
    }

    public class Option {
        @AuraEnabled public String value;
        @AuraEnabled public String label;
    }

    public class StatusCount {
        @AuraEnabled public String status;
        @AuraEnabled public Integer count;
    }

    public class ApplicationRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String applicant;
        @AuraEnabled public String status;
        @AuraEnabled public Decimal amount;
        @AuraEnabled public Decimal termMonths;
        @AuraEnabled public Datetime createdDate;
    }

    @AuraEnabled
    public static ProductView getProduct(Id recordId) {
        List<Product2> rows = [
            SELECT Id, Name, Name_ES__c, ProductCode, Family, IsActive, Description, Description_ES__c,
                Tagline__c, Tagline_ES__c, Benefits__c, Benefits_ES__c, Requirements__c, Requirements_ES__c,
                Display_on_Portal__c, Portal_Sort_Order__c, Portal_Image_Path__c, Portal_Product_Type__c,
                Min_Amount__c, Max_Amount__c, Min_Term_Months__c, Max_Term_Months__c, Min_Age__c
            FROM Product2 WHERE Id = :recordId WITH SYSTEM_MODE
        ];
        if (rows.isEmpty()) {
            throw new AuraHandledException(OptimaLosI18n.t('This product is not available.', 'Este producto no está disponible.'));
        }
        Product2 p = rows[0];

        ProductView v = new ProductView();
        v.id = p.Id;
        v.name = p.Name;
        v.nameEs = p.Name_ES__c;
        v.code = p.ProductCode;
        v.family = p.Family;
        v.productType = p.Portal_Product_Type__c;
        v.category = OptimaProductCatalog.category(p.Id);
        v.rate = OptimaProductCatalog.rate(p.Id);
        v.isActive = p.IsActive;
        v.onPortal = p.Display_on_Portal__c;
        v.sortOrder = p.Portal_Sort_Order__c;
        v.imagePath = p.Portal_Image_Path__c;
        v.minAmount = p.Min_Amount__c;
        v.maxAmount = p.Max_Amount__c;
        v.minTerm = p.Min_Term_Months__c;
        v.maxTerm = p.Max_Term_Months__c;
        v.minAge = p.Min_Age__c;
        v.currencyCode = 'USD'; // El Salvador uses US dollars
        v.en = content(p.Name, p.Tagline__c, p.Description, p.Benefits__c, p.Requirements__c);
        v.es = content(p.Name_ES__c, p.Tagline_ES__c, p.Description_ES__c, p.Benefits_ES__c, p.Requirements_ES__c);
        v.documents = documents(p.Id);
        v.compareOptions = new List<Option>();
        for (Schema.PicklistEntry e : Document_Verification_Rule__c.Compare_With__c.getDescribe().getPicklistValues()) {
            if (e.isActive()) {
                Option o = new Option();
                o.value = e.getValue();
                o.label = e.getLabel().removeStart('Applicant ');
                v.compareOptions.add(o);
            }
        }
        v.canEditProduct = Schema.SObjectType.Product2.isUpdateable();
        v.canManageDocuments = Schema.SObjectType.Product_Document__c.isUpdateable()
            && Schema.SObjectType.Document_Verification_Rule__c.isCreateable();
        addApplications(v);
        return v;
    }

    private static Content content(String name, String tagline, String description, String benefits, String requirements) {
        Content c = new Content();
        c.name = name;
        c.tagline = tagline;
        c.description = description;
        c.benefits = benefits;
        c.requirements = requirements;
        return c;
    }

    private static List<DocumentRequirement> documents(Id productId) {
        Map<String, String> fieldLabels = new Map<String, String>();
        for (Schema.PicklistEntry e : Document_Verification_Rule__c.Compare_With__c.getDescribe().getPicklistValues()) {
            fieldLabels.put(e.getValue(), e.getLabel().removeStart('Applicant '));
        }

        Map<Id, Integer> usage = new Map<Id, Integer>();
        for (AggregateResult ar : [
            SELECT Product_Document__c doc, COUNT(Id) n FROM DocumentChecklistItem
            WHERE Product_Document__r.Product__c = :productId
            WITH SYSTEM_MODE
            GROUP BY Product_Document__c
        ]) {
            usage.put((Id) ar.get('doc'), (Integer) ar.get('n'));
        }

        List<DocumentRequirement> result = new List<DocumentRequirement>();
        for (Product_Document__c d : [
            SELECT Id, Name, Document_Code__c, Name_EN__c, Name_ES__c, Help_EN__c, Help_ES__c, Required__c, Active__c, Sort_Order__c,
                (SELECT Id, Name, Compare_With__c, Mismatch_Reason__c, Required_to_Verify__c, Active__c
                 FROM Verification_Rules__r ORDER BY Sort_Order__c NULLS LAST, CreatedDate)
            FROM Product_Document__c
            WHERE Product__c = :productId
            WITH SYSTEM_MODE
            ORDER BY Active__c DESC, Sort_Order__c NULLS LAST, Name
        ]) {
            DocumentRequirement r = new DocumentRequirement();
            r.id = d.Id;
            r.code = d.Document_Code__c;
            r.name = String.isBlank(d.Name_EN__c) ? d.Name : d.Name_EN__c;
            r.nameEs = d.Name_ES__c;
            r.help = d.Help_EN__c;
            r.helpEs = d.Help_ES__c;
            r.required = d.Required__c;
            r.active = d.Active__c;
            r.sortOrder = d.Sort_Order__c;
            r.usedCount = usage.containsKey(d.Id) ? usage.get(d.Id) : 0;
            r.rules = new List<CheckRule>();
            Set<String> fields = new Set<String>();
            for (Document_Verification_Rule__c rule : d.Verification_Rules__r) {
                CheckRule c = new CheckRule();
                c.id = rule.Id;
                c.name = rule.Name;
                c.mismatchReason = rule.Mismatch_Reason__c;
                c.mustPass = rule.Required_to_Verify__c;
                c.active = rule.Active__c;
                c.fields = ordered(rule.Compare_With__c, fieldLabels, false);
                c.fieldLabels = ordered(rule.Compare_With__c, fieldLabels, true);
                r.rules.add(c);
                if (rule.Active__c && String.isNotBlank(rule.Compare_With__c)) {
                    fields.addAll(rule.Compare_With__c.split(';'));
                }
            }
            r.checks = ordered(String.join(new List<String>(fields), ';'), fieldLabels, true);
            result.add(r);
        }
        return result;
    }

    /** Field API names (or their labels) in the same order as the Compare With picklist. */
    private static List<String> ordered(String compareWith, Map<String, String> fieldLabels, Boolean asLabels) {
        Set<String> fields = new Set<String>(String.isBlank(compareWith) ? new List<String>() : compareWith.split(';'));
        List<String> result = new List<String>();
        for (String field : fieldLabels.keySet()) {
            if (fields.remove(field)) {
                result.add(asLabels ? fieldLabels.get(field) : field);
            }
        }
        result.addAll(fields);
        return result;
    }

    private static void addApplications(ProductView v) {
        v.statusCounts = new List<StatusCount>();
        v.applicationCount = 0;
        for (AggregateResult ar : [
            SELECT Status__c status, COUNT(Id) n
            FROM ApplicationForm WHERE Product__c = :v.id
            WITH SYSTEM_MODE
            GROUP BY Status__c
        ]) {
            StatusCount sc = new StatusCount();
            sc.status = (String) ar.get('status');
            sc.count = (Integer) ar.get('n');
            v.applicationCount += sc.count;
            v.statusCounts.add(sc);
        }

        // The latest applications are only listed for users who can see them.
        v.recentApplications = new List<ApplicationRow>();
        for (ApplicationForm app : [
            SELECT Id, Name, Status__c, Requested_Amount__c, Term_Months__c, CreatedDate,
                Primary_Applicant__r.FirstName, Primary_Applicant__r.LastName
            FROM ApplicationForm WHERE Product__c = :v.id
            WITH USER_MODE
            ORDER BY CreatedDate DESC
            LIMIT 5
        ]) {
            ApplicationRow row = new ApplicationRow();
            row.id = app.Id;
            row.name = app.Name;
            row.status = app.Status__c;
            row.amount = app.Requested_Amount__c;
            row.termMonths = app.Term_Months__c;
            row.createdDate = app.CreatedDate;
            String first = app.Primary_Applicant__r?.FirstName;
            String last = app.Primary_Applicant__r?.LastName;
            row.applicant = ((first == null ? '' : first) + ' ' + (last == null ? '' : last)).trim();
            v.recentApplications.add(row);
        }
    }
}