/**
 * Email one-time passcodes for registration, resume and existing customers. Each challenge is an
 * Optima_Email_Verification__c row found by the SHA-256 hash of a random key that only the
 * browser holds; the code itself is stored as SHA-256(key + ':' + code).
 *
 * Verify methods never throw after recording a failed attempt: an exception would roll the
 * attempt counter back and allow unlimited guessing. Failures are returned as OtpVerifyResult.
 */
public without sharing class OptimaOtpService {
    @TestVisible
    static String lastIssuedCode;

    public static final String CONTEXT_REGISTRATION = 'Registration';
    public static final String CONTEXT_RESUME = 'Resume';
    public static final String CONTEXT_EXISTING = 'Existing Customer';
    private static final String STATUS_PENDING = 'Pending';
    private static final String STATUS_VERIFIED = 'Verified';
    private static final String STATUS_EXPIRED = 'Expired';
    private static final String STATUS_LOCKED = 'Locked';

    private static final Integer DEFAULT_LENGTH = 6;
    private static final Integer DEFAULT_VALIDITY_MINUTES = 10;
    private static final Integer DEFAULT_MAX_ATTEMPTS = 5;
    private static final Integer DEFAULT_MAX_RESENDS = 3;
    private static final Integer DEFAULT_COOLDOWN_SECONDS = 30;

    // ------------------------------------------------------------------ registration

    /**
     * Validates the registration and emails a code; nothing but the verification row is written.
     * An email that already belongs to a customer is stopped before any code is sent (EXISTING_CUSTOMER):
     * the site then sends the customer to the Existing customer screen.
     */
    public static OptimaPortalModels.OtpChallenge startRegistration(String payloadJson) {
        OptimaPortalService.RegistrationRequest request = OptimaPortalService.validateRegistration(payloadJson);
        if (OptimaPortalService.isExistingCustomer(request.email)) {
            throw new OptimaPortalException(OptimaPortalException.EXISTING_CUSTOMER);
        }
        if (!isEnabled()) {
            OptimaPortalModels.OtpChallenge direct = new OptimaPortalModels.OtpChallenge();
            direct.otpRequired = false;
            direct.registration = OptimaPortalService.register(request).result;
            direct.maskedEmail = direct.registration.maskedEmail;
            direct.linkEmailed = direct.registration.emailSent;
            return direct;
        }

        String key = generateKey();
        Optima_Email_Verification__c verification = new Optima_Email_Verification__c(
            Email__c = request.email,
            Context__c = CONTEXT_REGISTRATION,
            Language__c = request.language,
            Payload_JSON__c = request.toJson(),
            Verification_Key_Hash__c = OptimaTokenService.hashToken(key),
            Resend_Count__c = 0
        );
        String code = applyNewCode(verification, key);
        OptimaEmailService.prepareOtpEmail(verification, request.firstName, code, validityMinutes(), request.language, CONTEXT_REGISTRATION);
        // The email alert needs the saved record; if the send fails, undo the save so nothing is left behind.
        Savepoint sp = Database.setSavepoint();
        insert verification;
        if (!OptimaEmailService.sendPreparedOtp(verification)) {
            Database.rollback(sp);
            throw new OptimaPortalException(OptimaPortalException.OTP_SEND_FAILED);
        }
        return buildChallenge(key, request.email, verification);
    }

    public static OptimaPortalModels.OtpVerifyResult verifyRegistration(String verificationKey, String code) {
        Optima_Email_Verification__c verification = findVerification(verificationKey, CONTEXT_REGISTRATION);
        OptimaPortalModels.OtpVerifyResult failure = checkCode(verification, verificationKey, code, false);
        if (failure != null) {
            return failure;
        }

        OptimaPortalService.RegistrationOutcome outcome = OptimaPortalService.register(
            OptimaPortalService.validateRegistration(verification.Payload_JSON__c)
        );
        update new Optima_Email_Verification__c(
            Id = verification.Id,
            Status__c = STATUS_VERIFIED,
            Verified_At__c = Datetime.now(),
            Application__c = outcome.formId,
            Payload_JSON__c = null,
            Email_Subject__c = null,
            Email_Html_Body__c = null,
            Email_Text_Body__c = null
        );

        OptimaPortalModels.OtpVerifyResult result = success();
        result.registration = outcome.result;
        result.accessToken = outcome.result.accessToken;
        result.applicationNumber = outcome.result.applicationNumber;
        result.language = outcome.result.language;
        return result;
    }

    // ------------------------------------------------------------------ resume

    /**
     * Always creates a challenge so the response never reveals whether the application exists;
     * the code is only emailed (and the form linked) when email + number match an open application.
     */
    public static OptimaPortalModels.OtpChallenge startResume(
        String email,
        String applicationNumber,
        String language,
        String siteUrl,
        String applicationPath
    ) {
        if (String.isBlank(email) || String.isBlank(applicationNumber)) {
            throw new OptimaPortalException(OptimaPortalException.REQUIRED_FIELDS);
        }
        String normalizedEmail = OptimaPortalService.normalizeEmail(email);
        if (!isEnabled()) {
            OptimaPortalService.requestResumeLink(normalizedEmail, applicationNumber, language, siteUrl, applicationPath);
            OptimaPortalModels.OtpChallenge direct = new OptimaPortalModels.OtpChallenge();
            direct.otpRequired = false;
            direct.linkEmailed = true;
            direct.maskedEmail = OptimaPortalService.maskEmail(normalizedEmail);
            return direct;
        }

        ApplicationForm form = OptimaPortalService.findResumableForm(normalizedEmail, applicationNumber);
        String lang = OptimaPortalService.normalizeLanguage(
            String.isBlank(language) && form != null ? form.Preferred_Language__c : language
        );
        String key = generateKey();
        Optima_Email_Verification__c verification = new Optima_Email_Verification__c(
            Email__c = normalizedEmail,
            Context__c = CONTEXT_RESUME,
            Language__c = lang,
            Application__c = form?.Id,
            Verification_Key_Hash__c = OptimaTokenService.hashToken(key),
            Resend_Count__c = 0
        );
        String code = applyNewCode(verification, key);
        if (form != null) {
            OptimaEmailService.prepareOtpEmail(verification, form.Primary_Applicant__r.FirstName, code, validityMinutes(), lang, CONTEXT_RESUME);
        }
        insert verification;

        if (form != null) {
            // Send failures are deliberately not surfaced: an error here would reveal a match.
            OptimaEmailService.sendPreparedOtp(verification);
        }
        return buildChallenge(key, normalizedEmail, verification);
    }

    public static OptimaPortalModels.OtpVerifyResult verifyResume(String verificationKey, String code) {
        Optima_Email_Verification__c verification = findVerification(verificationKey, CONTEXT_RESUME);
        Boolean noForm = verification != null && verification.Application__c == null;
        OptimaPortalModels.OtpVerifyResult failure = checkCode(verification, verificationKey, code, noForm);
        if (failure != null) {
            return failure;
        }

        ApplicationForm form = [
            SELECT Id, Name, Preferred_Language__c, Link_Sent_Count__c
            FROM ApplicationForm
            WHERE Id = :verification.Application__c
        ];
        ApplicationForm tokenUpdate = new ApplicationForm(Id = form.Id, Link_Sent_Count__c = form.Link_Sent_Count__c);
        String token = OptimaTokenService.applyNewToken(tokenUpdate);
        update tokenUpdate;
        update new Optima_Email_Verification__c(
            Id = verification.Id,
            Status__c = STATUS_VERIFIED,
            Verified_At__c = Datetime.now(),
            Email_Subject__c = null,
            Email_Html_Body__c = null,
            Email_Text_Body__c = null
        );

        OptimaPortalModels.OtpVerifyResult result = success();
        result.accessToken = token;
        result.applicationNumber = form.Name;
        result.language = OptimaPortalService.normalizeLanguage(form.Preferred_Language__c);
        return result;
    }

    // ------------------------------------------------------------------ existing customer

    /**
     * Existing customer applying again: email + ID number. Like resume, a challenge is always created so the
     * response never reveals a match; the code is only emailed (and the new application prepared) when both
     * belong to the same customer.
     */
    public static OptimaPortalModels.OtpChallenge startExistingCustomer(
        String email,
        String idNumber,
        String productCode,
        String language,
        String siteUrl,
        String applicationPath
    ) {
        if (String.isBlank(email) || String.isBlank(idNumber) || String.isBlank(productCode)) {
            throw new OptimaPortalException(OptimaPortalException.REQUIRED_FIELDS);
        }
        String normalizedEmail = OptimaPortalService.normalizeEmail(email);
        String normalizedDui = OptimaPortalService.normalizeDui(idNumber);
        // The product list is public, so checking it first reveals nothing about the customer.
        OptimaPortalService.getProduct(productCode);
        String lang = OptimaPortalService.normalizeLanguage(language);
        Account customer = OptimaPortalService.findCustomerByIdentity(normalizedEmail, normalizedDui);

        if (!isEnabled()) {
            if (customer == null) {
                throw new OptimaPortalException(OptimaPortalException.CUSTOMER_NOT_FOUND);
            }
            OptimaPortalModels.OtpChallenge direct = new OptimaPortalModels.OtpChallenge();
            direct.otpRequired = false;
            direct.registration = OptimaPortalService.registerExistingCustomer(
                customer.Id, productCode, lang, siteUrl, applicationPath
            ).result;
            direct.maskedEmail = direct.registration.maskedEmail;
            direct.linkEmailed = direct.registration.emailSent;
            return direct;
        }

        String key = generateKey();
        Optima_Email_Verification__c verification = new Optima_Email_Verification__c(
            Email__c = normalizedEmail,
            Context__c = CONTEXT_EXISTING,
            Language__c = lang,
            Verification_Key_Hash__c = OptimaTokenService.hashToken(key),
            Resend_Count__c = 0
        );
        String code = applyNewCode(verification, key);
        if (customer != null) {
            verification.Payload_JSON__c = JSON.serialize(
                new Map<String, Object>{
                    'accountId' => customer.Id,
                    'productCode' => productCode.trim(),
                    'firstName' => customer.FirstName,
                    'language' => lang,
                    'siteUrl' => siteUrl,
                    'applicationPath' => applicationPath
                }
            );
            OptimaEmailService.prepareOtpEmail(verification, customer.FirstName, code, validityMinutes(), lang, CONTEXT_EXISTING);
        }
        insert verification;

        if (customer != null) {
            // Send failures are deliberately not surfaced: an error here would reveal a match.
            OptimaEmailService.sendPreparedOtp(verification);
        }
        return buildChallenge(key, normalizedEmail, verification);
    }

    public static OptimaPortalModels.OtpVerifyResult verifyExistingCustomer(String verificationKey, String code) {
        Optima_Email_Verification__c verification = findVerification(verificationKey, CONTEXT_EXISTING);
        Boolean noCustomer = verification != null && String.isBlank(verification.Payload_JSON__c);
        OptimaPortalModels.OtpVerifyResult failure = checkCode(verification, verificationKey, code, noCustomer);
        if (failure != null) {
            return failure;
        }

        Map<String, Object> payload = (Map<String, Object>) JSON.deserializeUntyped(verification.Payload_JSON__c);
        OptimaPortalService.RegistrationOutcome outcome = OptimaPortalService.registerExistingCustomer(
            (Id) String.valueOf(payload.get('accountId')),
            (String) payload.get('productCode'),
            (String) payload.get('language'),
            (String) payload.get('siteUrl'),
            (String) payload.get('applicationPath')
        );
        update new Optima_Email_Verification__c(
            Id = verification.Id,
            Status__c = STATUS_VERIFIED,
            Verified_At__c = Datetime.now(),
            Application__c = outcome.formId,
            Payload_JSON__c = null,
            Email_Subject__c = null,
            Email_Html_Body__c = null,
            Email_Text_Body__c = null
        );

        OptimaPortalModels.OtpVerifyResult result = success();
        result.registration = outcome.result;
        result.accessToken = outcome.result.accessToken;
        result.applicationNumber = outcome.result.applicationNumber;
        result.language = outcome.result.language;
        return result;
    }

    // ------------------------------------------------------------------ resend

    public static OptimaPortalModels.OtpChallenge resendOtp(String verificationKey) {
        Optima_Email_Verification__c verification = findVerification(verificationKey, null);
        if (verification == null || verification.Status__c == STATUS_VERIFIED) {
            throw new OptimaPortalException(OptimaPortalException.CODE_EXPIRED);
        }
        Integer resendCount = toInt(verification.Resend_Count__c);
        if (resendCount >= maxResends()) {
            throw new OptimaPortalException(OptimaPortalException.RESEND_LIMIT);
        }
        if (verification.Last_Sent__c != null && verification.Last_Sent__c.addSeconds(cooldownSeconds()) > Datetime.now()) {
            throw new OptimaPortalException(OptimaPortalException.RESEND_TOO_SOON);
        }

        String key = verificationKey.trim().toLowerCase();
        String code = applyNewCode(verification, key);
        verification.Resend_Count__c = resendCount + 1;

        Boolean registration = verification.Context__c == CONTEXT_REGISTRATION;
        Boolean resumeMatch = verification.Context__c == CONTEXT_RESUME && verification.Application__c != null;
        // Existing customer: the payload is only stored when email + ID number matched a customer.
        Boolean existingMatch = verification.Context__c == CONTEXT_EXISTING && String.isNotBlank(verification.Payload_JSON__c);
        if (registration) {
            OptimaEmailService.prepareOtpEmail(verification, firstNameFromPayload(verification.Payload_JSON__c), code,
                validityMinutes(), verification.Language__c, CONTEXT_REGISTRATION);
        } else if (existingMatch) {
            OptimaEmailService.prepareOtpEmail(verification, firstNameFromPayload(verification.Payload_JSON__c), code,
                validityMinutes(), verification.Language__c, CONTEXT_EXISTING);
        } else if (resumeMatch) {
            ApplicationForm form = [
                SELECT Primary_Applicant__r.FirstName
                FROM ApplicationForm
                WHERE Id = :verification.Application__c
            ];
            OptimaEmailService.prepareOtpEmail(verification, form.Primary_Applicant__r.FirstName, code,
                validityMinutes(), verification.Language__c, CONTEXT_RESUME);
        }
        Savepoint sp = Database.setSavepoint();
        update verification;
        if (registration && !OptimaEmailService.sendPreparedOtp(verification)) {
            Database.rollback(sp);
            throw new OptimaPortalException(OptimaPortalException.OTP_SEND_FAILED);
        } else if (resumeMatch || existingMatch) {
            OptimaEmailService.sendPreparedOtp(verification);
        }
        return buildChallenge(key, verification.Email__c, verification);
    }

    // ------------------------------------------------------------------ settings

    public static Boolean isEnabled() {
        return OptimaPortalService.getSettings().OTP_Enabled__c != false;
    }

    public static Integer codeLength() {
        Decimal configured = OptimaPortalService.getSettings().OTP_Length__c;
        return configured == null || configured < 4 || configured > 9 ? DEFAULT_LENGTH : configured.intValue();
    }

    public static Integer validityMinutes() {
        return positiveSetting(OptimaPortalService.getSettings().OTP_Validity_Minutes__c, DEFAULT_VALIDITY_MINUTES, 1);
    }

    public static Integer maxAttempts() {
        return positiveSetting(OptimaPortalService.getSettings().OTP_Max_Attempts__c, DEFAULT_MAX_ATTEMPTS, 1);
    }

    public static Integer maxResends() {
        return positiveSetting(OptimaPortalService.getSettings().OTP_Max_Resends__c, DEFAULT_MAX_RESENDS, 0);
    }

    public static Integer cooldownSeconds() {
        return positiveSetting(
            OptimaPortalService.getSettings().OTP_Resend_Cooldown_Seconds__c,
            DEFAULT_COOLDOWN_SECONDS,
            0
        );
    }

    // ------------------------------------------------------------------ private

    /**
     * Returns null when the code is right, otherwise the failure to send back. Wrong codes are
     * counted (and lock the challenge at the limit) before returning; nothing here throws.
     */
    private static OptimaPortalModels.OtpVerifyResult checkCode(
        Optima_Email_Verification__c verification,
        String verificationKey,
        String code,
        Boolean forceMismatch
    ) {
        if (verification == null || verification.Status__c == STATUS_VERIFIED || verification.Status__c == STATUS_EXPIRED) {
            return failure(OptimaPortalException.CODE_EXPIRED, 0);
        }
        Integer limitCount = maxAttempts();
        Integer attempts = toInt(verification.Attempts__c);
        if (verification.Status__c == STATUS_LOCKED || attempts >= limitCount) {
            return failure(OptimaPortalException.TOO_MANY_ATTEMPTS, 0);
        }
        if (verification.Expires_At__c == null || verification.Expires_At__c < Datetime.now()) {
            update new Optima_Email_Verification__c(Id = verification.Id, Status__c = STATUS_EXPIRED);
            return failure(OptimaPortalException.CODE_EXPIRED, 0);
        }

        String candidate = code == null ? '' : code.replaceAll('\\s', '');
        String key = verificationKey.trim().toLowerCase();
        Boolean matches =
            !forceMismatch &&
            Pattern.matches('\\d{1,9}', candidate) &&
            codeHash(key, candidate).equals(verification.Code_Hash__c);
        if (matches) {
            return null;
        }

        attempts++;
        Boolean locked = attempts >= limitCount;
        update new Optima_Email_Verification__c(
            Id = verification.Id,
            Attempts__c = attempts,
            Status__c = locked ? STATUS_LOCKED : verification.Status__c
        );
        return failure(
            locked ? OptimaPortalException.TOO_MANY_ATTEMPTS : OptimaPortalException.INVALID_CODE,
            limitCount - attempts
        );
    }

    /** Sets a fresh code hash and expiry on the record (no DML) and returns the plaintext code. */
    private static String applyNewCode(Optima_Email_Verification__c verification, String key) {
        String code = generateCode(codeLength());
        Datetime issuedAt = Datetime.now();
        verification.Code_Hash__c = codeHash(key, code);
        verification.Expires_At__c = issuedAt.addMinutes(validityMinutes());
        verification.Last_Sent__c = issuedAt;
        verification.Attempts__c = 0;
        verification.Status__c = STATUS_PENDING;
        lastIssuedCode = code;
        return code;
    }

    private static Optima_Email_Verification__c findVerification(String verificationKey, String context) {
        String key = verificationKey == null ? '' : verificationKey.trim().toLowerCase();
        if (!Pattern.matches('[0-9a-f]{64}', key)) {
            return null;
        }
        String keyHash = OptimaTokenService.hashToken(key);
        List<Optima_Email_Verification__c> rows = [
            SELECT
                Id,
                Email__c,
                Context__c,
                Status__c,
                Code_Hash__c,
                Expires_At__c,
                Attempts__c,
                Resend_Count__c,
                Last_Sent__c,
                Application__c,
                Payload_JSON__c,
                Language__c
            FROM Optima_Email_Verification__c
            WHERE Verification_Key_Hash__c = :keyHash
            LIMIT 1
        ];
        if (rows.isEmpty() || (context != null && rows[0].Context__c != context)) {
            return null;
        }
        return rows[0];
    }

    private static OptimaPortalModels.OtpChallenge buildChallenge(
        String key,
        String email,
        Optima_Email_Verification__c verification
    ) {
        OptimaPortalModels.OtpChallenge challenge = new OptimaPortalModels.OtpChallenge();
        challenge.otpRequired = true;
        challenge.verificationKey = key;
        challenge.maskedEmail = OptimaPortalService.maskEmail(email);
        challenge.codeLength = codeLength();
        challenge.expiresInSeconds = validityMinutes() * 60;
        challenge.resendCooldownSeconds = cooldownSeconds();
        challenge.resendsRemaining = Math.max(0, maxResends() - toInt(verification.Resend_Count__c));
        challenge.linkEmailed = false;
        return challenge;
    }

    @TestVisible
    private static String generateCode(Integer length) {
        String code = '';
        for (Integer i = 0; i < length; i++) {
            code += String.valueOf(Math.abs(Math.mod(Crypto.getRandomInteger(), 10)));
        }
        return code;
    }

    private static String generateKey() {
        return EncodingUtil.convertToHex(Crypto.generateAesKey(256));
    }

    private static String codeHash(String key, String code) {
        return OptimaTokenService.hashToken(key + ':' + code);
    }

    private static String firstNameFromPayload(String payloadJson) {
        if (String.isBlank(payloadJson)) {
            return null;
        }
        try {
            Object firstName = ((Map<String, Object>) JSON.deserializeUntyped(payloadJson)).get('firstName');
            return firstName == null ? null : String.valueOf(firstName);
        } catch (Exception e) {
            return null;
        }
    }

    private static OptimaPortalModels.OtpVerifyResult success() {
        OptimaPortalModels.OtpVerifyResult result = new OptimaPortalModels.OtpVerifyResult();
        result.success = true;
        return result;
    }

    private static OptimaPortalModels.OtpVerifyResult failure(String errorCode, Integer attemptsRemaining) {
        OptimaPortalModels.OtpVerifyResult result = new OptimaPortalModels.OtpVerifyResult();
        result.success = false;
        result.errorCode = errorCode;
        result.attemptsRemaining = Math.max(0, attemptsRemaining);
        return result;
    }

    private static Integer positiveSetting(Decimal value, Integer fallback, Integer minimum) {
        return value == null || value < minimum ? fallback : value.intValue();
    }

    private static Integer toInt(Decimal value) {
        return value == null ? 0 : value.intValue();
    }
}