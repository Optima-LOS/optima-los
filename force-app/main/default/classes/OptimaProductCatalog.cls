/**
 * Interest rates and categories of Optima products, from the standard FSC product catalogue:
 * - rate: the current Product List Rate of the product (no program; valid today),
 * - category: the Product Category (Business / Personal) the product belongs to in the "Optima" catalog.
 * Catalogue data is public (shown on the website), so it is read in system mode.
 */
public without sharing class OptimaProductCatalog {

    public static final String CATALOG_NAME = 'Optima';

    private static Map<Id, Decimal> rates = new Map<Id, Decimal>();
    private static Map<Id, String> categories = new Map<Id, String>();
    private static Set<Id> loaded = new Set<Id>();

    /** Loads rates and categories for these products (once per transaction). */
    public static void load(Set<Id> productIds) {
        Set<Id> missing = new Set<Id>(productIds);
        missing.removeAll(loaded);
        missing.remove(null);
        if (missing.isEmpty()) {
            return;
        }
        Date today = Date.today();
        for (ProductListRate r : [
            SELECT ProductId, ListRate, ValidStartDate
            FROM ProductListRate
            WHERE ProductId IN :missing
                AND ProgramId = NULL
                AND (ValidStartDate = NULL OR ValidStartDate <= :today)
                AND (ValidEndDate = NULL OR ValidEndDate >= :today)
            WITH SYSTEM_MODE
            ORDER BY ValidStartDate DESC NULLS LAST
        ]) {
            if (!rates.containsKey(r.ProductId)) {
                rates.put(r.ProductId, r.ListRate);
            }
        }
        for (ProductCategoryProduct link : [
            SELECT ProductId, ProductCategory.Name
            FROM ProductCategoryProduct
            WHERE ProductId IN :missing AND ProductCategory.Catalog.Name = :CATALOG_NAME
            WITH SYSTEM_MODE
        ]) {
            if (!categories.containsKey(link.ProductId)) {
                categories.put(link.ProductId, link.ProductCategory.Name);
            }
        }
        loaded.addAll(missing);
    }

    /** Current list rate (percent per year), or null when the product has none. */
    public static Decimal rate(Id productId) {
        if (productId == null) {
            return null;
        }
        load(new Set<Id>{ productId });
        return rates.get(productId);
    }

    /** Category name in the Optima catalog (Business or Personal), or null. */
    public static String category(Id productId) {
        if (productId == null) {
            return null;
        }
        load(new Set<Id>{ productId });
        return categories.get(productId);
    }

    /** Test and setup helper: puts products into Optima catalog categories and sets their list rates. */
    public static void assign(Map<Id, String> categoryByProduct, Map<Id, Decimal> rateByProduct) {
        List<ProductCatalog> catalogs = [SELECT Id FROM ProductCatalog WHERE Name = :CATALOG_NAME WITH SYSTEM_MODE LIMIT 1];
        ProductCatalog catalog = catalogs.isEmpty() ? new ProductCatalog(Name = CATALOG_NAME) : catalogs[0];
        if (catalog.Id == null) {
            Database.insert(catalog, AccessLevel.SYSTEM_MODE);
        }
        Map<String, Id> categoryIds = new Map<String, Id>();
        for (ProductCategory c : [SELECT Id, Name FROM ProductCategory WHERE CatalogId = :catalog.Id WITH SYSTEM_MODE]) {
            categoryIds.put(c.Name, c.Id);
        }
        List<ProductCategory> newCategories = new List<ProductCategory>();
        for (String name : new Set<String>(categoryByProduct.values())) {
            if (!categoryIds.containsKey(name)) {
                newCategories.add(new ProductCategory(Name = name, CatalogId = catalog.Id));
            }
        }
        Database.insert(newCategories, AccessLevel.SYSTEM_MODE);
        for (ProductCategory c : newCategories) {
            categoryIds.put(c.Name, c.Id);
        }
        List<ProductCategoryProduct> links = new List<ProductCategoryProduct>();
        for (Id productId : categoryByProduct.keySet()) {
            links.add(new ProductCategoryProduct(ProductId = productId, ProductCategoryId = categoryIds.get(categoryByProduct.get(productId))));
        }
        Database.insert(links, AccessLevel.SYSTEM_MODE);
        List<ProductListRate> listRates = new List<ProductListRate>();
        for (Id productId : rateByProduct.keySet()) {
            if (rateByProduct.get(productId) != null) {
                listRates.add(new ProductListRate(ProductId = productId, ListRate = rateByProduct.get(productId)));
            }
        }
        Database.insert(listRates, AccessLevel.SYSTEM_MODE);
        loaded.clear();
        rates.clear();
        categories.clear();
    }
}
