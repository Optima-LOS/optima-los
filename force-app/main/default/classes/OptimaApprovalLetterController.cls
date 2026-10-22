/**
 * Approval letter (PDF) for an approved application: customer name, application number, product and approved
 * amount, in the applicant's language, with a "sample document" footer. Laid out by the Visualforce page
 * OptimaApprovalLetter (renderAs pdf); OptimaDecisionNotifier attaches it to the approval email and saves a copy
 * in the application's files.
 * Without sharing: the reviewer who approves may not see the applicant record.
 */
public without sharing class OptimaApprovalLetterController {

    private static final String TIME_ZONE = 'America/El_Salvador';
    private static final List<String> MONTHS_ES = new List<String>{
        'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio',
        'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'
    };
    private static final List<String> MONTHS_EN = new List<String>{
        'January', 'February', 'March', 'April', 'May', 'June',
        'July', 'August', 'September', 'October', 'November', 'December'
    };

    public Boolean found { get; private set; }
    public Boolean spanish { get; private set; }
    public String customerName { get; private set; }
    public String applicationNumber { get; private set; }
    public String productName { get; private set; }
    public String approvedAmount { get; private set; }
    public String letterDate { get; private set; }
    public Map<String, String> L { get; private set; }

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
            SELECT Name, Preferred_Language__c, Product_Name__c, Product__r.Name, Product__r.Name_ES__c,
                Approved_Amount__c, Requested_Amount__c, Manager_Reviewed_Date__c,
                Primary_Applicant__r.FirstName, Primary_Applicant__r.LastName
            FROM ApplicationForm
            WHERE Id = :applicationId
            WITH SYSTEM_MODE
            LIMIT 1
        ];
        found = !forms.isEmpty();
        ApplicationForm form = found ? forms[0] : new ApplicationForm();
        spanish = OptimaPortalService.normalizeLanguage(form.Preferred_Language__c) == 'es';
        L = labels(spanish);

        customerName = ((form.Primary_Applicant__r?.FirstName == null ? '' : form.Primary_Applicant__r.FirstName) + ' '
            + (form.Primary_Applicant__r?.LastName == null ? '' : form.Primary_Applicant__r.LastName)).trim();
        applicationNumber = form.Name;
        String localized = spanish ? form.Product__r?.Name_ES__c : form.Product__r?.Name;
        productName = String.isNotBlank(localized) ? localized : form.Product_Name__c;
        approvedAmount = money(form.Approved_Amount__c != null ? form.Approved_Amount__c : form.Requested_Amount__c);
        letterDate = formatDate(form.Manager_Reviewed_Date__c != null ? form.Manager_Reviewed_Date__c : Datetime.now(), spanish);
    }

    @TestVisible
    private static String formatDate(Datetime moment, Boolean spanish) {
        List<String> parts = moment.format('yyyy-M-d', TIME_ZONE).split('-');
        Integer month = Integer.valueOf(parts[1]);
        return spanish
            ? 'San Salvador, ' + parts[2] + ' de ' + MONTHS_ES[month - 1] + ' de ' + parts[0]
            : 'San Salvador, ' + MONTHS_EN[month - 1] + ' ' + parts[2] + ', ' + parts[0];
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

    private static Map<String, String> labels(Boolean spanish) {
        if (spanish) {
            return new Map<String, String>{
                'tagline' => 'Sociedad de Ahorro y Crédito',
                'reference' => 'Referencia',
                'title' => 'Carta de aprobación de crédito',
                'dear' => 'Estimado(a)',
                'intro1' => 'Nos complace informarle que su solicitud',
                'intro2' => 'ha sido aprobada con el siguiente detalle:',
                'customer' => 'Nombre del cliente',
                'number' => 'Número de solicitud',
                'product' => 'Producto',
                'amount' => 'Monto aprobado',
                'next' => 'Su asesor de crédito se comunicará con usted para continuar con la formalización.',
                'regards' => 'Atentamente,',
                'signature' => 'Unidad de Créditos',
                'footer' => 'Documento de muestra – no es un documento oficial de Optima ni tiene validez legal.',
                'missing' => 'No se encontró la solicitud.'
            };
        }
        return new Map<String, String>{
            'tagline' => 'Sociedad de Ahorro y Crédito',
            'reference' => 'Reference',
            'title' => 'Loan approval letter',
            'dear' => 'Dear',
            'intro1' => 'We are pleased to inform you that your application',
            'intro2' => 'has been approved with the following details:',
            'customer' => 'Customer name',
            'number' => 'Application number',
            'product' => 'Product',
            'amount' => 'Approved amount',
            'next' => 'Your loan officer will contact you to continue with the formalization.',
            'regards' => 'Sincerely,',
            'signature' => 'Credit Unit',
            'footer' => 'Sample document – not an official Optima document and not legally valid.',
            'missing' => 'The application was not found.'
        };
    }
}