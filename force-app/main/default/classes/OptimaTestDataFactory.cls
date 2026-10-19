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
    private static final Map<String, String> CATEGORY_BY_CODE = new Map<String, String>();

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