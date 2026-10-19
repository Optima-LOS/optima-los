/**
 * Product information for the customer-facing Optima agent (Loan Product Assistance).
 * Reads the same Product2 catalogue the website shows (Family = Optima, Display on Portal) and the
 * documents each product needs. Catalogue data is public, so it is read in system mode.
 * Text is returned in English ('en') or Spanish ('es').
 */
public without sharing class OptimaProductAgentService {

    private static final String FAMILY = 'Optima';

    public static String language(String value) {
        return value != null && value.trim().toLowerCase().startsWith('es') ? 'es' : 'en';
    }

    public static List<Product2> products() {
        List<Product2> rows = [
            SELECT Id, Name, Name_ES__c, ProductCode, Portal_Product_Type__c,
                Tagline__c, Tagline_ES__c, Description, Description_ES__c, Benefits__c, Benefits_ES__c,
                Requirements__c, Requirements_ES__c, Min_Amount__c, Max_Amount__c,
                Min_Term_Months__c, Max_Term_Months__c, Min_Age__c
            FROM Product2
            WHERE Family = :FAMILY AND Display_on_Portal__c = TRUE AND IsActive = TRUE
            WITH SYSTEM_MODE
            ORDER BY Portal_Sort_Order__c ASC NULLS LAST, Name ASC
        ];
        OptimaProductCatalog.load(new Map<Id, Product2>(rows).keySet());
        return rows;
    }

    /** One line per product: name, type, tagline, amount and term range, starting rate. */
    public static String listProducts(String lang, String productType, String category) {
        String l = language(lang);
        List<String> lines = new List<String>();
        for (Product2 p : products()) {
            if (String.isNotBlank(productType) && !matches(p.Portal_Product_Type__c, productType)) {
                continue;
            }
            if (String.isNotBlank(category) && !matches(OptimaProductCatalog.category(p.Id), category)) {
                continue;
            }
            List<String> parts = new List<String>{ name(p, l) + ' (' + typeLabel(p, l) + ')' };
            String tagline = pick(l, p.Tagline__c, p.Tagline_ES__c);
            if (String.isNotBlank(tagline)) {
                parts.add(tagline);
            }
            parts.addAll(limitsText(p, l));
            lines.add('- ' + String.join(parts, ' · '));
        }
        if (lines.isEmpty()) {
            return l == 'es' ? 'No hay productos disponibles con ese criterio.' : 'No products match that request.';
        }
        return (l == 'es' ? 'Productos de Optima:\n' : 'Optima products:\n') + String.join(lines, '\n');
    }

    /** Full details of one product, found by name (English or Spanish) or code. */
    public static String productDetails(String productName, String lang) {
        String l = language(lang);
        Product2 p = find(productName);
        if (p == null) {
            return (l == 'es' ? 'No encontré ese producto. Productos disponibles: ' : 'I could not find that product. Available products: ')
                + productNames(l) + '.';
        }
        List<String> out = new List<String>{ name(p, l) + ' (' + typeLabel(p, l) + ')' };
        addSection(out, null, pick(l, p.Tagline__c, p.Tagline_ES__c));
        addSection(out, null, pick(l, p.Description, p.Description_ES__c));
        out.add(String.join(limitsText(p, l), ' · '));
        if (OptimaProductCatalog.rate(p.Id) != null) {
            out.add(l == 'es'
                ? 'La tasa final depende del perfil crediticio del solicitante.'
                : 'The final rate depends on the applicant\'s credit profile.');
        }
        addSection(out, l == 'es' ? 'Beneficios' : 'Benefits', pick(l, p.Benefits__c, p.Benefits_ES__c));
        addSection(out, l == 'es' ? 'Requisitos' : 'Requirements', pick(l, p.Requirements__c, p.Requirements_ES__c));
        if (p.Min_Age__c != null) {
            out.add((l == 'es' ? 'Edad mínima: ' : 'Minimum age: ') + p.Min_Age__c.intValue());
        }
        List<String> docs = new List<String>();
        for (Product_Document__c d : [
            SELECT Name, Name_EN__c, Name_ES__c, Required__c
            FROM Product_Document__c
            WHERE Product__c = :p.Id AND Active__c = TRUE
            WITH SYSTEM_MODE
            ORDER BY Sort_Order__c ASC NULLS LAST, Name ASC
        ]) {
            String docName = pick(l, String.isBlank(d.Name_EN__c) ? d.Name : d.Name_EN__c, d.Name_ES__c);
            docs.add('- ' + docName + (d.Required__c ? '' : (l == 'es' ? ' (opcional)' : ' (optional)')));
        }
        if (!docs.isEmpty()) {
            out.add((l == 'es' ? 'Documentos para solicitar:\n' : 'Documents to apply:\n') + String.join(docs, '\n'));
        }
        return String.join(out, '\n\n');
    }

    /** Estimated fixed monthly payment (French amortisation) at the product's starting rate. */
    public static String estimatePayment(String productName, Decimal amount, Integer termMonths, String lang) {
        String l = language(lang);
        Product2 p = find(productName);
        if (p == null) {
            return (l == 'es' ? 'No encontré ese producto. Productos disponibles: ' : 'I could not find that product. Available products: ')
                + productNames(l) + '.';
        }
        if (p.Portal_Product_Type__c != 'Loan') {
            return l == 'es' ? 'La estimación de cuota solo aplica a créditos.' : 'Payment estimates apply to loans only.';
        }
        if (amount == null || termMonths == null || amount <= 0 || termMonths <= 0) {
            return l == 'es' ? 'Indica el monto y el plazo en meses.' : 'Please give the amount and the term in months.';
        }
        if ((p.Min_Amount__c != null && amount < p.Min_Amount__c) || (p.Max_Amount__c != null && amount > p.Max_Amount__c)) {
            return (l == 'es' ? 'El monto debe estar entre ' : 'The amount must be between ')
                + money(p.Min_Amount__c) + (l == 'es' ? ' y ' : ' and ') + money(p.Max_Amount__c) + '.';
        }
        if ((p.Min_Term_Months__c != null && termMonths < p.Min_Term_Months__c) || (p.Max_Term_Months__c != null && termMonths > p.Max_Term_Months__c)) {
            return (l == 'es' ? 'El plazo debe estar entre ' : 'The term must be between ')
                + p.Min_Term_Months__c.intValue() + (l == 'es' ? ' y ' : ' and ') + p.Max_Term_Months__c.intValue()
                + (l == 'es' ? ' meses.' : ' months.');
        }
        if (OptimaProductCatalog.rate(p.Id) == null) {
            return l == 'es'
                ? 'Este producto no tiene una tasa publicada. Un asesor de Optima puede darte una cotización.'
                : 'This product has no published rate. An Optima advisor can give you a quote.';
        }
        Decimal payment = monthlyPayment(amount, OptimaProductCatalog.rate(p.Id), termMonths);
        Decimal total = (payment * termMonths).setScale(2);
        if (l == 'es') {
            return 'Cuota mensual estimada para ' + name(p, l) + ': ' + money(payment) + ' por ' + termMonths + ' meses'
                + ' (monto ' + money(amount) + ', tasa desde ' + rate(p) + '% anual, total aproximado ' + money(total) + ').'
                + ' Es solo una estimación: la tasa y la cuota finales dependen de tu perfil crediticio.';
        }
        return 'Estimated monthly payment for ' + name(p, l) + ': ' + money(payment) + ' for ' + termMonths + ' months'
            + ' (amount ' + money(amount) + ', rate from ' + rate(p) + '% per year, approximate total ' + money(total) + ').'
            + ' This is only an estimate: the final rate and payment depend on your credit profile.';
    }

    @TestVisible
    private static Decimal monthlyPayment(Decimal amount, Decimal annualRatePercent, Integer months) {
        Double r = annualRatePercent.doubleValue() / 100 / 12;
        if (r == 0) {
            return (amount / months).setScale(2);
        }
        Double factor = Math.pow(1 + r, months);
        return Decimal.valueOf(amount.doubleValue() * r * factor / (factor - 1)).setScale(2);
    }

    // ---------- helpers

    public static Product2 find(String key) {
        if (String.isBlank(key)) {
            return null;
        }
        String k = normalise(key);
        Product2 partial;
        for (Product2 p : products()) {
            Set<String> names = new Set<String>{ normalise(p.Name), normalise(p.Name_ES__c), normalise(p.ProductCode) };
            if (names.contains(k)) {
                return p;
            }
            for (String n : names) {
                if (partial == null && String.isNotBlank(n) && (n.contains(k) || k.contains(n))) {
                    partial = p;
                }
            }
        }
        return partial;
    }

    private static String normalise(String value) {
        if (value == null) {
            return '';
        }
        String v = value.toLowerCase().replace('_', ' ').trim();
        for (String[] pair : new List<String[]>{
            new String[]{ 'á', 'a' }, new String[]{ 'é', 'e' }, new String[]{ 'í', 'i' }, new String[]{ 'ó', 'o' }, new String[]{ 'ú', 'u' }
        }) {
            v = v.replace(pair[0], pair[1]);
        }
        return v.replaceAll('\\s+', ' ');
    }

    private static Boolean matches(String value, String wanted) {
        String w = normalise(wanted);
        String v = normalise(value);
        Map<String, String> synonyms = new Map<String, String>{
            'credito' => 'loan', 'creditos' => 'loan', 'prestamo' => 'loan', 'loans' => 'loan',
            'ahorro' => 'savings', 'saving' => 'savings', 'negocio' => 'business', 'negocios' => 'business',
            'personales' => 'personal'
        };
        if (synonyms.containsKey(w)) {
            w = synonyms.get(w);
        }
        return v == w;
    }

    private static String productNames(String l) {
        List<String> names = new List<String>();
        for (Product2 p : products()) {
            names.add(name(p, l));
        }
        return String.join(names, ', ');
    }

    private static String name(Product2 p, String l) {
        return pick(l, p.Name, p.Name_ES__c);
    }

    private static String typeLabel(Product2 p, String l) {
        String type = p.Portal_Product_Type__c == 'Savings'
            ? (l == 'es' ? 'ahorro' : 'savings')
            : (l == 'es' ? 'crédito' : 'loan');
        String category = OptimaProductCatalog.category(p.Id) == 'Business'
            ? (l == 'es' ? 'negocios' : 'business')
            : (l == 'es' ? 'personal' : 'personal');
        return type + ', ' + category;
    }

    private static List<String> limitsText(Product2 p, String l) {
        List<String> parts = new List<String>();
        Boolean loan = p.Portal_Product_Type__c == 'Loan';
        if (loan && p.Min_Amount__c != null && p.Max_Amount__c != null) {
            parts.add((l == 'es' ? 'Montos ' : 'Amounts ') + money(p.Min_Amount__c) + ' – ' + money(p.Max_Amount__c));
        } else if (!loan && p.Min_Amount__c != null) {
            parts.add((l == 'es' ? 'Apertura desde ' : 'Opening deposit from ') + money(p.Min_Amount__c));
        }
        if (p.Min_Term_Months__c != null && p.Max_Term_Months__c != null) {
            parts.add((l == 'es' ? 'Plazos ' : 'Terms ') + p.Min_Term_Months__c.intValue() + ' – ' + p.Max_Term_Months__c.intValue()
                + (l == 'es' ? ' meses' : ' months'));
        }
        if (OptimaProductCatalog.rate(p.Id) != null) {
            parts.add((l == 'es' ? 'Tasa desde ' : 'Rate from ') + rate(p) + (l == 'es' ? '% anual' : '% per year'));
        }
        return parts;
    }

    private static void addSection(List<String> out, String title, String body) {
        if (String.isBlank(body)) {
            return;
        }
        out.add(title == null ? body.trim() : title + ':\n' + body.trim());
    }

    private static String pick(String l, String en, String es) {
        return l == 'es' && String.isNotBlank(es) ? es : en;
    }

    private static String rate(Product2 p) {
        return OptimaProductCatalog.rate(p.Id).stripTrailingZeros().toPlainString();
    }

    private static String money(Decimal value) {
        if (value == null) {
            return '';
        }
        Decimal rounded = value.setScale(2);
        String text = rounded.format();
        if (rounded == rounded.setScale(0)) {
            text = rounded.setScale(0).format();
        }
        return '$' + text;
    }
}