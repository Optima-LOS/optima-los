/**
 * Approval letter (PDF) for an approved application, laid out like a formal Optima letter: letterhead, recipient,
 * reference, subject, the approved terms taken from the application (customer, DUI, business, product, requested and
 * approved amount in figures and words, term, nominal interest rate and TEA, payment, purpose), conditions, next steps
 * and a signature, in the applicant's language. The rates come from the product policy through LoanScheduleService, the
 * same calculation as the approval email. The footer carries Optima's contact line and a "sample document" note.
 * Laid out by the Visualforce page OptimaApprovalLetter (renderAs pdf);
 * OptimaDecisionNotifier attaches it to the approval email and saves a copy in the application's files.
 * Without sharing: the reviewer who approves may not see the applicant record.
 */
public without sharing class OptimaApprovalLetterController {

    private static final String TIME_ZONE = 'America/El_Salvador';
    private static final Integer DEFAULT_VALIDITY_DAYS = 30;
    private static final List<String> MONTHS_ES = new List<String>{
        'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio',
        'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'
    };
    private static final List<String> MONTHS_EN = new List<String>{
        'January', 'February', 'March', 'April', 'May', 'June',
        'July', 'August', 'September', 'October', 'November', 'December'
    };
    private static final List<String> ES_UNITS = new List<String>{
        '', 'uno', 'dos', 'tres', 'cuatro', 'cinco', 'seis', 'siete', 'ocho', 'nueve',
        'diez', 'once', 'doce', 'trece', 'catorce', 'quince', 'dieciséis', 'diecisiete', 'dieciocho', 'diecinueve',
        'veinte', 'veintiuno', 'veintidós', 'veintitrés', 'veinticuatro', 'veinticinco', 'veintiséis', 'veintisiete',
        'veintiocho', 'veintinueve'
    };
    private static final List<String> ES_TENS = new List<String>{
        '', '', '', 'treinta', 'cuarenta', 'cincuenta', 'sesenta', 'setenta', 'ochenta', 'noventa'
    };
    private static final List<String> ES_HUNDREDS = new List<String>{
        '', 'ciento', 'doscientos', 'trescientos', 'cuatrocientos', 'quinientos', 'seiscientos', 'setecientos',
        'ochocientos', 'novecientos'
    };
    private static final List<String> EN_UNITS = new List<String>{
        '', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', 'eleven', 'twelve',
        'thirteen', 'fourteen', 'fifteen', 'sixteen', 'seventeen', 'eighteen', 'nineteen'
    };
    private static final List<String> EN_TENS = new List<String>{
        '', '', 'twenty', 'thirty', 'forty', 'fifty', 'sixty', 'seventy', 'eighty', 'ninety'
    };

    /** One line of the approved-terms table. */
    public class Row {
        public String label { get; private set; }
        public String value { get; private set; }
        public Boolean strong { get; private set; }
        public Row(String label, String value, Boolean strong) {
            this.label = label;
            this.value = value;
            this.strong = strong;
        }
    }

    public Boolean found { get; private set; }
    public Boolean spanish { get; private set; }
    public Boolean isLoan { get; private set; }
    public Map<String, String> L { get; private set; }
    public String letterDate { get; private set; }
    public String reference { get; private set; }
    public String recipientTitle { get; private set; }
    public String customerName { get; private set; }
    public List<String> addressLines { get; private set; }
    public String salutation { get; private set; }
    public String intro { get; private set; }
    public List<Row> rows { get; private set; }
    public String conditions { get; private set; }
    public String validity { get; private set; }
    public List<String> steps { get; private set; }
    // Kept for the short summary values used by tests and by the email.
    public String applicationNumber { get; private set; }
    public String productName { get; private set; }
    public String approvedAmount { get; private set; }

    public OptimaApprovalLetterController() {
        Id applicationId;
        try {
            applicationId = (Id) ApexPages.currentPage().getParameters().get('id');
        } catch (Exception e) {
            applicationId = null;
        }
        load(applicationId);
    }

    /** The letter as a PDF. Tests get a placeholder because Visualforce pages can't be rendered in tests. */
    public static Blob render(Id applicationId) {
        PageReference page = Page.OptimaApprovalLetter;
        page.getParameters().put('id', applicationId);
        return Test.isRunningTest() ? Blob.valueOf('PDF ' + applicationId) : page.getContentAsPDF();
    }

    /** File name of the letter, in the applicant's language. */
    public static String fileName(String applicationNumber, String language) {
        return (OptimaPortalService.normalizeLanguage(language) == 'es' ? 'Carta de aprobación ' : 'Approval letter ')
            + applicationNumber + '.pdf';
    }

    @TestVisible
    private void load(Id applicationId) {
        List<ApplicationForm> forms = applicationId == null ? new List<ApplicationForm>() : [
            SELECT Name, Preferred_Language__c, Product_Type__c, Product_Code__c, Product_Name__c,
                Product__r.Name, Product__r.Name_ES__c, Requested_Amount__c, Approved_Amount__c, Term_Months__c,
                Loan_Purpose__c, Initial_Deposit__c, Submitted_Date__c, Manager_Reviewed_Date__c,
                Primary_Applicant__r.FirstName, Primary_Applicant__r.LastName, Primary_Applicant__r.DUI_Number__c,
                Primary_Applicant__r.Gender__c, Primary_Applicant__r.Address_Line__c, Primary_Applicant__r.Municipality__c,
                Primary_Applicant__r.Department__c, Primary_Applicant__r.Employer_Business_Name__c
            FROM ApplicationForm
            WHERE Id = :applicationId
            WITH SYSTEM_MODE
            LIMIT 1
        ];
        found = !forms.isEmpty();
        ApplicationForm form = found ? forms[0] : new ApplicationForm();
        Applicant person = form.Primary_Applicant__r != null ? form.Primary_Applicant__r : new Applicant();
        spanish = OptimaPortalService.normalizeLanguage(form.Preferred_Language__c) == 'es';
        isLoan = form.Product_Type__c != 'Savings';
        L = labels(spanish);

        applicationNumber = form.Name;
        String localized = spanish ? form.Product__r?.Name_ES__c : form.Product__r?.Name;
        productName = String.isNotBlank(localized) ? localized : form.Product_Name__c;
        Decimal approved = form.Approved_Amount__c != null ? form.Approved_Amount__c : form.Requested_Amount__c;
        approvedAmount = money(approved);
        letterDate = 'San Salvador, ' + formatDate(form.Manager_Reviewed_Date__c != null ? form.Manager_Reviewed_Date__c : Datetime.now(), spanish);
        reference = L.get('refPrefix') + (applicationNumber == null ? '' : applicationNumber);

        // Recipient block and greeting.
        customerName = join(new List<String>{ person.FirstName, person.LastName }, ' ');
        String surname = String.isNotBlank(person.LastName) ? person.LastName : customerName;
        if (person.Gender__c == 'Female') {
            recipientTitle = L.get('titleFemale');
            salutation = format(L.get('dearFemale'), surname);
        } else if (person.Gender__c == 'Male') {
            recipientTitle = L.get('titleMale');
            salutation = format(L.get('dearMale'), surname);
        } else {
            recipientTitle = L.get('titleNeutral');
            salutation = format(L.get('dearNeutral'), customerName);
        }
        addressLines = new List<String>();
        if (String.isNotBlank(person.Address_Line__c)) {
            addressLines.add(person.Address_Line__c);
        }
        String place = join(new List<String>{ person.Municipality__c, picklistLabel(Schema.Applicant.Department__c, person.Department__c) }, ', ');
        if (String.isNotBlank(place)) {
            addressLines.add(place);
        }

        String submitted = form.Submitted_Date__c == null ? null : formatDate(form.Submitted_Date__c, spanish);
        intro = format(L.get(isLoan ? (submitted == null ? 'introLoan' : 'introLoanDated') : 'introOther'),
            applicationNumber, submitted);

        // Approved terms, only the lines the application has.
        rows = new List<Row>();
        addRow(L.get('rowCustomer'), customerName, false);
        addRow('DUI', person.DUI_Number__c, false);
        addRow(L.get('rowBusiness'), person.Employer_Business_Name__c, false);
        addRow(L.get('rowNumber'), applicationNumber, false);
        addRow(L.get('rowProduct'), productName, false);
        if (isLoan) {
            if (form.Requested_Amount__c != null && form.Requested_Amount__c != approved) {
                addRow(L.get('rowRequested'), money(form.Requested_Amount__c), false);
            }
            addRow(L.get('rowApproved'), approved == null ? null : approvedAmount + ' (' + amountInWords(approved, spanish) + ')', true);
            addRow(L.get('rowTerm'), form.Term_Months__c == null ? null : form.Term_Months__c.intValue() + ' ' + L.get('months'), false);
            LoanScheduleService.Schedule schedule = scheduleFor(form.Product_Code__c, approved, form.Term_Months__c);
            if (schedule != null) {
                String nominal = percent(schedule.nominalAnnualRatePct, spanish);
                addRow(L.get('rowRate'), nominal == null ? null : format(L.get('rateNominal'), nominal), false);
                addRow(L.get('rowTea'), percent(schedule.teaPct, spanish), false);
            }
            addRow(L.get('rowPayment'), form.Term_Months__c == null ? null : L.get('payment'), false);
            addRow(L.get('rowPurpose'), form.Loan_Purpose__c, false);
        } else {
            addRow(L.get('rowDeposit'), form.Initial_Deposit__c == null ? null : money(form.Initial_Deposit__c), true);
        }

        // Conditions and validity come from the product policy (Custom Metadata), with safe defaults.
        Product_Policy__mdt policy = isLoan ? LoanScheduleService.policyFor(form.Product_Code__c) : null;
        conditions = policy == null ? null : (spanish ? policy.Conditions_ES__c : policy.Conditions_EN__c);
        Integer days = policy?.Offer_Validity_Days__c == null ? DEFAULT_VALIDITY_DAYS : policy.Offer_Validity_Days__c.intValue();
        validity = format(L.get('validity'), String.valueOf(days), null);

        steps = new List<String>{ L.get('step1'), L.get('step2') };
        if (isLoan) {
            steps.add(L.get('step3'));
            if (String.isNotBlank(conditions) && (conditions.containsIgnoreCase('fiador') || conditions.containsIgnoreCase('guarantor'))) {
                steps.add(L.get('stepGuarantor'));
            }
            steps.add(L.get('step4'));
        } else {
            steps.add(L.get('stepDeposit'));
        }
    }

    private void addRow(String label, String value, Boolean strong) {
        if (String.isNotBlank(value)) {
            rows.add(new Row(label, value, strong));
        }
    }

    /** The product's rates for this amount and term; none when the product has no rate policy. */
    private static LoanScheduleService.Schedule scheduleFor(String productCode, Decimal amount, Decimal termMonths) {
        try {
            return LoanScheduleService.forProduct(productCode, amount, termMonths == null ? null : termMonths.intValue());
        } catch (LoanScheduleService.ScheduleException e) {
            return null;
        }
    }

    /** 24.00 % in Spanish, 24.00% in English. */
    @TestVisible
    private static String percent(Decimal value, Boolean spanish) {
        return value == null ? null : value.setScale(2, RoundingMode.HALF_UP).toPlainString() + (spanish ? ' %' : '%');
    }

    // ------------------------------------------------------------------ formatting

    @TestVisible
    private static String formatDate(Datetime moment, Boolean spanish) {
        List<String> parts = moment.format('yyyy-M-d', TIME_ZONE).split('-');
        Integer month = Integer.valueOf(parts[1]);
        return spanish
            ? parts[2] + ' de ' + MONTHS_ES[month - 1] + ' de ' + parts[0]
            : MONTHS_EN[month - 1] + ' ' + parts[2] + ', ' + parts[0];
    }

    /** US dollars with thousands separators, independent of the running user's locale: $3,000.00. */
    @TestVisible
    private static String money(Decimal value) {
        if (value == null) {
            return '';
        }
        String digits = String.valueOf(value.setScale(2, RoundingMode.HALF_UP).abs());
        String whole = digits.substringBefore('.');
        String grouped = '';
        while (whole.length() > 3) {
            grouped = ',' + whole.right(3) + grouped;
            whole = whole.left(whole.length() - 3);
        }
        return (value < 0 ? '-$' : '$') + whole + grouped + '.' + digits.substringAfter('.');
    }

    /** The amount as written on Salvadoran documents: "tres mil 00/100 dólares" / "three thousand and 00/100 US dollars". */
    @TestVisible
    private static String amountInWords(Decimal value, Boolean spanish) {
        Decimal rounded = value.setScale(2, RoundingMode.HALF_UP).abs();
        Long whole = rounded.longValue();
        String cents = String.valueOf(rounded).substringAfter('.');
        return spanish
            ? spanishWords(whole) + ' ' + cents + '/100 dólares'
            : englishWords(whole) + ' and ' + cents + '/100 US dollars';
    }

    @TestVisible
    private static String spanishWords(Long n) {
        if (n == 0) {
            return 'cero';
        }
        Long millions = n / 1000000;
        Long thousands = Math.mod(n, 1000000) / 1000;
        Long rest = Math.mod(n, 1000);
        List<String> parts = new List<String>();
        if (millions > 0) {
            parts.add(millions == 1 ? 'un millón' : shortForm(spanishBelowThousand(millions.intValue())) + ' millones');
        }
        if (thousands > 0) {
            parts.add(thousands == 1 ? 'mil' : shortForm(spanishBelowThousand(thousands.intValue())) + ' mil');
        }
        if (rest > 0) {
            parts.add(spanishBelowThousand(rest.intValue()));
        }
        return shortForm(String.join(parts, ' '));
    }

    private static String spanishBelowThousand(Integer n) {
        if (n == 100) {
            return 'cien';
        }
        Integer rest = Math.mod(n, 100);
        String restWords = rest < 30
            ? ES_UNITS[rest]
            : ES_TENS[rest / 10] + (Math.mod(rest, 10) == 0 ? '' : ' y ' + ES_UNITS[Math.mod(rest, 10)]);
        return (ES_HUNDREDS[n / 100] + ' ' + restWords).trim();
    }

    /** "uno" becomes "un" before mil, millones or the currency: "veintiún mil", "treinta y un dólares". */
    private static String shortForm(String words) {
        if (words.endsWith('veintiuno')) {
            return words.removeEnd('veintiuno') + 'veintiún';
        }
        return words.endsWith('uno') ? words.removeEnd('uno') + 'un' : words;
    }

    @TestVisible
    private static String englishWords(Long n) {
        if (n == 0) {
            return 'zero';
        }
        Long millions = n / 1000000;
        Long thousands = Math.mod(n, 1000000) / 1000;
        Long rest = Math.mod(n, 1000);
        List<String> parts = new List<String>();
        if (millions > 0) {
            parts.add(englishBelowThousand(millions.intValue()) + ' million');
        }
        if (thousands > 0) {
            parts.add(englishBelowThousand(thousands.intValue()) + ' thousand');
        }
        if (rest > 0) {
            parts.add(englishBelowThousand(rest.intValue()));
        }
        return String.join(parts, ' ');
    }

    private static String englishBelowThousand(Integer n) {
        List<String> parts = new List<String>();
        if (n >= 100) {
            parts.add(EN_UNITS[n / 100] + ' hundred');
            n = Math.mod(n, 100);
        }
        if (n >= 20) {
            parts.add(EN_TENS[n / 10] + (Math.mod(n, 10) == 0 ? '' : '-' + EN_UNITS[Math.mod(n, 10)]));
        } else if (n > 0) {
            parts.add(EN_UNITS[n]);
        }
        return String.join(parts, ' ');
    }

    private static String picklistLabel(Schema.SObjectField field, String value) {
        if (String.isBlank(value)) {
            return null;
        }
        for (Schema.PicklistEntry entry : field.getDescribe().getPicklistValues()) {
            if (entry.getValue() == value) {
                return entry.getLabel();
            }
        }
        return value.replace('_', ' ');
    }

    private static String join(List<String> values, String separator) {
        List<String> kept = new List<String>();
        for (String v : values) {
            if (String.isNotBlank(v)) {
                kept.add(v.trim());
            }
        }
        return String.join(kept, separator);
    }

    private static String format(String template, String first, String second) {
        return template.replace('{0}', first == null ? '' : first).replace('{1}', second == null ? '' : second);
    }

    private static String format(String template, String first) {
        return format(template, first, null);
    }

    // ------------------------------------------------------------------ wording

    private static Map<String, String> labels(Boolean spanish) {
        Map<String, String> common = new Map<String, String>{
            'legalName' => 'Sociedad de Ahorro y Crédito Optima, S.A.',
            'signName' => spanish ? 'Lic. Ana Martínez' : 'Ana Martínez',
            'signOrg' => 'Sociedad de Ahorro y Crédito Optima, S.A.',
            'footerContact' => '75 Avenida Norte y 9a Calle Pte. N° 536, Colonia Escalón, San Salvador  ·  Call Center (503) 2121-0606  ·  atencionalcliente@optima.com.sv  ·  optima.com.sv'
        };
        if (spanish) {
            common.putAll(new Map<String, String>{
                'authorized' => 'Institución autorizada por la Superintendencia del Sistema Financiero',
                'refPrefix' => 'Ref.: CA-',
                'titleFemale' => 'Señora',
                'titleMale' => 'Señor',
                'titleNeutral' => 'Señor(a)',
                'present' => 'Presente.',
                'dearFemale' => 'Estimada señora {0}:',
                'dearMale' => 'Estimado señor {0}:',
                'dearNeutral' => 'Estimado(a) {0}:',
                'subject' => 'Asunto: Aprobación de solicitud de crédito',
                'subjectOther' => 'Asunto: Aprobación de solicitud',
                'introLoanDated' => 'Por medio de la presente, nos complace comunicarle que el Comité de Crédito de Optima ha aprobado su solicitud de crédito {0}, presentada el {1}, en los términos siguientes:',
                'introLoan' => 'Por medio de la presente, nos complace comunicarle que el Comité de Crédito de Optima ha aprobado su solicitud de crédito {0} en los términos siguientes:',
                'introOther' => 'Por medio de la presente, nos complace comunicarle que su solicitud {0} ha sido aprobada en los términos siguientes:',
                'details' => 'Condiciones de la aprobación',
                'rowCustomer' => 'Cliente',
                'rowBusiness' => 'Negocio',
                'rowNumber' => 'Número de solicitud',
                'rowProduct' => 'Producto',
                'rowRequested' => 'Monto solicitado',
                'rowApproved' => 'Monto aprobado',
                'rowTerm' => 'Plazo',
                'months' => 'meses',
                'rowRate' => 'Tasa de interés',
                'rateNominal' => '{0} nominal anual',
                'rowTea' => 'Tasa Efectiva Anual (TEA)',
                'rowPayment' => 'Forma de pago',
                'payment' => 'Cuotas mensuales y consecutivas',
                'rowPurpose' => 'Destino del crédito',
                'rowDeposit' => 'Depósito inicial',
                'conditionsLabel' => 'Condiciones para la formalización:',
                'validity' => 'Esta aprobación tiene una vigencia de {0} días a partir de la fecha de esta carta.',
                'stepsTitle' => 'Próximos pasos',
                'step1' => 'Su asesor de crédito se comunicará con usted para coordinar la formalización.',
                'step2' => 'Presente su Documento Único de Identidad (DUI) original y vigente.',
                'step3' => 'Firme el contrato de crédito y el pagaré en la agencia acordada.',
                'stepGuarantor' => 'Su fiador deberá presentarse con su DUI original para firmar como codeudor.',
                'step4' => 'Una vez formalizado el crédito, el desembolso se realizará según lo acordado con su asesor.',
                'stepDeposit' => 'Realice su depósito de apertura en cualquiera de nuestras agencias.',
                'subjectTo' => 'Esta aprobación está sujeta a la verificación de la documentación original y a las políticas de crédito vigentes de Optima.',
                'thanks' => 'Agradecemos la confianza depositada en Optima y quedamos a su disposición para cualquier consulta.',
                'regards' => 'Atentamente,',
                'signTitle' => 'Gerente de Créditos',
                'footerSample' => 'Documento de muestra – no es un documento oficial de Optima ni tiene validez legal.',
                'missing' => 'No se encontró la solicitud.'
            });
        } else {
            common.putAll(new Map<String, String>{
                'authorized' => 'Institution authorized by the Superintendencia del Sistema Financiero',
                'refPrefix' => 'Ref.: AL-',
                'titleFemale' => 'Ms.',
                'titleMale' => 'Mr.',
                'titleNeutral' => '',
                'present' => '',
                'dearFemale' => 'Dear Ms. {0},',
                'dearMale' => 'Dear Mr. {0},',
                'dearNeutral' => 'Dear {0},',
                'subject' => 'Subject: Approval of your loan application',
                'subjectOther' => 'Subject: Approval of your application',
                'introLoanDated' => 'We are pleased to inform you that Optima\'s Credit Committee has approved your loan application {0}, submitted on {1}, on the following terms:',
                'introLoan' => 'We are pleased to inform you that Optima\'s Credit Committee has approved your loan application {0} on the following terms:',
                'introOther' => 'We are pleased to inform you that your application {0} has been approved on the following terms:',
                'details' => 'Approved terms',
                'rowCustomer' => 'Customer',
                'rowBusiness' => 'Business',
                'rowNumber' => 'Application number',
                'rowProduct' => 'Product',
                'rowRequested' => 'Requested amount',
                'rowApproved' => 'Approved amount',
                'rowTerm' => 'Term',
                'months' => 'months',
                'rowRate' => 'Interest rate',
                'rateNominal' => '{0} nominal per year',
                'rowTea' => 'Effective annual rate (TEA)',
                'rowPayment' => 'Repayment',
                'payment' => 'Consecutive monthly installments',
                'rowPurpose' => 'Purpose of the loan',
                'rowDeposit' => 'Initial deposit',
                'conditionsLabel' => 'Conditions for formalization:',
                'validity' => 'This approval is valid for {0} days from the date of this letter.',
                'stepsTitle' => 'Next steps',
                'step1' => 'Your loan officer will contact you to arrange the formalization.',
                'step2' => 'Bring your original, valid Single Identity Document (DUI).',
                'step3' => 'Sign the loan contract and the promissory note at the agreed branch.',
                'stepGuarantor' => 'Your guarantor must also attend with their original DUI to sign as co-debtor.',
                'step4' => 'Once the loan is formalized, the disbursement will be made as agreed with your loan officer.',
                'stepDeposit' => 'Make your opening deposit at any of our branches.',
                'subjectTo' => 'This approval is subject to the verification of the original documents and to Optima\'s current credit policies.',
                'thanks' => 'Thank you for your trust in Optima. We remain at your disposal for any questions.',
                'regards' => 'Sincerely,',
                'signTitle' => 'Credit Manager',
                'footerSample' => 'Sample document – not an official Optima document and not legally valid.',
                'missing' => 'The application was not found.'
            });
        }
        return common;
    }
}