/**
 * Business logic for the Optima guest portal: catalogue, registration (Lead + Applicant +
 * Application Form + document checklist), resume links, personal info, uploads and submission.
 * Runs without sharing because every caller is the site guest user; access to an application
 * is authorised solely by its link token (see OptimaTokenService).
 */
public without sharing class OptimaPortalService {
    public static final String STATUS_REGISTERED = 'Registered';
    public static final String STATUS_IN_PROGRESS = 'In Progress';
    public static final String STATUS_SUBMITTED = 'Submitted';
    public static final Set<String> SUBMITTED_STATUSES = new Set<String>{
        'Submitted',
        'Under Review',
        'Approved',
        'Rejected'
    };

    private static final Set<String> RESUMABLE_STATUSES = new Set<String>{ STATUS_REGISTERED, STATUS_IN_PROGRESS };
    // Document Checklist Item statuses: New (not uploaded), Pending (uploaded, awaiting review), Accepted, Rejected.
    private static final String ITEM_NEW = 'New';
    private static final String ITEM_PENDING = 'Pending';
    private static final String ITEM_ACCEPTED = 'Accepted';
    private static final Set<String> COMPLETED_ITEM_STATUSES = new Set<String>{ 'Pending', 'Accepted' };
    // The website keeps its own document wording.
    private static final Map<String, String> PORTAL_STATUS_BY_ITEM_STATUS = new Map<String, String>{
        'New' => 'Pending',
        'Pending' => 'Uploaded',
        'Accepted' => 'Verified',
        'Rejected' => 'Rejected'
    };
    private static final String TYPE_LOAN = 'Loan';
    private static final String REQUIREMENT_ALL = 'All';
    private static final String STEP_PERSONAL = 'personal';
    private static final String STEP_DOCUMENTS = 'documents';
    private static final String STEP_REVIEW = 'review';
    private static final String LANG_EN = 'en';
    private static final String LANG_ES = 'es';
    private static final Decimal MAX_CURRENCY = 99999999999999.99;
    private static final Integer DEFAULT_MAX_FILE_MB = 3;

    private static final String EMAIL_REGEX = '[A-Za-z0-9._%+\'-]+@[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)*\\.[A-Za-z]{2,}';
    // Any ID number (DUI, national ID, social security, passport): 4-20 letters, digits, spaces or hyphens.
    private static final String DUI_REGEX = '[A-Z0-9][A-Z0-9 -]{3,19}';
    // Salvadoran number without country code (stored as +503 XXXX-XXXX).
    private static final String PHONE_REGEX = '[267]\\d{7}';

    private static final Map<String, String> MIME_BY_EXTENSION = new Map<String, String>{
        'pdf' => 'application/pdf',
        'png' => 'image/png',
        'jpg' => 'image/jpeg',
        'jpeg' => 'image/jpeg'
    };
    // Leading bytes (hex) that each accepted file type must start with.
    private static final Map<String, String> SIGNATURE_BY_MIME = new Map<String, String>{
        'application/pdf' => '25504446',
        'image/png' => '89504e47',
        'image/jpeg' => 'ffd8ff'
    };

    @TestVisible
    private static Optima_Portal_Setting__mdt settingsCache;
    private static List<Optima_Product__mdt> productCache;
    private static Map<String, Product2> productRecordByCode;
    private static List<Optima_Document_Requirement__mdt> requirementCache;

    // ------------------------------------------------------------------ catalogue

    public static List<OptimaPortalModels.ProductDTO> getProducts() {
        List<OptimaPortalModels.ProductDTO> products = new List<OptimaPortalModels.ProductDTO>();
        for (Optima_Product__mdt product : allProducts()) {
            if (product.Active__c) {
                products.add(toProductDto(product));
            }
        }
        return products;
    }

    public static OptimaPortalModels.ProductDTO getProduct(String productCode) {
        Optima_Product__mdt product = findProduct(productCode, true);
        if (product == null) {
            throw new OptimaPortalException(OptimaPortalException.INVALID_PRODUCT);
        }
        return toProductDto(product);
    }

    // ------------------------------------------------------------------ registration

    /** Validated, normalised registration input. Nothing is written until it is passed to register(). */
    public class RegistrationRequest {
        public Optima_Product__mdt product;
        public String firstName;
        public String lastName;
        public String email;
        public String mobile;
        public String dui;
        public Date dateOfBirth;
        public Decimal requestedAmount;
        public Integer termMonths;
        public String loanPurpose;
        public Decimal initialDeposit;
        public String language;
        public String siteUrl;
        public String applicationPath;

        /** Normalised payload; validateRegistration() accepts it again unchanged (used for OTP storage). */
        public String toJson() {
            return JSON.serialize(
                new Map<String, Object>{
                    'productCode' => product.DeveloperName,
                    'firstName' => firstName,
                    'lastName' => lastName,
                    'email' => email,
                    'mobilePhone' => mobile,
                    'dui' => dui,
                    'dateOfBirth' => dateOfBirth == null ? null : String.valueOf(dateOfBirth),
                    'requestedAmount' => requestedAmount,
                    'termMonths' => termMonths,
                    'loanPurpose' => loanPurpose,
                    'initialDeposit' => initialDeposit,
                    'privacyConsent' => true,
                    'language' => language,
                    'siteUrl' => siteUrl,
                    'applicationPath' => applicationPath
                }
            );
        }
    }

    public class RegistrationOutcome {
        public Id formId;
        public OptimaPortalModels.RegistrationResult result;
    }

    /** Direct (unverified) registration; only allowed while email OTP is switched off. */
    public static OptimaPortalModels.RegistrationResult registerApplicant(String payloadJson) {
        if (OptimaOtpService.isEnabled()) {
            throw new OptimaPortalException(OptimaPortalException.OTP_REQUIRED);
        }
        return register(validateRegistration(payloadJson)).result;
    }

    /** Runs every registration rule without writing anything. */
    public static RegistrationRequest validateRegistration(String payloadJson) {
        Map<String, Object> payload = parseJson(payloadJson);

        String productCode = cleanText(str(payload, 'productCode'), 40);
        String firstName = cleanText(str(payload, 'firstName'), 80);
        String lastName = cleanText(str(payload, 'lastName'), 80);
        String emailInput = str(payload, 'email');
        String mobileInput = str(payload, 'mobilePhone');
        String duiInput = str(payload, 'dui');
        String dobInput = str(payload, 'dateOfBirth');
        // ID number and date of birth are optional here: the site asks for them in the personal-info step.
        for (String value : new List<String>{ productCode, firstName, lastName, emailInput, mobileInput }) {
            if (String.isBlank(value)) {
                throw new OptimaPortalException(OptimaPortalException.REQUIRED_FIELDS);
            }
        }
        if (!toBoolean(payload.get('privacyConsent'))) {
            throw new OptimaPortalException(OptimaPortalException.CONSENT_REQUIRED);
        }

        RegistrationRequest request = new RegistrationRequest();
        request.product = findProduct(productCode, true);
        if (request.product == null) {
            throw new OptimaPortalException(OptimaPortalException.INVALID_PRODUCT);
        }
        request.firstName = firstName;
        request.lastName = lastName;
        request.email = normalizeEmail(emailInput);
        request.dui = String.isBlank(duiInput) ? null : normalizeDui(duiInput);
        request.mobile = normalizePhone(mobileInput);
        if (String.isNotBlank(dobInput)) {
            request.dateOfBirth = parseDate(dobInput);
            checkAge(request.dateOfBirth, request.product);
        }
        request.language = normalizeLanguage(str(payload, 'language'));
        request.siteUrl = cleanText(str(payload, 'siteUrl'), 255);
        request.applicationPath = cleanText(str(payload, 'applicationPath'), 100);
        applyAmounts(request, payload);
        return request;
    }

    /** Creates or updates the Lead, then the form, primary applicant and checklist, and emails the link. */
    public static RegistrationOutcome register(RegistrationRequest request) {
        Optima_Product__mdt product = request.product;
        Application_Form__c form = new Application_Form__c(
            Product_Code__c = product.DeveloperName,
            Product_Name__c = englishName(product).left(120),
            Product_Type__c = product.Product_Type__c,
            Requested_Amount__c = request.requestedAmount,
            Term_Months__c = request.termMonths,
            Loan_Purpose__c = request.loanPurpose,
            Initial_Deposit__c = request.initialDeposit,
            Status__c = STATUS_REGISTERED,
            Channel__c = 'Digital Portal',
            Privacy_Consent__c = true,
            Preferred_Language__c = request.language,
            Registration_Date__c = Datetime.now(),
            Current_Step__c = STEP_PERSONAL,
            Link_Sent_Count__c = 0
        );

        form.Product__c = productRecord(product.DeveloperName)?.Id;

        Lead lead = saveLead(request);
        form.Lead__c = lead.Id;
        insert form;

        Applicant__c applicant = new Applicant__c(
            Name = fullName(request.firstName, request.lastName),
            Applicant_Type__c = 'Primary',
            Lead__c = lead.Id,
            Application_Form__c = form.Id,
            First_Name__c = request.firstName,
            Last_Name__c = request.lastName,
            Email__c = request.email,
            Mobile_Phone__c = request.mobile,
            DUI_Number__c = request.dui,
            Date_of_Birth__c = request.dateOfBirth,
            Preferred_Language__c = request.language,
            Personal_Info_Completed__c = false
        );
        insert applicant;

        form.Primary_Applicant__c = applicant.Id;
        String token = OptimaTokenService.applyNewToken(form);
        update form;

        Database.update(new Lead(Id = lead.Id, Latest_Application_Form__c = form.Id), leadDmlOptions());

        List<DocumentChecklistItem> checklist = buildDocumentChecklist(form.Id, applicant.Id, product);
        if (!checklist.isEmpty()) {
            insert checklist;
        }

        String applicationNumber = [SELECT Name FROM Application_Form__c WHERE Id = :form.Id].Name;
        String link = OptimaTokenService.buildApplicationUrl(
            token,
            request.language,
            request.siteUrl,
            request.applicationPath
        );

        OptimaPortalModels.RegistrationResult result = new OptimaPortalModels.RegistrationResult();
        result.success = true;
        result.applicationNumber = applicationNumber;
        result.maskedEmail = maskEmail(request.email);
        result.accessToken = token;
        result.language = request.language;
        result.emailSent = OptimaEmailService.sendApplicationLink(
            request.email,
            request.firstName,
            applicationNumber,
            localizedName(product, form.Product_Name__c, request.language),
            link,
            request.language
        );

        RegistrationOutcome outcome = new RegistrationOutcome();
        outcome.formId = form.Id;
        outcome.result = result;
        return outcome;
    }

    /**
     * Emails a fresh link when the email + application number match an open application.
     * Always returns true for well-formed input so callers cannot probe which applications exist.
     */
    public static Boolean requestResumeLink(
        String email,
        String applicationNumber,
        String language,
        String siteUrl,
        String applicationPath
    ) {
        if (String.isBlank(email) || String.isBlank(applicationNumber)) {
            throw new OptimaPortalException(OptimaPortalException.REQUIRED_FIELDS);
        }
        Application_Form__c match = findResumableForm(normalizeEmail(email), applicationNumber);
        if (match == null) {
            return true;
        }

        Application_Form__c tokenUpdate = new Application_Form__c(
            Id = match.Id,
            Link_Sent_Count__c = match.Link_Sent_Count__c
        );
        String token = OptimaTokenService.applyNewToken(tokenUpdate);
        update tokenUpdate;

        String lang = normalizeLanguage(String.isBlank(language) ? match.Preferred_Language__c : language);
        String link = OptimaTokenService.buildApplicationUrl(token, lang, siteUrl, applicationPath);
        OptimaEmailService.sendApplicationLink(
            match.Primary_Applicant__r.Email__c,
            match.Primary_Applicant__r.First_Name__c,
            match.Name,
            localizedName(findProduct(match.Product_Code__c, false), match.Product_Name__c, lang),
            link,
            lang
        );
        return true;
    }

    /** Open (Registered / In Progress) application matching the number and primary applicant email, or null. */
    public static Application_Form__c findResumableForm(String normalizedEmail, String applicationNumber) {
        String applicationName = normalizeApplicationNumber(applicationNumber);
        if (applicationName == null || String.isBlank(normalizedEmail)) {
            return null;
        }
        List<Application_Form__c> matches = [
            SELECT
                Id,
                Name,
                Product_Code__c,
                Product_Name__c,
                Preferred_Language__c,
                Link_Sent_Count__c,
                Primary_Applicant__r.First_Name__c,
                Primary_Applicant__r.Email__c
            FROM Application_Form__c
            WHERE
                Name = :applicationName
                AND Primary_Applicant__r.Email__c = :normalizedEmail
                AND Status__c IN :RESUMABLE_STATUSES
            ORDER BY CreatedDate DESC
            LIMIT 1
        ];
        return matches.isEmpty() ? null : matches[0];
    }

    // ------------------------------------------------------------------ application (token-gated)

    public static OptimaPortalModels.ApplicationDTO getApplication(String token) {
        return buildApplicationDto(OptimaTokenService.resolveFormId(token));
    }

    public static OptimaPortalModels.ApplicationDTO savePersonalInfo(String token, String applicantJson) {
        Application_Form__c form = loadForm(OptimaTokenService.resolveFormId(token));
        if (isSubmitted(form)) {
            throw new OptimaPortalException(OptimaPortalException.ALREADY_SUBMITTED);
        }
        Map<String, Object> data = parseJson(applicantJson);
        Applicant__c applicant = loadApplicant(form.Primary_Applicant__c);
        if (applicant == null) {
            throw new OptimaPortalException(OptimaPortalException.INVALID_LINK);
        }

        Optima_Product__mdt product = findProduct(form.Product_Code__c, false);
        Application_Form__c formUpdate = new Application_Form__c(Id = form.Id, Current_Step__c = STEP_DOCUMENTS);

        // The customer may switch product in "Your request".
        String productCode = cleanText(str(data, 'productCode'), 40);
        if (productCode != null && productCode != form.Product_Code__c) {
            Optima_Product__mdt switched = findProduct(productCode, true);
            if (switched == null) {
                throw new OptimaPortalException(OptimaPortalException.INVALID_PRODUCT);
            }
            product = switched;
            formUpdate.Product_Code__c = switched.DeveloperName;
            formUpdate.Product_Name__c = englishName(switched).left(120);
            formUpdate.Product_Type__c = switched.Product_Type__c;
            formUpdate.Product__c = productRecord(switched.DeveloperName)?.Id;
            formUpdate.Requested_Amount__c = null;
            formUpdate.Term_Months__c = null;
            formUpdate.Loan_Purpose__c = null;
            formUpdate.Initial_Deposit__c = null;
        }

        applyPersonalInfo(applicant, data, product);
        applicant.Personal_Info_Completed__c = isPersonalInfoComplete(applicant);
        applyRequest(formUpdate, data, product);
        update applicant;
        if (formUpdate.Product_Code__c != null) {
            syncChecklist(form.Id, applicant.Id, product);
        }

        if (form.Status__c == STATUS_REGISTERED) {
            formUpdate.Status__c = STATUS_IN_PROGRESS;
        }
        update formUpdate;
        return buildApplicationDto(form.Id);
    }

    public static OptimaPortalModels.DocumentDTO uploadDocument(
        String token,
        String documentId,
        String fileName,
        String base64Data,
        String contentType
    ) {
        Application_Form__c form = loadForm(OptimaTokenService.resolveFormId(token));
        if (isSubmitted(form)) {
            throw new OptimaPortalException(OptimaPortalException.ALREADY_SUBMITTED);
        }
        DocumentChecklistItem doc = findDocument(form.Id, documentId);
        if (doc.Status == ITEM_ACCEPTED) {
            throw new OptimaPortalException(OptimaPortalException.DOCUMENT_LOCKED);
        }

        String safeName = sanitizeFileName(fileName);
        String extension = safeName != null && safeName.contains('.') ? safeName.substringAfterLast('.').toLowerCase() : '';
        String mimeType = String.isBlank(contentType)
            ? MIME_BY_EXTENSION.get(extension)
            : contentType.substringBefore(';').trim().toLowerCase();
        if (!SIGNATURE_BY_MIME.containsKey(mimeType) || MIME_BY_EXTENSION.get(extension) != mimeType) {
            throw new OptimaPortalException(OptimaPortalException.INVALID_FILE_TYPE);
        }

        String data = base64Data;
        if (data != null && data.startsWith('data:')) {
            data = data.substringAfter(',');
        }
        if (String.isBlank(data)) {
            throw new OptimaPortalException(OptimaPortalException.REQUIRED_FIELDS);
        }
        Long maxBytes = maxFileBytes();
        // Reject oversized payloads before decoding them onto the heap.
        if (estimateDecodedSize(data) > maxBytes) {
            throw new OptimaPortalException(OptimaPortalException.FILE_TOO_LARGE);
        }
        if (!hasSignature(data, SIGNATURE_BY_MIME.get(mimeType))) {
            throw new OptimaPortalException(OptimaPortalException.INVALID_FILE_TYPE);
        }
        Blob body;
        try {
            body = EncodingUtil.base64Decode(data);
        } catch (Exception e) {
            throw new OptimaPortalException(OptimaPortalException.INVALID_FILE_TYPE);
        }
        data = null;
        if (body.size() > maxBytes) {
            throw new OptimaPortalException(OptimaPortalException.FILE_TOO_LARGE);
        }

        String title = safeName.substringBeforeLast('.');
        ContentVersion version = new ContentVersion(
            Title = (String.isBlank(title) ? 'document' : title).left(255),
            PathOnClient = safeName,
            VersionData = body,
            FirstPublishLocationId = doc.Id
        );
        insert version;
        Id contentDocumentId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :version.Id].ContentDocumentId;

        doc.Status = ITEM_PENDING;
        doc.File_Name__c = safeName;
        doc.Content_Document_Id__c = contentDocumentId;
        doc.Uploaded_Date__c = Datetime.now();
        doc.Comments = null;
        update doc;

        if (form.Status__c == STATUS_REGISTERED) {
            update new Application_Form__c(Id = form.Id, Status__c = STATUS_IN_PROGRESS);
        }
        return toDocumentDto(doc, templatesByCode(form.Product_Code__c).get(doc.Document_Code__c));
    }

    /** Takes back an uploaded file (not once it is verified); the document goes back to "to upload". */
    public static OptimaPortalModels.DocumentDTO removeDocument(String token, String documentId) {
        Application_Form__c form = loadForm(OptimaTokenService.resolveFormId(token));
        if (isSubmitted(form)) {
            throw new OptimaPortalException(OptimaPortalException.ALREADY_SUBMITTED);
        }
        DocumentChecklistItem doc = findDocument(form.Id, documentId);
        if (doc.Status == ITEM_ACCEPTED) {
            throw new OptimaPortalException(OptimaPortalException.DOCUMENT_LOCKED);
        }
        Id contentDocumentId = doc.Content_Document_Id__c;
        doc.Status = ITEM_NEW;
        doc.File_Name__c = null;
        doc.Content_Document_Id__c = null;
        doc.Uploaded_Date__c = null;
        doc.Comments = null;
        update doc;
        if (contentDocumentId != null) {
            delete [SELECT Id FROM ContentDocument WHERE Id = :contentDocumentId];
        }
        return toDocumentDto(doc, templatesByCode(form.Product_Code__c).get(doc.Document_Code__c));
    }

    public static OptimaPortalModels.ApplicationDTO submitApplication(String token, Boolean declarationAccepted) {
        Application_Form__c form = loadForm(OptimaTokenService.resolveFormId(token));
        if (isSubmitted(form)) {
            throw new OptimaPortalException(OptimaPortalException.ALREADY_SUBMITTED);
        }
        if (declarationAccepted != true) {
            throw new OptimaPortalException(OptimaPortalException.DECLARATION_REQUIRED);
        }
        Applicant__c applicant = loadApplicant(form.Primary_Applicant__c);
        if (applicant == null || !isPersonalInfoComplete(applicant)) {
            throw new OptimaPortalException(OptimaPortalException.PERSONAL_INFO_INCOMPLETE);
        }
        if (form.Product_Type__c == TYPE_LOAN && (form.Requested_Amount__c == null || form.Term_Months__c == null)) {
            throw new OptimaPortalException(OptimaPortalException.REQUEST_INCOMPLETE);
        }
        for (DocumentChecklistItem doc : loadDocuments(form.Id)) {
            if (doc.IsRequired && !COMPLETED_ITEM_STATUSES.contains(doc.Status)) {
                throw new OptimaPortalException(OptimaPortalException.DOCUMENTS_MISSING);
            }
        }

        update new Application_Form__c(
            Id = form.Id,
            Status__c = STATUS_SUBMITTED,
            Submitted_Date__c = Datetime.now(),
            Declaration_Accepted__c = true,
            Current_Step__c = STEP_REVIEW
        );
        if (applicant.Personal_Info_Completed__c != true) {
            update new Applicant__c(Id = applicant.Id, Personal_Info_Completed__c = true);
        }

        String language = normalizeLanguage(form.Preferred_Language__c);
        OptimaEmailService.sendSubmissionConfirmation(
            applicant.Email__c,
            applicant.First_Name__c,
            form.Name,
            localizedName(findProduct(form.Product_Code__c, false), form.Product_Name__c, language),
            language
        );
        return buildApplicationDto(form.Id);
    }

    // ------------------------------------------------------------------ settings / shared helpers

    public static Optima_Portal_Setting__mdt getSettings() {
        if (settingsCache == null) {
            Optima_Portal_Setting__mdt record = Optima_Portal_Setting__mdt.getInstance('Default');
            settingsCache = record != null ? record : new Optima_Portal_Setting__mdt();
        }
        return settingsCache;
    }

    /** 'en' for anything English, otherwise Spanish ('es') — the portal's default language. */
    public static String normalizeLanguage(String value) {
        return value != null && value.trim().toLowerCase().startsWith(LANG_EN) ? LANG_EN : LANG_ES;
    }

    public static String normalizeEmail(String value) {
        String email = value == null ? '' : value.trim().toLowerCase();
        if (email.length() > 80 || !Pattern.matches(EMAIL_REGEX, email)) {
            throw new OptimaPortalException(OptimaPortalException.INVALID_EMAIL);
        }
        return email;
    }

    /** Any ID number: upper-cased, spaces collapsed; a 9-digit DUI is stored as 00000000-0. */
    public static String normalizeDui(String value) {
        String dui = value == null ? '' : value.trim().toUpperCase().replaceAll('\\s+', ' ');
        if (Pattern.matches('\\d{9}', dui)) {
            dui = dui.left(8) + '-' + dui.right(1);
        }
        if (!Pattern.matches(DUI_REGEX, dui)) {
            throw new OptimaPortalException(OptimaPortalException.INVALID_DUI);
        }
        return dui;
    }

    /**
     * Any phone number with 7-15 digits and an optional leading +. Salvadoran numbers (8 digits starting 2, 6 or 7,
     * with or without 503) are stored as +503 XXXX-XXXX; others are kept as entered.
     */
    public static String normalizePhone(String value) {
        String text = value == null ? '' : value.trim().replaceAll('\\s+', ' ');
        if (!Pattern.matches('\\+?[\\d\\s\\-.()]+', text)) {
            throw new OptimaPortalException(OptimaPortalException.INVALID_PHONE);
        }
        String digits = text.replaceAll('\\D', '');
        if (digits.length() < 7 || digits.length() > 15) {
            throw new OptimaPortalException(OptimaPortalException.INVALID_PHONE);
        }
        String local = digits;
        if (digits.length() == 11 && digits.startsWith('503')) {
            local = digits.substring(3);
        } else if (digits.length() == 13 && digits.startsWith('00503')) {
            local = digits.substring(5);
        }
        Boolean salvadoran = Pattern.matches(PHONE_REGEX, local) && (local == digits || !text.startsWith('+') || text.startsWith('+503'));
        if (salvadoran) {
            return '+503 ' + local.left(4) + '-' + local.right(4);
        }
        return text.left(25);
    }

    /** Accepts APP-001001, app-1001 or 1001 and returns the stored Name format (APP-001001). */
    @TestVisible
    private static String normalizeApplicationNumber(String value) {
        String candidate = value == null ? '' : value.replaceAll('\\s', '').toUpperCase();
        if (candidate.startsWith('APP-')) {
            candidate = candidate.substring(4);
        } else if (candidate.startsWith('APP')) {
            candidate = candidate.substring(3);
        }
        if (!Pattern.matches('\\d{1,12}', candidate)) {
            return null;
        }
        String digits = candidate.replaceFirst('^0+(?=\\d)', '');
        return 'APP-' + digits.leftPad(6, '0');
    }

    public static String maskEmail(String email) {
        String localPart = email.substringBefore('@');
        String visible = localPart.length() > 2 ? localPart.left(2) : localPart.left(1);
        return visible + '***@' + email.substringAfter('@');
    }

    @TestVisible
    private static Integer ageInYears(Date birthDate, Date asOf) {
        Integer age = asOf.year() - birthDate.year();
        if (asOf.month() < birthDate.month() || (asOf.month() == birthDate.month() && asOf.day() < birthDate.day())) {
            age--;
        }
        return age;
    }

    /** Trims, strips control characters and angle brackets, collapses whitespace, caps length; blank -> null. */
    @TestVisible
    private static String cleanText(String value, Integer maxLength) {
        if (value == null) {
            return null;
        }
        String cleaned = value.replaceAll('[\\p{Cntrl}<>]', ' ').normalizeSpace();
        return String.isBlank(cleaned) ? null : cleaned.left(maxLength);
    }

    @TestVisible
    private static List<String> splitLines(String value) {
        List<String> items = new List<String>();
        if (String.isBlank(value)) {
            return items;
        }
        for (String line : value.split('\\r\\n|\\r|\\n')) {
            if (String.isNotBlank(line)) {
                items.add(line.trim());
            }
        }
        return items;
    }

    // ------------------------------------------------------------------ private: registration

    private static Lead saveLead(RegistrationRequest request) {
        String email = request.email;
        List<Lead> existing = [
            SELECT Id
            FROM Lead
            WHERE Email = :email AND IsConverted = FALSE
            ORDER BY CreatedDate DESC
            LIMIT 1
        ];
        // Existing leads keep their Status, Owner and LeadSource; only contact details are refreshed.
        Lead lead = existing.isEmpty() ? new Lead(Email = email, LeadSource = 'Web') : existing[0];
        lead.FirstName = request.firstName.left(40);
        lead.LastName = request.lastName;
        lead.MobilePhone = request.mobile;
        lead.DUI_Number__c = request.dui;
        lead.Product_Interest__c = englishName(request.product).left(120);
        lead.Preferred_Language__c = request.language;
        if (lead.Id == null) {
            Database.insert(lead, leadDmlOptions());
        } else {
            Database.update(lead, leadDmlOptions());
        }
        return lead;
    }

    private static Database.DMLOptions leadDmlOptions() {
        Database.DMLOptions options = new Database.DMLOptions();
        options.optAllOrNone = true;
        options.DuplicateRuleHeader.allowSave = true;
        return options;
    }

    // Amount and term are optional at registration (the site asks for them in personal info) but must be valid when sent.
    private static void applyAmounts(RegistrationRequest request, Map<String, Object> payload) {
        Optima_Product__mdt product = request.product;
        if (product.Product_Type__c == TYPE_LOAN) {
            Decimal amount = toDecimal(payload.get('requestedAmount'), OptimaPortalException.AMOUNT_OUT_OF_RANGE);
            Decimal term = toDecimal(payload.get('termMonths'), OptimaPortalException.TERM_OUT_OF_RANGE);
            if (amount == null && term == null) {
                return;
            }
            if (amount == null || term == null) {
                throw new OptimaPortalException(OptimaPortalException.REQUEST_INCOMPLETE);
            }
            if (amount <= 0 || amount > MAX_CURRENCY || !isWithin(amount, product.Min_Amount__c, product.Max_Amount__c)) {
                throw new OptimaPortalException(OptimaPortalException.AMOUNT_OUT_OF_RANGE);
            }
            if (term <= 0 || term > 999 || term > term.intValue() || !isWithin(term, product.Min_Term_Months__c, product.Max_Term_Months__c)) {
                throw new OptimaPortalException(OptimaPortalException.TERM_OUT_OF_RANGE);
            }
            request.requestedAmount = amount.setScale(2);
            request.termMonths = term.intValue();
            request.loanPurpose = cleanMultiline(str(payload, 'loanPurpose'), 255);
        } else {
            Decimal deposit = toDecimal(payload.get('initialDeposit'), OptimaPortalException.AMOUNT_OUT_OF_RANGE);
            if (deposit != null) {
                if (deposit < 0 || deposit > MAX_CURRENCY || (product.Min_Amount__c != null && deposit < product.Min_Amount__c)) {
                    throw new OptimaPortalException(OptimaPortalException.AMOUNT_OUT_OF_RANGE);
                }
                request.initialDeposit = deposit.setScale(2);
            }
        }
    }

    /** Request details from the personal-info step, validated against the product's limits. */
    private static void applyRequest(Application_Form__c formUpdate, Map<String, Object> data, Optima_Product__mdt product) {
        Boolean sent = data.containsKey('requestedAmount') || data.containsKey('termMonths') || data.containsKey('initialDeposit');
        if (!sent || product == null) {
            return;
        }
        RegistrationRequest request = new RegistrationRequest();
        request.product = product;
        applyAmounts(request, data);
        if (product.Product_Type__c == TYPE_LOAN) {
            if (request.requestedAmount == null) {
                throw new OptimaPortalException(OptimaPortalException.REQUEST_INCOMPLETE);
            }
            formUpdate.Requested_Amount__c = request.requestedAmount;
            formUpdate.Term_Months__c = request.termMonths;
            formUpdate.Loan_Purpose__c = request.loanPurpose;
        } else {
            formUpdate.Initial_Deposit__c = request.initialDeposit;
        }
    }

    /**
     * After a product switch: adds the new product's documents and drops ones it no longer needs.
     * Uploaded files are kept when the new product needs the same document.
     */
    private static void syncChecklist(Id formId, Id applicantId, Optima_Product__mdt product) {
        Map<String, DocTemplate> wanted = new Map<String, DocTemplate>();
        for (DocTemplate t : templatesFor(product)) {
            wanted.put(t.code, t);
        }
        List<DocumentChecklistItem> updates = new List<DocumentChecklistItem>();
        List<DocumentChecklistItem> removals = new List<DocumentChecklistItem>();
        Set<Id> orphanFiles = new Set<Id>();
        Set<String> present = new Set<String>();
        for (DocumentChecklistItem item : loadDocuments(formId)) {
            DocTemplate t = wanted.get(item.Document_Code__c);
            if (t == null) {
                removals.add(item);
                if (item.Content_Document_Id__c != null) {
                    orphanFiles.add(item.Content_Document_Id__c);
                }
            } else {
                present.add(item.Document_Code__c);
                updates.add(new DocumentChecklistItem(Id = item.Id, Product_Document__c = t.productDocumentId,
                    IsRequired = t.required == true, Sort_Order__c = t.sortOrder));
            }
        }
        List<DocumentChecklistItem> additions = new List<DocumentChecklistItem>();
        for (DocumentChecklistItem item : buildDocumentChecklist(formId, applicantId, product)) {
            if (!present.contains(item.Document_Code__c)) {
                additions.add(item);
            }
        }
        delete removals;
        update updates;
        insert additions;
        if (!orphanFiles.isEmpty()) {
            delete [SELECT Id FROM ContentDocument WHERE Id IN :orphanFiles];
        }
    }

    /** Document requirement for a product: from Product Documents, or the original metadata as a fallback. */
    public class DocTemplate {
        public String code;
        public String nameEn;
        public String nameEs;
        public String helpEn;
        public String helpEs;
        public Boolean required;
        public Decimal sortOrder;
        public Id productDocumentId;
    }

    private static List<DocumentChecklistItem> buildDocumentChecklist(Id formId, Id applicantId, Optima_Product__mdt product) {
        List<DocumentChecklistItem> items = new List<DocumentChecklistItem>();
        List<DocTemplate> templates = templatesFor(product);
        // Document type = Document Category whose API name is the document code.
        Set<String> codes = new Set<String>();
        for (DocTemplate t : templates) {
            codes.add(t.code);
        }
        Map<String, Id> categoryByCode = new Map<String, Id>();
        for (DocumentCategory category : [SELECT Id, DeveloperName FROM DocumentCategory WHERE DeveloperName IN :codes]) {
            categoryByCode.put(category.DeveloperName, category.Id);
        }
        for (DocTemplate t : templates) {
            items.add(
                new DocumentChecklistItem(
                    ParentRecordId = formId,
                    Applicant__c = applicantId,
                    Product_Document__c = t.productDocumentId,
                    DocumentCategoryId = categoryByCode.get(t.code),
                    Name = firstNonBlank(t.nameEn, t.code).left(80),
                    Document_Code__c = t.code,
                    IsRequired = t.required == true,
                    Sort_Order__c = t.sortOrder,
                    Instruction = t.helpEn,
                    Status = ITEM_NEW
                )
            );
        }
        return items;
    }

    /** Active document requirements for a product, in display order. */
    private static List<DocTemplate> templatesFor(Optima_Product__mdt product) {
        List<DocTemplate> templates = new List<DocTemplate>();
        if (product == null) {
            return templates;
        }
        for (Product_Document__c pd : [
            SELECT Id, Document_Code__c, Name, Name_EN__c, Name_ES__c, Help_EN__c, Help_ES__c, Required__c, Sort_Order__c
            FROM Product_Document__c
            WHERE Product__r.ProductCode = :product.DeveloperName AND Active__c = TRUE
            ORDER BY Sort_Order__c ASC NULLS LAST, Name ASC
        ]) {
            DocTemplate t = new DocTemplate();
            t.code = pd.Document_Code__c;
            t.nameEn = firstNonBlank(pd.Name_EN__c, pd.Name);
            t.nameEs = firstNonBlank(pd.Name_ES__c, t.nameEn);
            t.helpEn = pd.Help_EN__c;
            t.helpEs = pd.Help_ES__c;
            t.required = pd.Required__c;
            t.sortOrder = pd.Sort_Order__c;
            t.productDocumentId = pd.Id;
            templates.add(t);
        }
        if (!templates.isEmpty()) {
            return templates;
        }
        // Fallback: the original metadata rules (type or product code match).
        for (Optima_Document_Requirement__mdt requirement : allRequirements()) {
            Boolean typeMatches =
                requirement.Product_Type__c == REQUIREMENT_ALL ||
                requirement.Product_Type__c == product.Product_Type__c;
            Boolean codeMatches =
                String.isBlank(requirement.Product_Code__c) || requirement.Product_Code__c == product.DeveloperName;
            if (!requirement.Active__c || !typeMatches || !codeMatches) {
                continue;
            }
            DocTemplate t = new DocTemplate();
            t.code = requirement.DeveloperName;
            t.nameEn = firstNonBlank(requirement.Name_EN__c, requirement.DeveloperName);
            t.nameEs = firstNonBlank(requirement.Name_ES__c, t.nameEn);
            t.helpEn = requirement.Help_EN__c;
            t.helpEs = requirement.Help_ES__c;
            t.required = requirement.Required__c;
            t.sortOrder = requirement.Sort_Order__c;
            templates.add(t);
        }
        return templates;
    }

    private static Map<String, DocTemplate> templatesByCode(String productCode) {
        Map<String, DocTemplate> byCode = new Map<String, DocTemplate>();
        for (DocTemplate t : templatesFor(findProduct(productCode, false))) {
            byCode.put(t.code, t);
        }
        return byCode;
    }

    private static void checkAge(Date birthDate, Optima_Product__mdt product) {
        if (product != null && product.Min_Age__c != null && ageInYears(birthDate, Date.today()) < product.Min_Age__c) {
            throw new OptimaPortalException(OptimaPortalException.UNDERAGE);
        }
    }

    /** yyyy-MM-dd (an ISO datetime is truncated); impossible or future dates are rejected. */
    private static Date parseDate(String value) {
        String candidate = value == null ? '' : value.trim().left(10);
        if (!Pattern.matches('\\d{4}-\\d{2}-\\d{2}', candidate)) {
            throw new OptimaPortalException(OptimaPortalException.REQUIRED_FIELDS);
        }
        Integer year = Integer.valueOf(candidate.left(4));
        Integer month = Integer.valueOf(candidate.mid(5, 2));
        Integer day = Integer.valueOf(candidate.right(2));
        if (year < 1900 || month < 1 || month > 12 || day < 1 || day > Date.daysInMonth(year, month)) {
            throw new OptimaPortalException(OptimaPortalException.REQUIRED_FIELDS);
        }
        Date parsed = Date.newInstance(year, month, day);
        if (parsed > Date.today()) {
            throw new OptimaPortalException(OptimaPortalException.REQUIRED_FIELDS);
        }
        return parsed;
    }

    // ------------------------------------------------------------------ private: personal info

    /**
     * Applies an ApplicantDTO-shaped map. Identity fields (names, mobile, DUI, birth date) are only
     * replaced by non-blank values; optional fields present in the payload may be cleared.
     * Email is validated when sent but never changed: it is the identity behind the link.
     */
    private static void applyPersonalInfo(Applicant__c applicant, Map<String, Object> data, Optima_Product__mdt product) {
        String firstName = cleanText(str(data, 'firstName'), 80);
        if (firstName != null) {
            applicant.First_Name__c = firstName;
        }
        String lastName = cleanText(str(data, 'lastName'), 80);
        if (lastName != null) {
            applicant.Last_Name__c = lastName;
        }
        String email = str(data, 'email');
        if (String.isNotBlank(email)) {
            normalizeEmail(email);
        }
        String mobile = str(data, 'mobilePhone');
        if (String.isNotBlank(mobile)) {
            applicant.Mobile_Phone__c = normalizePhone(mobile);
        }
        String dui = str(data, 'dui');
        if (String.isNotBlank(dui)) {
            applicant.DUI_Number__c = normalizeDui(dui);
        }
        String birthDate = str(data, 'dateOfBirth');
        if (String.isNotBlank(birthDate)) {
            applicant.Date_of_Birth__c = parseDate(birthDate);
            checkAge(applicant.Date_of_Birth__c, product);
        }

        if (data.containsKey('nit')) {
            applicant.NIT_Number__c = cleanText(str(data, 'nit'), 17);
        }
        if (data.containsKey('gender')) {
            applicant.Gender__c = picklistValue(Applicant__c.Gender__c, str(data, 'gender'));
        }
        if (data.containsKey('maritalStatus')) {
            applicant.Marital_Status__c = picklistValue(Applicant__c.Marital_Status__c, str(data, 'maritalStatus'));
        }
        if (data.containsKey('nationality')) {
            applicant.Nationality__c = cleanText(str(data, 'nationality'), 80);
        }
        if (data.containsKey('addressLine')) {
            applicant.Address_Line__c = cleanText(str(data, 'addressLine'), 255);
        }
        if (data.containsKey('department')) {
            applicant.Department__c = picklistValue(Applicant__c.Department__c, str(data, 'department'));
        }
        if (data.containsKey('municipality')) {
            applicant.Municipality__c = cleanText(str(data, 'municipality'), 80);
        }
        if (data.containsKey('occupation')) {
            applicant.Occupation__c = cleanText(str(data, 'occupation'), 100);
        }
        if (data.containsKey('employmentType')) {
            applicant.Employment_Type__c = picklistValue(Applicant__c.Employment_Type__c, str(data, 'employmentType'));
        }
        if (data.containsKey('employerName')) {
            applicant.Employer_Business_Name__c = cleanText(str(data, 'employerName'), 120);
        }
        if (data.containsKey('monthlyIncome')) {
            Decimal income = toDecimal(data.get('monthlyIncome'), null);
            applicant.Monthly_Income__c = income == null || income < 0 || income > MAX_CURRENCY ? null : income.setScale(2);
        }
        if (data.containsKey('yearsInBusiness')) {
            Decimal years = toDecimal(data.get('yearsInBusiness'), null);
            applicant.Years_In_Business__c = years == null || years < 0 || years > 999 ? null : years.intValue();
        }
        applicant.Name = fullName(applicant.First_Name__c, applicant.Last_Name__c);
    }

    private static Boolean isPersonalInfoComplete(Applicant__c applicant) {
        return String.isNotBlank(applicant.First_Name__c) &&
            String.isNotBlank(applicant.Last_Name__c) &&
            String.isNotBlank(applicant.DUI_Number__c) &&
            applicant.Date_of_Birth__c != null &&
            String.isNotBlank(applicant.Gender__c) &&
            String.isNotBlank(applicant.Marital_Status__c) &&
            String.isNotBlank(applicant.Nationality__c) &&
            String.isNotBlank(applicant.Address_Line__c) &&
            String.isNotBlank(applicant.Department__c) &&
            String.isNotBlank(applicant.Municipality__c) &&
            String.isNotBlank(applicant.Employment_Type__c) &&
            applicant.Monthly_Income__c != null;
    }

    /** Matches an incoming value against active picklist values or labels; unknown values become null. */
    private static String picklistValue(Schema.SObjectField field, String value) {
        String candidate = value == null ? '' : value.trim();
        if (String.isBlank(candidate)) {
            return null;
        }
        for (Schema.PicklistEntry entry : field.getDescribe().getPicklistValues()) {
            if (entry.isActive() && (entry.getValue().equalsIgnoreCase(candidate) || entry.getLabel().equalsIgnoreCase(candidate))) {
                return entry.getValue();
            }
        }
        return null;
    }

    // ------------------------------------------------------------------ private: uploads

    private static DocumentChecklistItem findDocument(Id formId, String documentId) {
        Id docId = toId(documentId);
        if (docId == null || docId.getSobjectType() != DocumentChecklistItem.SObjectType) {
            throw new OptimaPortalException(OptimaPortalException.INVALID_LINK);
        }
        List<DocumentChecklistItem> docs = [
            SELECT Id, Name, Document_Code__c, IsRequired, Status, Sort_Order__c, File_Name__c, Uploaded_Date__c
            FROM DocumentChecklistItem
            WHERE Id = :docId AND ParentRecordId = :formId
            LIMIT 1
        ];
        if (docs.isEmpty()) {
            throw new OptimaPortalException(OptimaPortalException.INVALID_LINK);
        }
        return docs[0];
    }

    /** Strips any client path and characters unsafe in file names; null when nothing usable is left. */
    private static String sanitizeFileName(String value) {
        if (String.isBlank(value)) {
            return null;
        }
        String name = value.replace('\\', '/');
        if (name.contains('/')) {
            name = name.substringAfterLast('/');
        }
        name = name.replaceAll('[\\p{Cntrl}<>:"|?*]', '').trim();
        return String.isBlank(name) ? null : name.right(255);
    }

    private static Long estimateDecodedSize(String base64) {
        Long length = base64.length();
        Integer padding = base64.endsWith('==') ? 2 : (base64.endsWith('=') ? 1 : 0);
        return (length * 3) / 4 - padding;
    }

    /** Checks the file's magic bytes by decoding only the first 16 base64 characters. */
    private static Boolean hasSignature(String base64, String signatureHex) {
        String head = base64.left(16);
        if (Math.mod(head.length(), 4) != 0) {
            return false;
        }
        try {
            return EncodingUtil.convertToHex(EncodingUtil.base64Decode(head)).toLowerCase().startsWith(signatureHex);
        } catch (Exception e) {
            return false;
        }
    }

    private static Long maxFileBytes() {
        Decimal megabytes = getSettings().Max_File_Size_MB__c;
        if (megabytes == null || megabytes <= 0) {
            megabytes = DEFAULT_MAX_FILE_MB;
        }
        return (megabytes * 1024 * 1024).longValue();
    }

    // ------------------------------------------------------------------ private: queries

    /**
     * Website catalogue from Product records marked Display on Portal, mapped into the
     * Optima_Product__mdt shape the rest of the portal uses. Falls back to the original metadata
     * catalogue when no portal products exist (e.g. tests that do not create products).
     */
    private static List<Optima_Product__mdt> allProducts() {
        if (productCache == null) {
            productCache = new List<Optima_Product__mdt>();
            productRecordByCode = new Map<String, Product2>();
            for (Product2 p : [
                SELECT Id, ProductCode, Name, IsActive, Name_ES__c, Tagline__c, Tagline_ES__c, Description,
                    Description_ES__c, Benefits__c, Benefits_ES__c, Requirements__c, Requirements_ES__c,
                    Min_Amount__c, Max_Amount__c, Min_Term_Months__c, Max_Term_Months__c, Min_Age__c,
                    Portal_Image_Path__c, Portal_Sort_Order__c, Portal_Product_Type__c
                FROM Product2
                WHERE Display_on_Portal__c = TRUE AND ProductCode != NULL
                ORDER BY Portal_Sort_Order__c ASC NULLS LAST, Name ASC
            ]) {
                productRecordByCode.put(p.ProductCode.toLowerCase(), p);
            }
            // Category and rate come from the FSC product catalogue (ProductCategory, ProductListRate).
            Map<Id, Product2> byId = new Map<Id, Product2>(productRecordByCode.values());
            OptimaProductCatalog.load(byId.keySet());
            for (Product2 p : productRecordByCode.values()) {
                productCache.add(toCatalogEntry(p));
            }
            sortCatalog(productCache);
            if (!productCache.isEmpty()) {
                return productCache;
            }
            // SOQL (not getAll) so the long text fields are not truncated to 255 characters.
            productCache = [
                SELECT
                    DeveloperName,
                    Product_Type__c,
                    Category__c,
                    Name_EN__c,
                    Name_ES__c,
                    Tagline_EN__c,
                    Tagline_ES__c,
                    Description_EN__c,
                    Description_ES__c,
                    Features_EN__c,
                    Features_ES__c,
                    Requirements_EN__c,
                    Requirements_ES__c,
                    Min_Amount__c,
                    Max_Amount__c,
                    Min_Term_Months__c,
                    Max_Term_Months__c,
                    Min_Age__c,
                    Image_Path__c,
                    Sort_Order__c,
                    Active__c
                FROM Optima_Product__mdt
                ORDER BY Sort_Order__c
            ];
        }
        return productCache;
    }

    /** Keeps the website order (Portal Sort Order, then name) after building entries from a map. */
    private static void sortCatalog(List<Optima_Product__mdt> entries) {
        List<String> keys = new List<String>();
        Map<String, Optima_Product__mdt> byKey = new Map<String, Optima_Product__mdt>();
        for (Optima_Product__mdt e : entries) {
            String key = String.valueOf(e.Sort_Order__c == null ? 99999 : e.Sort_Order__c.intValue()).leftPad(6, '0')
                + '|' + (e.Name_EN__c == null ? '' : e.Name_EN__c) + '|' + e.DeveloperName;
            keys.add(key);
            byKey.put(key, e);
        }
        keys.sort();
        entries.clear();
        for (String key : keys) {
            entries.add(byKey.get(key));
        }
    }

    /** Maps a Product record into the catalogue shape used across the portal. */
    private static Optima_Product__mdt toCatalogEntry(Product2 p) {
        Map<String, Object> fields = new Map<String, Object>{
            'DeveloperName' => p.ProductCode,
            'MasterLabel' => p.Name,
            'Active__c' => p.IsActive,
            'Product_Type__c' => p.Portal_Product_Type__c,
            'Category__c' => OptimaProductCatalog.category(p.Id),
            'Name_EN__c' => p.Name,
            'Name_ES__c' => p.Name_ES__c,
            'Tagline_EN__c' => p.Tagline__c,
            'Tagline_ES__c' => p.Tagline_ES__c,
            'Description_EN__c' => p.Description,
            'Description_ES__c' => p.Description_ES__c,
            'Features_EN__c' => p.Benefits__c,
            'Features_ES__c' => p.Benefits_ES__c,
            'Requirements_EN__c' => p.Requirements__c,
            'Requirements_ES__c' => p.Requirements_ES__c,
            'Min_Amount__c' => p.Min_Amount__c,
            'Max_Amount__c' => p.Max_Amount__c,
            'Min_Term_Months__c' => p.Min_Term_Months__c,
            'Max_Term_Months__c' => p.Max_Term_Months__c,
            'Min_Age__c' => p.Min_Age__c,
            'Image_Path__c' => p.Portal_Image_Path__c,
            'Sort_Order__c' => p.Portal_Sort_Order__c
        };
        return (Optima_Product__mdt) JSON.deserialize(JSON.serialize(fields), Optima_Product__mdt.class);
    }

    /** The Product record behind a catalogue code, or null when the catalogue comes from metadata. */
    private static Product2 productRecord(String productCode) {
        allProducts();
        return String.isBlank(productCode) || productRecordByCode == null
            ? null
            : productRecordByCode.get(productCode.trim().toLowerCase());
    }

    private static Optima_Product__mdt findProduct(String productCode, Boolean activeOnly) {
        if (String.isBlank(productCode)) {
            return null;
        }
        for (Optima_Product__mdt product : allProducts()) {
            if (product.DeveloperName.equalsIgnoreCase(productCode.trim())) {
                return activeOnly && !product.Active__c ? null : product;
            }
        }
        return null;
    }

    private static List<Optima_Document_Requirement__mdt> allRequirements() {
        if (requirementCache == null) {
            requirementCache = [
                SELECT
                    DeveloperName,
                    Product_Type__c,
                    Product_Code__c,
                    Name_EN__c,
                    Name_ES__c,
                    Help_EN__c,
                    Help_ES__c,
                    Required__c,
                    Sort_Order__c,
                    Active__c
                FROM Optima_Document_Requirement__mdt
                ORDER BY Sort_Order__c
            ];
        }
        return requirementCache;
    }

    private static Application_Form__c loadForm(Id formId) {
        return [
            SELECT
                Id,
                Name,
                Primary_Applicant__c,
                Product_Code__c,
                Product_Name__c,
                Product_Type__c,
                Requested_Amount__c,
                Term_Months__c,
                Loan_Purpose__c,
                Initial_Deposit__c,
                Status__c,
                Current_Step__c,
                Preferred_Language__c,
                Submitted_Date__c
            FROM Application_Form__c
            WHERE Id = :formId
            LIMIT 1
        ];
    }

    private static Applicant__c loadApplicant(Id applicantId) {
        if (applicantId == null) {
            return null;
        }
        List<Applicant__c> applicants = [
            SELECT
                Id,
                Name,
                First_Name__c,
                Last_Name__c,
                Email__c,
                Mobile_Phone__c,
                DUI_Number__c,
                NIT_Number__c,
                Date_of_Birth__c,
                Gender__c,
                Marital_Status__c,
                Nationality__c,
                Address_Line__c,
                Department__c,
                Municipality__c,
                Occupation__c,
                Employment_Type__c,
                Employer_Business_Name__c,
                Monthly_Income__c,
                Years_In_Business__c,
                Personal_Info_Completed__c
            FROM Applicant__c
            WHERE Id = :applicantId
            LIMIT 1
        ];
        return applicants.isEmpty() ? null : applicants[0];
    }

    private static List<DocumentChecklistItem> loadDocuments(Id formId) {
        return [
            SELECT Id, Name, Document_Code__c, IsRequired, Status, Sort_Order__c, File_Name__c, Uploaded_Date__c
            FROM DocumentChecklistItem
            WHERE ParentRecordId = :formId
            ORDER BY Sort_Order__c ASC NULLS LAST, Name ASC
        ];
    }

    // ------------------------------------------------------------------ private: DTO mapping

    private static OptimaPortalModels.ApplicationDTO buildApplicationDto(Id formId) {
        Application_Form__c form = loadForm(formId);
        Optima_Product__mdt product = findProduct(form.Product_Code__c, false);
        Applicant__c applicant = loadApplicant(form.Primary_Applicant__c);
        Map<String, DocTemplate> templates = templatesByCode(form.Product_Code__c);

        OptimaPortalModels.ApplicationDTO dto = new OptimaPortalModels.ApplicationDTO();
        dto.applicationNumber = form.Name;
        dto.status = form.Status__c;
        dto.isSubmitted = isSubmitted(form);
        dto.currentStep = form.Current_Step__c;
        dto.language = normalizeLanguage(form.Preferred_Language__c);
        dto.product = product != null ? toProductDto(product) : fallbackProductDto(form);
        dto.requestedAmount = form.Requested_Amount__c;
        dto.termMonths = toInteger(form.Term_Months__c);
        dto.loanPurpose = form.Loan_Purpose__c;
        dto.initialDeposit = form.Initial_Deposit__c;
        dto.applicant = applicant == null ? null : toApplicantDto(applicant);
        dto.documents = new List<OptimaPortalModels.DocumentDTO>();
        for (DocumentChecklistItem doc : loadDocuments(form.Id)) {
            dto.documents.add(toDocumentDto(doc, templates.get(doc.Document_Code__c)));
        }
        dto.submittedDate = toIso(form.Submitted_Date__c);
        return dto;
    }

    private static OptimaPortalModels.ProductDTO toProductDto(Optima_Product__mdt product) {
        OptimaPortalModels.ProductDTO dto = new OptimaPortalModels.ProductDTO();
        dto.code = product.DeveloperName;
        dto.productType = product.Product_Type__c;
        dto.category = product.Category__c;
        dto.nameEn = product.Name_EN__c;
        dto.nameEs = product.Name_ES__c;
        dto.taglineEn = product.Tagline_EN__c;
        dto.taglineEs = product.Tagline_ES__c;
        dto.descriptionEn = product.Description_EN__c;
        dto.descriptionEs = product.Description_ES__c;
        dto.featuresEn = splitLines(product.Features_EN__c);
        dto.featuresEs = splitLines(product.Features_ES__c);
        dto.requirementsEn = splitLines(product.Requirements_EN__c);
        dto.requirementsEs = splitLines(product.Requirements_ES__c);
        dto.minAmount = product.Min_Amount__c;
        dto.maxAmount = product.Max_Amount__c;
        dto.minTerm = toInteger(product.Min_Term_Months__c);
        dto.maxTerm = toInteger(product.Max_Term_Months__c);
        dto.minAge = toInteger(product.Min_Age__c);
        dto.imagePath = product.Image_Path__c;
        dto.sortOrder = toInteger(product.Sort_Order__c);
        dto.interestRate = OptimaProductCatalog.rate(productRecord(product.DeveloperName)?.Id);
        return dto;
    }

    /** Used when the form's product is no longer in the catalogue. */
    private static OptimaPortalModels.ProductDTO fallbackProductDto(Application_Form__c form) {
        OptimaPortalModels.ProductDTO dto = new OptimaPortalModels.ProductDTO();
        dto.code = form.Product_Code__c;
        dto.productType = form.Product_Type__c;
        dto.nameEn = form.Product_Name__c;
        dto.nameEs = form.Product_Name__c;
        dto.featuresEn = new List<String>();
        dto.featuresEs = new List<String>();
        dto.requirementsEn = new List<String>();
        dto.requirementsEs = new List<String>();
        return dto;
    }

    private static OptimaPortalModels.ApplicantDTO toApplicantDto(Applicant__c applicant) {
        OptimaPortalModels.ApplicantDTO dto = new OptimaPortalModels.ApplicantDTO();
        dto.firstName = applicant.First_Name__c;
        dto.lastName = applicant.Last_Name__c;
        dto.email = applicant.Email__c;
        dto.mobilePhone = applicant.Mobile_Phone__c;
        dto.dui = applicant.DUI_Number__c;
        dto.nit = applicant.NIT_Number__c;
        dto.dateOfBirth = applicant.Date_of_Birth__c == null ? null : String.valueOf(applicant.Date_of_Birth__c);
        dto.gender = applicant.Gender__c;
        dto.maritalStatus = applicant.Marital_Status__c;
        dto.nationality = applicant.Nationality__c;
        dto.addressLine = applicant.Address_Line__c;
        dto.department = applicant.Department__c;
        dto.municipality = applicant.Municipality__c;
        dto.occupation = applicant.Occupation__c;
        dto.employmentType = applicant.Employment_Type__c;
        dto.employerName = applicant.Employer_Business_Name__c;
        dto.monthlyIncome = applicant.Monthly_Income__c;
        dto.yearsInBusiness = toInteger(applicant.Years_In_Business__c);
        dto.personalInfoCompleted = applicant.Personal_Info_Completed__c == true;
        return dto;
    }

    private static OptimaPortalModels.DocumentDTO toDocumentDto(DocumentChecklistItem doc, DocTemplate template) {
        OptimaPortalModels.DocumentDTO dto = new OptimaPortalModels.DocumentDTO();
        dto.id = doc.Id;
        dto.code = doc.Document_Code__c;
        dto.nameEn = template != null && String.isNotBlank(template.nameEn) ? template.nameEn : doc.Name;
        dto.nameEs = template != null && String.isNotBlank(template.nameEs) ? template.nameEs : dto.nameEn;
        dto.helpEn = template?.helpEn;
        dto.helpEs = template?.helpEs;
        dto.required = doc.IsRequired == true;
        dto.status = PORTAL_STATUS_BY_ITEM_STATUS.containsKey(doc.Status) ? PORTAL_STATUS_BY_ITEM_STATUS.get(doc.Status) : doc.Status;
        dto.fileName = doc.File_Name__c;
        dto.uploadedDate = toIso(doc.Uploaded_Date__c);
        dto.sortOrder = toInteger(doc.Sort_Order__c);
        return dto;
    }

    // ------------------------------------------------------------------ private: primitives

    private static Boolean isSubmitted(Application_Form__c form) {
        return SUBMITTED_STATUSES.contains(form.Status__c);
    }

    private static Boolean isWithin(Decimal value, Decimal minValue, Decimal maxValue) {
        return (minValue == null || value >= minValue) && (maxValue == null || value <= maxValue);
    }

    private static String englishName(Optima_Product__mdt product) {
        return firstNonBlank(product.Name_EN__c, product.DeveloperName);
    }

    private static String localizedName(Optima_Product__mdt product, String fallback, String language) {
        if (product == null) {
            return fallback;
        }
        String localized = language == LANG_EN ? product.Name_EN__c : product.Name_ES__c;
        return firstNonBlank(localized, firstNonBlank(fallback, englishName(product)));
    }

    private static String fullName(String firstName, String lastName) {
        return (firstNonBlank(firstName, '') + ' ' + firstNonBlank(lastName, '')).trim().left(80);
    }

    private static String firstNonBlank(String value, String fallback) {
        return String.isNotBlank(value) ? value : fallback;
    }

    /** Like cleanText but keeps line breaks (for text areas). */
    private static String cleanMultiline(String value, Integer maxLength) {
        if (value == null) {
            return null;
        }
        String cleaned = value.replaceAll('[<>]', '').replaceAll('[\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F\\x7F]', '').trim();
        return String.isBlank(cleaned) ? null : cleaned.left(maxLength);
    }

    private static Map<String, Object> parseJson(String rawJson) {
        if (String.isBlank(rawJson)) {
            throw new OptimaPortalException(OptimaPortalException.REQUIRED_FIELDS);
        }
        Object parsed;
        try {
            parsed = JSON.deserializeUntyped(rawJson);
        } catch (Exception e) {
            throw new OptimaPortalException(OptimaPortalException.REQUIRED_FIELDS);
        }
        if (!(parsed instanceof Map<String, Object>)) {
            throw new OptimaPortalException(OptimaPortalException.REQUIRED_FIELDS);
        }
        return (Map<String, Object>) parsed;
    }

    private static String str(Map<String, Object> data, String key) {
        Object value = data.get(key);
        if (value == null) {
            return null;
        }
        return value instanceof String ? (String) value : String.valueOf(value);
    }

    private static Boolean toBoolean(Object value) {
        if (value instanceof Boolean) {
            return (Boolean) value;
        }
        return value instanceof String && ((String) value).trim().equalsIgnoreCase('true');
    }

    /** Parses JSON numbers or numeric strings; garbage throws errorCode (or yields null when errorCode is null). */
    private static Decimal toDecimal(Object value, String errorCode) {
        if (value == null) {
            return null;
        }
        String text = (value instanceof String ? (String) value : String.valueOf(value)).replaceAll('[\\s$]', '');
        if (String.isBlank(text)) {
            return null;
        }
        try {
            return Decimal.valueOf(text);
        } catch (Exception e) {
            if (errorCode == null) {
                return null;
            }
            throw new OptimaPortalException(errorCode);
        }
    }

    private static Integer toInteger(Decimal value) {
        return value == null ? null : value.intValue();
    }

    private static Id toId(String value) {
        String candidate = value == null ? '' : value.trim();
        if (!Pattern.matches('[a-zA-Z0-9]{15}|[a-zA-Z0-9]{18}', candidate)) {
            return null;
        }
        try {
            return Id.valueOf(candidate);
        } catch (Exception e) {
            return null;
        }
    }

    private static String toIso(Datetime value) {
        return value == null ? null : value.formatGmt('yyyy-MM-dd\'T\'HH:mm:ss.SSS\'Z\'');
    }
}