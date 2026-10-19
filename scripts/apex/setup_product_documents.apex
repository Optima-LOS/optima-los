// One-time setup: document types, per-product documents, default verification rules,
// and moves existing applications onto Document Checklist Items. Safe to re-run.

// ---------- Document types (Document Category) ----------
Map<String, List<String>> docs = new Map<String, List<String>>{
    // code => name EN, name ES, help EN, help ES
    'DUI_Front' => new List<String>{ 'ID document (front)', 'Documento de identidad (frente)',
        'Clear photo of the front of your ID card or passport', 'Foto clara del frente de tu DUI o pasaporte' },
    'DUI_Back' => new List<String>{ 'ID document (back)', 'Documento de identidad (reverso)',
        'Clear photo of the back of your ID card (or the photo page of your passport)', 'Foto clara del reverso de tu DUI (o la página con foto de tu pasaporte)' },
    'Proof_of_Address' => new List<String>{ 'Proof of address', 'Comprobante de domicilio',
        'Water or electricity bill from the last 3 months', 'Recibo de agua o luz de los últimos 3 meses' },
    'Proof_of_Income' => new List<String>{ 'Proof of income', 'Comprobante de ingresos',
        'Sales records, payslips or bank statements from the last 3 months', 'Registros de ventas, boletas de pago o estados de cuenta de los últimos 3 meses' },
    'Business_Evidence' => new List<String>{ 'Business evidence', 'Evidencia del negocio',
        'Photos of your business, invoices or business registration', 'Fotos de tu negocio, facturas o registro del negocio' },
    'Property_Proof' => new List<String>{ 'Proof of home ownership', 'Comprobante de propiedad de vivienda',
        'Property deed or document proving home ownership', 'Escritura u otro documento que demuestre la propiedad de la vivienda' }
};
List<String> order = new List<String>{ 'DUI_Front', 'DUI_Back', 'Proof_of_Address', 'Proof_of_Income', 'Business_Evidence', 'Property_Proof' };

Map<String, Id> categoryByCode = new Map<String, Id>();
for (DocumentCategory c : [SELECT Id, DeveloperName FROM DocumentCategory WHERE DeveloperName IN :order]) {
    categoryByCode.put(c.DeveloperName, c.Id);
}
// Document Category records are created through the API first (Apex cannot insert them).

// ---------- Product documents ----------
Set<String> base = new Set<String>{ 'DUI_Front', 'DUI_Back', 'Proof_of_Address' };
Set<String> loan = new Set<String>{ 'DUI_Front', 'DUI_Back', 'Proof_of_Address', 'Proof_of_Income', 'Business_Evidence' };
Set<String> optional = new Set<String>{ 'Proof_of_Address' };
Map<String, Set<String>> docsByProduct = new Map<String, Set<String>>{
    'Savings_Electronic' => base,
    'Loan_Working_Capital' => loan,
    'Loan_Asset_Acquisition' => loan,
    'Loan_Seasonal' => loan,
    'Loan_Home_Improvement' => new Set<String>{ 'DUI_Front', 'DUI_Back', 'Proof_of_Address', 'Proof_of_Income', 'Business_Evidence', 'Property_Proof' }
};

Map<String, Id> productByCode = new Map<String, Id>();
for (Product2 p : [SELECT Id, ProductCode FROM Product2 WHERE ProductCode IN :docsByProduct.keySet()]) {
    productByCode.put(p.ProductCode, p.Id);
}
Map<String, Id> productDocByKey = new Map<String, Id>();
for (Product_Document__c pd : [SELECT Id, Document_Code__c, Product__r.ProductCode FROM Product_Document__c WHERE Product__c IN :productByCode.values()]) {
    productDocByKey.put(pd.Product__r.ProductCode + '|' + pd.Document_Code__c, pd.Id);
}
List<Product_Document__c> newProductDocs = new List<Product_Document__c>();
for (String productCode : docsByProduct.keySet()) {
    if (!productByCode.containsKey(productCode)) {
        continue;
    }
    for (String code : order) {
        if (!docsByProduct.get(productCode).contains(code) || productDocByKey.containsKey(productCode + '|' + code)) {
            continue;
        }
        List<String> d = docs.get(code);
        newProductDocs.add(new Product_Document__c(Name = d[0], Product__c = productByCode.get(productCode),
            Document_Code__c = code, Name_EN__c = d[0], Name_ES__c = d[1], Help_EN__c = d[2], Help_ES__c = d[3],
            Required__c = !optional.contains(code), Active__c = true, Sort_Order__c = (order.indexOf(code) + 1) * 10));
    }
}
insert newProductDocs;
Map<Id, String> codeByProductDoc = new Map<Id, String>();
for (Product_Document__c pd : [SELECT Id, Document_Code__c, Product__r.ProductCode FROM Product_Document__c WHERE Product__c IN :productByCode.values()]) {
    productDocByKey.put(pd.Product__r.ProductCode + '|' + pd.Document_Code__c, pd.Id);
    codeByProductDoc.put(pd.Id, pd.Document_Code__c);
}

// ---------- Default verification rules (only for product documents that have none) ----------
// code => list of { check label, compare fields, mismatch reason, required }
String NAME_FIELDS = 'First_Name__c;Last_Name__c';
String ADDRESS_FIELDS = 'Address_Line__c;Municipality__c;Department__c';
List<String> clear = new List<String>{ 'Clear, Complete and Not Expired', '', 'Not clear, incomplete or expired', 'true' };
Map<String, List<List<String>>> rulesByCode = new Map<String, List<List<String>>>{
    'DUI_Front' => new List<List<String>>{
        new List<String>{ 'Name Matches', NAME_FIELDS, 'Name does not match', 'true' },
        new List<String>{ 'Date of Birth Matches', 'Date_of_Birth__c', 'Date of birth does not match', 'true' },
        new List<String>{ 'ID Number Matches', 'DUI_Number__c', 'ID number does not match', 'true' },
        clear },
    'DUI_Back' => new List<List<String>>{
        new List<String>{ 'ID Number Matches', 'DUI_Number__c', 'ID number does not match', 'true' },
        clear },
    'Proof_of_Address' => new List<List<String>>{
        new List<String>{ 'Name Matches', NAME_FIELDS, 'Name does not match', 'true' },
        new List<String>{ 'Address Matches', ADDRESS_FIELDS, 'Address does not match', 'true' },
        new List<String>{ 'Issued in the Last 3 Months', '', 'Older than 3 months', 'true' },
        clear },
    'Proof_of_Income' => new List<List<String>>{
        new List<String>{ 'Name Matches', NAME_FIELDS, 'Name does not match', 'true' },
        new List<String>{ 'Income Matches', 'Monthly_Income__c', 'Income does not match', 'true' },
        new List<String>{ 'Covers the Last 3 Months', '', 'Does not cover the last 3 months', 'false' },
        clear },
    'Business_Evidence' => new List<List<String>>{
        new List<String>{ 'Business Name Matches', 'Employer_Business_Name__c', 'Business name does not match', 'true' },
        clear },
    'Property_Proof' => new List<List<String>>{
        new List<String>{ 'Owner Name Matches', NAME_FIELDS, 'Owner name does not match', 'true' },
        new List<String>{ 'Property Address Matches', ADDRESS_FIELDS, 'Property address does not match', 'true' },
        clear }
};
Set<Id> withRules = new Set<Id>();
for (Document_Verification_Rule__c r : [SELECT Product_Document__c FROM Document_Verification_Rule__c WHERE Product_Document__c IN :codeByProductDoc.keySet()]) {
    withRules.add(r.Product_Document__c);
}
List<Document_Verification_Rule__c> newRules = new List<Document_Verification_Rule__c>();
for (Id pdId : codeByProductDoc.keySet()) {
    if (withRules.contains(pdId) || !rulesByCode.containsKey(codeByProductDoc.get(pdId))) {
        continue;
    }
    Integer sortOrder = 10;
    for (List<String> r : rulesByCode.get(codeByProductDoc.get(pdId))) {
        newRules.add(new Document_Verification_Rule__c(Name = r[0], Product_Document__c = pdId,
            Compare_With__c = String.isBlank(r[1]) ? null : r[1], Mismatch_Reason__c = r[2],
            Required_to_Verify__c = r[3] == 'true', Active__c = true, Sort_Order__c = sortOrder));
        sortOrder += 10;
    }
}
insert newRules;

// ---------- Applications: link product, move documents to checklist items ----------
List<Application_Form__c> apps = [SELECT Id, Product_Code__c, Product__c FROM Application_Form__c WHERE Product_Code__c IN :productByCode.keySet()];
for (Application_Form__c a : apps) {
    a.Product__c = productByCode.get(a.Product_Code__c);
}
update apps;

// Checklist items are created by a class: anonymous Apex cannot insert them.
Integer migratedItems = OptimaChecklistMigration.run();

System.debug('SETUP categories=' + categoryByCode.size() +' productDocs+' + newProductDocs.size() + ' rules+' + newRules.size()
    + ' appsLinked=' + apps.size() + ' checklistItems+' + migratedItems);
