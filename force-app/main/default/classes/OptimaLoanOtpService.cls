/**
 * Email code check for Olivia's "My Loans": a customer proves who they are (email + DUI) before Olivia shows their
 * loans. Same rules and storage as OptimaOtpService (Optima_Email_Verification__c found by the SHA-256 hash of a
 * random key; the code stored as SHA-256(key + ':' + code); same length, validity, attempt and resend settings),
 * with context 'Loan Inquiry'. It only confirms the customer; nothing else is created. Once the code is verified,
 * the key itself is the chat's proof of identity for the loan actions (verifiedCustomer), for SESSION_MINUTES.
 *
 * Kept separate from OptimaOtpService because that class cannot be changed while the scheduled Slack digest job
 * depends on it.
 *
 * Like the existing-customer check, a challenge is always created so nobody can learn from the chat whether an email
 * and DUI belong to a customer; the code is only emailed on a match. Verify never throws after counting a failed
 * attempt (an exception would roll the counter back and allow unlimited guessing).
 */
public without sharing class OptimaLoanOtpService {

    public static final String CONTEXT = 'Loan Inquiry';
    /** How long a verified chat can see the customer's loans. */
    public static final Integer SESSION_MINUTES = 60;
    private static final String STATUS_PENDING = 'Pending';
    private static final String STATUS_VERIFIED = 'Verified';
    private static final String STATUS_EXPIRED = 'Expired';
    private static final String STATUS_LOCKED = 'Locked';

    // The website's default code-email intro (OptimaEmailService), replaced with the loan wording.
    private static final String DEFAULT_INTRO_EN = 'Use this code to verify your email and continue your Optima application:';
    private static final String DEFAULT_INTRO_ES = 'Usa este código para verificar tu correo y continuar con tu solicitud en Optima:';
    private static final String LOAN_INTRO_EN = 'Use this code to confirm it is you and check your loans with Olivia, the Optima virtual assistant:';
    private static final String LOAN_INTRO_ES = 'Usa este código para confirmar que eres tú y consultar tus créditos con Olivia, la asistente virtual de Optima:';

    @TestVisible
    static String lastIssuedCode;

    public class Challenge {
        public String verificationKey;
        public String maskedEmail;
        public Integer codeLength;
        public Integer expiresInMinutes;
    }

    public class Result {
        public Boolean success = false;
        public String errorCode;
        public Integer attemptsRemaining;
        public Id accountId;
        public String firstName;
    }

    public static Challenge start(String email, String idNumber, String language) {
        if (String.isBlank(email) || String.isBlank(idNumber)) {
            throw new OptimaPortalException(OptimaPortalException.REQUIRED_FIELDS);
        }
        String normalizedEmail = OptimaPortalService.normalizeEmail(email);
        String lang = OptimaPortalService.normalizeLanguage(language);
        Account customer = OptimaPortalService.findCustomerByIdentity(normalizedEmail, OptimaPortalService.normalizeDui(idNumber));

        String key = EncodingUtil.convertToHex(Crypto.generateAesKey(256));
        Optima_Email_Verification__c verification = new Optima_Email_Verification__c(
            Email__c = normalizedEmail,
            Context__c = CONTEXT,
            Language__c = lang,
            Verification_Key_Hash__c = OptimaTokenService.hashToken(key),
            Resend_Count__c = 0
        );
        String code = applyNewCode(verification, key);
        if (customer != null) {
            verification.Payload_JSON__c = JSON.serialize(new Map<String, Object>{ 'accountId' => customer.Id, 'firstName' => customer.FirstName });
            prepareEmail(verification, customer.FirstName, code);
        }
        insert verification;
        if (customer != null) {
            // Send failures are deliberately not surfaced: an error here would reveal a match.
            OptimaEmailService.sendPreparedOtp(verification);
        }
        return challenge(key, verification);
    }

    public static Result verify(String verificationKey, String code) {
        Result result = new Result();
        Optima_Email_Verification__c v = find(verificationKey);
        if (v == null || v.Status__c == STATUS_VERIFIED || v.Status__c == STATUS_EXPIRED) {
            result.errorCode = OptimaPortalException.CODE_EXPIRED;
            return result;
        }
        Integer limitCount = OptimaOtpService.maxAttempts();
        Integer attempts = toInt(v.Attempts__c);
        if (v.Status__c == STATUS_LOCKED || attempts >= limitCount) {
            result.errorCode = OptimaPortalException.TOO_MANY_ATTEMPTS;
            return result;
        }
        if (v.Expires_At__c == null || v.Expires_At__c < Datetime.now()) {
            update new Optima_Email_Verification__c(Id = v.Id, Status__c = STATUS_EXPIRED);
            result.errorCode = OptimaPortalException.CODE_EXPIRED;
            return result;
        }

        String candidate = code == null ? '' : code.replaceAll('\\s', '');
        Boolean matches = String.isNotBlank(v.Payload_JSON__c)
            && Pattern.matches('\\d{1,9}', candidate)
            && codeHash(normalizeKey(verificationKey), candidate).equals(v.Code_Hash__c);
        if (!matches) {
            attempts++;
            Boolean locked = attempts >= limitCount;
            update new Optima_Email_Verification__c(Id = v.Id, Attempts__c = attempts, Status__c = locked ? STATUS_LOCKED : v.Status__c);
            result.errorCode = locked ? OptimaPortalException.TOO_MANY_ATTEMPTS : OptimaPortalException.INVALID_CODE;
            result.attemptsRemaining = Math.max(0, limitCount - attempts);
            return result;
        }

        Map<String, Object> payload = (Map<String, Object>) JSON.deserializeUntyped(v.Payload_JSON__c);
        // The payload (customer Id) is kept: the verified key is what the loan actions accept for the next hour.
        update new Optima_Email_Verification__c(
            Id = v.Id,
            Status__c = STATUS_VERIFIED,
            Verified_At__c = Datetime.now(),
            Email_Subject__c = null,
            Email_Html_Body__c = null,
            Email_Text_Body__c = null
        );
        result.success = true;
        result.accountId = (Id) String.valueOf(payload.get('accountId'));
        result.firstName = (String) payload.get('firstName');
        return result;
    }

    public static Challenge resend(String verificationKey) {
        Optima_Email_Verification__c v = find(verificationKey);
        if (v == null || v.Status__c == STATUS_VERIFIED || v.Status__c == STATUS_EXPIRED || v.Status__c == STATUS_LOCKED) {
            throw new OptimaPortalException(OptimaPortalException.CODE_EXPIRED);
        }
        Integer resendCount = toInt(v.Resend_Count__c);
        if (resendCount >= OptimaOtpService.maxResends()) {
            throw new OptimaPortalException(OptimaPortalException.RESEND_LIMIT);
        }
        if (v.Last_Sent__c != null && v.Last_Sent__c.addSeconds(OptimaOtpService.cooldownSeconds()) > Datetime.now()) {
            throw new OptimaPortalException(OptimaPortalException.RESEND_TOO_SOON);
        }
        String key = normalizeKey(verificationKey);
        String code = applyNewCode(v, key);
        v.Resend_Count__c = resendCount + 1;
        Boolean match = String.isNotBlank(v.Payload_JSON__c);
        if (match) {
            Object firstName = ((Map<String, Object>) JSON.deserializeUntyped(v.Payload_JSON__c)).get('firstName');
            prepareEmail(v, firstName == null ? null : String.valueOf(firstName), code);
        }
        update v;
        if (match) {
            OptimaEmailService.sendPreparedOtp(v);
        }
        return challenge(key, v);
    }

    /**
     * The customer a verified key belongs to, or null. The key is a 256-bit secret that only this conversation got
     * (from Send Optima Loan Verification Code), and it works only after the emailed code was typed correctly and for
     * SESSION_MINUTES after that.
     */
    public static Id verifiedCustomer(String verificationKey) {
        Optima_Email_Verification__c v = find(verificationKey);
        if (v == null || v.Status__c != STATUS_VERIFIED || v.Verified_At__c == null
            || v.Verified_At__c.addMinutes(SESSION_MINUTES) < Datetime.now() || String.isBlank(v.Payload_JSON__c)) {
            return null;
        }
        Object accountId = ((Map<String, Object>) JSON.deserializeUntyped(v.Payload_JSON__c)).get('accountId');
        return accountId == null ? null : (Id) String.valueOf(accountId);
    }

    // ------------------------------------------------------------------ private

    /** The website's code email (branding, code box, expiry), with the loan wording as the intro. */
    private static void prepareEmail(Optima_Email_Verification__c v, String firstName, String code) {
        OptimaEmailService.prepareOtpEmail(v, firstName, code, OptimaOtpService.validityMinutes(), v.Language__c, CONTEXT);
        v.Email_Html_Body__c = loanIntro(v.Email_Html_Body__c);
        v.Email_Text_Body__c = loanIntro(v.Email_Text_Body__c);
    }

    @TestVisible
    private static String loanIntro(String body) {
        return body == null ? null : body.replace(DEFAULT_INTRO_EN, LOAN_INTRO_EN).replace(DEFAULT_INTRO_ES, LOAN_INTRO_ES);
    }

    private static String applyNewCode(Optima_Email_Verification__c v, String key) {
        String code = '';
        for (Integer i = 0; i < OptimaOtpService.codeLength(); i++) {
            code += String.valueOf(Math.abs(Math.mod(Crypto.getRandomInteger(), 10)));
        }
        Datetime issuedAt = Datetime.now();
        v.Code_Hash__c = codeHash(key, code);
        v.Expires_At__c = issuedAt.addMinutes(OptimaOtpService.validityMinutes());
        v.Last_Sent__c = issuedAt;
        v.Attempts__c = 0;
        v.Status__c = STATUS_PENDING;
        lastIssuedCode = code;
        return code;
    }

    private static Optima_Email_Verification__c find(String verificationKey) {
        String key = normalizeKey(verificationKey);
        if (!Pattern.matches('[0-9a-f]{64}', key)) {
            return null;
        }
        String keyHash = OptimaTokenService.hashToken(key);
        List<Optima_Email_Verification__c> rows = [
            SELECT Id, Email__c, Context__c, Status__c, Code_Hash__c, Expires_At__c, Attempts__c, Resend_Count__c,
                Last_Sent__c, Payload_JSON__c, Language__c, Verified_At__c
            FROM Optima_Email_Verification__c
            WHERE Verification_Key_Hash__c = :keyHash AND Context__c = :CONTEXT
            LIMIT 1
        ];
        return rows.isEmpty() ? null : rows[0];
    }

    private static Challenge challenge(String key, Optima_Email_Verification__c v) {
        Challenge c = new Challenge();
        c.verificationKey = key;
        c.maskedEmail = OptimaPortalService.maskEmail(v.Email__c);
        c.codeLength = OptimaOtpService.codeLength();
        c.expiresInMinutes = OptimaOtpService.validityMinutes();
        return c;
    }

    private static String normalizeKey(String key) {
        return key == null ? '' : key.trim().toLowerCase();
    }

    private static String codeHash(String key, String code) {
        return OptimaTokenService.hashToken(key + ':' + code);
    }

    private static Integer toInt(Decimal value) {
        return value == null ? 0 : value.intValue();
    }
}