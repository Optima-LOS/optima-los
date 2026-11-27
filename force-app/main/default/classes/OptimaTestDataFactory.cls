/**
 * Shared test data for the Optima portal tests. Creates the portal catalogue as Product2 records
 * (same values as the original Optima_Product__mdt records) so tests never depend on org data.
 */
@IsTest
public class OptimaTestDataFactory {
    public static final String SAVINGS_CODE = 'Savings_Electronic';
    public static final String LOAN_CODE = 'Loan_Working_Capital';
    /** Active but not shown on the portal: must never be listed or registrable. */
    public static final String HIDDEN_CODE = 'Loan_Hidden_Test';
    /**
     * Gives each application its own primary applicant (a standard Applicant belongs to exactly one
     * application) copied from the template, and links it back as Primary_Applicant__c.
     */
    /** Standard lending objects (ApplicationForm, Applicant) need the Digital Lending licence and permission set. */
    public static void grantLendingLicenses(Set<Id> userIds) {
        List<PermissionSetLicenseAssign> assigns = new List<PermissionSetLicenseAssign>();
        for (PermissionSetLicense psl : [
            SELECT Id FROM PermissionSetLicense WHERE DeveloperName IN ('DigitalLendingPsl', 'DocumentChecklistPsl')
        ]) {
            for (Id userId : userIds) {
                assigns.add(new PermissionSetLicenseAssign(AssigneeId = userId, PermissionSetLicenseId = psl.Id));
            }
        }
        insert assigns;
        List<PermissionSetAssignment> psa = new List<PermissionSetAssignment>();
        for (PermissionSet ps : [SELECT Id FROM PermissionSet WHERE Name = 'DigitalLending']) {
            for (Id userId : userIds) {
                psa.add(new PermissionSetAssignment(AssigneeId = userId, PermissionSetId = ps.Id));
            }
        }
        insert psa;
    }

    public static List<Applicant> addPrimaryApplicants(List<ApplicationForm> forms, Applicant template) {
        List<Applicant> applicants = new List<Applicant>();
        for (ApplicationForm form : forms) {
            Applicant a = template.clone(false, true);
            a.ApplicationFormId = form.Id;
            a.Role = 'Primary Applicant';
            applicants.add(a);
        }
        Database.insert(applicants, AccessLevel.SYSTEM_MODE);
        List<ApplicationForm> links = new List<ApplicationForm>();
        for (Integer i = 0; i < forms.size(); i++) {
            forms[i].Primary_Applicant__c = applicants[i].Id;
            links.add(new ApplicationForm(Id = forms[i].Id, Primary_Applicant__c = applicants[i].Id));
        }
        Database.update(links, AccessLevel.SYSTEM_MODE);
        return applicants;
    }

    private static final Map<String, String> CATEGORY_BY_CODE = new Map<String, String>();

    /** Website catalogue for tests: products (with categories and a rate) and the documents each needs. */
    public static List<Product2> createCatalog() {
        List<Product2> products = createPortalProducts();
        createProductDocuments(products);
        return products;
    }

    /** DUI front/back and proof of address for every product; income and business evidence for loans; property proof for home improvement. */
    public static List<Product_Document__c> createProductDocuments(List<Product2> products) {
        List<Product_Document__c> docs = new List<Product_Document__c>();
        for (Product2 p : products) {
            docs.add(document(p, 'DUI_Front', 'ID document (front)', true, 10));
            docs.add(document(p, 'DUI_Back', 'ID document (back)', true, 20));
            docs.add(document(p, 'Proof_of_Address', 'Proof of address', false, 30));
            if (p.Portal_Product_Type__c == 'Loan') {
                docs.add(document(p, 'Proof_of_Income', 'Proof of income', true, 40));
                docs.add(document(p, 'Business_Evidence', 'Business evidence', true, 50));
            }
            if (p.ProductCode == 'Loan_Home_Improvement') {
                docs.add(document(p, 'Property_Proof', 'Proof of home ownership', true, 60));
            }
        }
        insert docs;
        return docs;
    }

    private static Product_Document__c document(Product2 p, String code, String name, Boolean required, Integer sortOrder) {
        return new Product_Document__c(Name = name, Product__c = p.Id, Document_Code__c = code, Name_EN__c = name,
            Name_ES__c = name + ' (ES)', Help_EN__c = 'Upload your ' + name.toLowerCase(), Required__c = required,
            Active__c = true, Sort_Order__c = sortOrder);
    }

    public static List<Product2> createPortalProducts() {
        List<Product2> products = new List<Product2>{
            product(
                SAVINGS_CODE,
                'Savings',
                'Personal',
                'Electronic Savings Account',
                'Cuenta de ahorro electrónico',
                5,
                null,
                null,
                null,
                16,
                'img/cuenta-electronica.png',
                10
            ),
            product(
                LOAN_CODE,
                'Loan',
                'Business',
                'Working Capital Loan',
                'Crédito para capital de trabajo',
                500,
                25000,
                12,
                84,
                21,
                'img/c_negocios_trabajo.jpg',
                20
            ),
            product(
                'Loan_Asset_Acquisition',
                'Loan',
                'Business',
                'Asset Acquisition Loan',
                'Crédito para adquisición de activos',
                500,
                25000,
                12,
                84,
                21,
                'img/c_negocios_activos.jpg',
                30
            ),
            product(
                'Loan_Seasonal',
                'Loan',
                'Business',
                'Seasonal Loan',
                'Crédito de temporada',
                300,
                10000,
                1,
                6,
                21,
                'img/c_negocios_temporada.jpg',
                40
            ),
            product(
                'Loan_Home_Improvement',
                'Loan',
                'Personal',
                'Home Improvement Loan',
                'Crédito para remodelación de vivienda',
                500,
                25000,
                6,
                84,
                21,
                'img/c_personales_vivienda.jpg',
                50
            )
        };
        Product2 hidden = product(
            HIDDEN_CODE,
            'Loan',
            'Business',
            'Hidden Loan',
            'Crédito oculto',
            100,
            1000,
            1,
            12,
            18,
            null,
            5
        );
        hidden.Display_on_Portal__c = false;
        products.add(hidden);
        insert products;
        Map<Id, String> categories = new Map<Id, String>();
        for (Integer i = 0; i < products.size(); i++) {
            categories.put(products[i].Id, CATEGORY_BY_CODE.get(products[i].ProductCode));
        }
        OptimaProductCatalog.assign(categories, new Map<Id, Decimal>{ products[1].Id => 22 });
        return products;
    }

    private static Product2 product(
        String code,
        String productType,
        String category,
        String nameEn,
        String nameEs,
        Decimal minAmount,
        Decimal maxAmount,
        Integer minTerm,
        Integer maxTerm,
        Integer minAge,
        String imagePath,
        Integer sortOrder
    ) {
        CATEGORY_BY_CODE.put(code, category);
        return new Product2(
            ProductCode = code,
            Name = nameEn,
            Name_ES__c = nameEs,
            IsActive = true,
            Display_on_Portal__c = true,
            Portal_Product_Type__c = productType,
            Tagline__c = nameEn + ' tagline',
            Tagline_ES__c = nameEs + ' lema',
            Description = 'Description of ' + nameEn,
            Description_ES__c = 'Descripción de ' + nameEs,
            // Blank lines are deliberate: the portal drops them when splitting.
            Benefits__c = 'First benefit\n\nSecond benefit\r\nThird benefit',
            Benefits_ES__c = 'Primer beneficio\nSegundo beneficio',
            Requirements__c = 'DUI\nProof of income',
            Requirements_ES__c = 'DUI\nComprobante de ingresos',
            Min_Amount__c = minAmount,
            Max_Amount__c = maxAmount,
            Min_Term_Months__c = minTerm,
            Max_Term_Months__c = maxTerm,
            Min_Age__c = minAge,
            Portal_Image_Path__c = imagePath,
            Portal_Sort_Order__c = sortOrder
        );
    }
}