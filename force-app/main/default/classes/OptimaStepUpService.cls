/**
 * Second check for Olivia's sensitive loan answers (payoff, payment history, arrears and fees): after the email code
 * (OptimaLoanOtpService), a code is texted to the mobile number Optima has on file for the customer.
 *
 * Stored like the email codes, in Optima_Email_Verification__c with context 'Mobile Step-Up': found by the SHA-256
 * hash of a random key, the code stored as SHA-256(key + ':' + code), same length, validity, attempt, resend and
 * cooldown settings. The payload links it to the verified email challenge, so the mobile key only works while
 * that email verification is still valid, and for OptimaSmsService.stepUpMinutes() after the text code is typed.
 *
 * The number is never typed by the customer: it comes from the customer's record (mobile, else phone), so a
 * fraudster with someone's email cannot redirect the code. At most MAX_PER_HOUR codes per customer per hour.
 * Twilio is called before any record is written (Salesforce does not allow a callout after uncommitted changes).
 */
public without sharing class OptimaStepUpService {

    public static final String CONTEXT = 'Mobile Step-Up';
    public static final Integer MAX_PER_HOUR = 3;

    public static final String NOT_VERIFIED = 'NOT_VERIFIED';
    public static final String NO_MOBILE = 'NO_MOBILE';
    public static final String SEND_FAILED = 'SEND_FAILED';
    public static final String HOURLY_LIMIT = 'HOURLY_LIMIT';

    private static final String STATUS_PENDING = 'Pending';
    private static final String STATUS_VERIFIED = 'Verified';
    private static final String STATUS_EXPIRED = 'Expired';
    private static final String STATUS_LOCKED = 'Locked';

    // The website's default code-email intro (OptimaEmailService), replaced in Demo mode.
    private static final String DEFAULT_INTRO_EN = 'Use this code to verify your email and continue your Optima application:';
    private static final String DEFAULT_INTRO_ES = 'Usa este código para verificar tu correo y continuar con tu solicitud en Optima:';

    @TestVisible
    static String lastIssuedCode;

    public class Challenge {
        public String mobileKey;
        public String phoneEnding;
        public String channel;
        public Integer codeLength;
        public Integer expiresInMinutes;
    }

    public class Result {
        public Boolean success = false;
        public String errorCode;
        public Integer attemptsRemaining;
    }

    /** Sends a code to the verified customer's mobile on file. emailKey = the verified key from the email check. */
    public static Challenge start(String emailKey, String language) {
        Id accountId = OptimaLoanOtpService.verifiedCustomer(emailKey);
        Optima_Email_Verification__c parent = accountId == null ? null : emailChallenge(emailKey);
        if (parent == null) {
            throw new OptimaPortalException(NOT_VERIFIED);
        }
        Account a = [
            SELECT Id, FirstName, PersonEmail, PersonMobilePhone, Phone
            FROM Account WHERE Id = :accountId WITH SYSTEM_MODE LIMIT 1
        ];
        String phone = OptimaSmsService.normalizePhone(String.isNotBlank(a.PersonMobilePhone) ? a.PersonMobilePhone : a.Phone);
        if (phone == null) {
            throw new OptimaPortalException(NO_MOBILE);
        }
        String email = String.isNotBlank(a.PersonEmail) ? OptimaPortalService.normalizeEmail(a.PersonEmail) : parent.Email__c;
        Datetime hourAgo = Datetime.now().addHours(-1);
        Integer recent = [
            SELECT COUNT() FROM Optima_Email_Verification__c
            WHERE Context__c = :CONTEXT AND Email__c = :email AND CreatedDate > :hourAgo
        ];
        if (recent >= MAX_PER_HOUR) {
            throw new OptimaPortalException(HOURLY_LIMIT);
        }

        String lang = OptimaPortalService.normalizeLanguage(language);
        String key = EncodingUtil.convertToHex(Crypto.generateAesKey(256));
        Optima_Email_Verification__c v = new Optima_Email_Verification__c(
            Email__c = email,
            Context__c = CONTEXT,
            Language__c = lang,
            Verification_Key_Hash__c = OptimaTokenService.hashToken(key),
            Resend_Count__c = 0,
            Payload_JSON__c = JSON.serialize(new Map<String, Object>{
                'accountId' => a.Id, 'parentId' => parent.Id, 'phone' => phone, 'firstName' => a.FirstName })
        );
        String code = applyNewCode(v, key);
        Boolean demo = deliver(v, a.FirstName, phone, code, lang);
        insert v;
        if (demo) {
            OptimaEmailService.sendPreparedOtp(v);
        }
        return challenge(key, phone);
    }

    public static Result verify(String mobileKey, String code) {
        Result result = new Result();
        Optima_Email_Verification__c v = find(mobileKey);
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
        Boolean matches = Pattern.matches('\\d{1,9}', candidate)
            && codeHash(normalizeKey(mobileKey), candidate).equals(v.Code_Hash__c);
        if (!matches) {
            attempts++;
            Boolean locked = attempts >= limitCount;
            update new Optima_Email_Verification__c(Id = v.Id, Attempts__c = attempts, Status__c = locked ? STATUS_LOCKED : v.Status__c);
            result.errorCode = locked ? OptimaPortalException.TOO_MANY_ATTEMPTS : OptimaPortalException.INVALID_CODE;
            result.attemptsRemaining = Math.max(0, limitCount - attempts);
            return result;
        }
        update new Optima_Email_Verification__c(
            Id = v.Id,
            Status__c = STATUS_VERIFIED,
            Verified_At__c = Datetime.now(),
            Email_Subject__c = null,
            Email_Html_Body__c = null,
            Email_Text_Body__c = null
        );
        result.success = true;
        return result;
    }

    public static Challenge resend(String mobileKey) {
        Optima_Email_Verification__c v = find(mobileKey);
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
        Map<String, Object> payload = payload(v);
        String phone = (String) payload.get('phone');
        String key = normalizeKey(mobileKey);
        String code = applyNewCode(v, key);
        v.Resend_Count__c = resendCount + 1;
        Boolean demo = deliver(v, (String) payload.get('firstName'), phone, code, v.Language__c);
        update v;
        if (demo) {
            OptimaEmailService.sendPreparedOtp(v);
        }
        return challenge(key, phone);
    }

    /**
     * The customer a mobile key belongs to, or null: the text code was typed correctly less than
     * OptimaSmsService.stepUpMinutes() ago, and the email verification it builds on is still valid.
     */
    public static Id stepUpCustomer(String mobileKey) {
        Optima_Email_Verification__c v = find(mobileKey);
        if (v == null || v.Status__c != STATUS_VERIFIED || v.Verified_At__c == null
            || v.Verified_At__c.addMinutes(OptimaSmsService.stepUpMinutes()) < Datetime.now()) {
            return null;
        }
        Map<String, Object> payload = payload(v);
        Object parentId = payload.get('parentId');
        Object accountId = payload.get('accountId');
        if (parentId == null || accountId == null) {
            return null;
        }
        List<Optima_Email_Verification__c> parents = [
            SELECT Status__c, Verified_At__c FROM Optima_Email_Verification__c
            WHERE Id = :String.valueOf(parentId) AND Context__c = :OptimaLoanOtpService.CONTEXT LIMIT 1
        ];
        if (parents.isEmpty() || parents[0].Status__c != STATUS_VERIFIED || parents[0].Verified_At__c == null
            || parents[0].Verified_At__c.addMinutes(OptimaLoanOtpService.SESSION_MINUTES) < Datetime.now()) {
            return null;
        }
        return (Id) String.valueOf(accountId);
    }

    // ------------------------------------------------------------------ private

    /** Texts the code, or in Demo mode prepares the code email. Returns true for Demo (email sent after insert). */
    private static Boolean deliver(Optima_Email_Verification__c v, String firstName, String phone, String code, String lang) {
        Boolean es = lang == 'es';
        Integer minutes = OptimaOtpService.validityMinutes();
        if (OptimaSmsService.channel() == OptimaSmsService.CHANNEL_DEMO) {
            OptimaEmailService.prepareOtpEmail(v, firstName, code, minutes, lang, CONTEXT);
            String intro = es
                ? 'DEMO: este es el código que se enviaría por mensaje de texto a su celular terminado en ' + OptimaSmsService.lastFour(phone) + ', para consultar información sensible de sus créditos con Olivia:'
                : 'DEMO: this is the code that would be texted to your mobile ending in ' + OptimaSmsService.lastFour(phone) + ', to see sensitive loan details with Olivia:';
            v.Email_Html_Body__c = replaceIntro(v.Email_Html_Body__c, intro);
            v.Email_Text_Body__c = replaceIntro(v.Email_Text_Body__c, intro);
            return true;
        }
        String body = es
            ? 'Optima: su código para ver información sensible de sus créditos con Olivia es ' + code + '. Vence en ' + minutes + ' minutos. No lo comparta con nadie.'
            : 'Optima: your code to see sensitive loan details with Olivia is ' + code + '. It expires in ' + minutes + ' minutes. Never share it.';
        try {
            OptimaSmsService.sendCode(phone, code, body, lang);
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Step-up text not sent: ' + e.getMessage());
            throw new OptimaPortalException(SEND_FAILED);
        }
        return false;
    }

    private static String replaceIntro(String body, String intro) {
        return body == null ? null : body.replace(DEFAULT_INTRO_EN, intro).replace(DEFAULT_INTRO_ES, intro);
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

    /** The verified email challenge behind an email key. */
    private static Optima_Email_Verification__c emailChallenge(String emailKey) {
        String key = normalizeKey(emailKey);
        if (!Pattern.matches('[0-9a-f]{64}', key)) {
            return null;
        }
        String keyHash = OptimaTokenService.hashToken(key);
        List<Optima_Email_Verification__c> rows = [
            SELECT Id, Email__c FROM Optima_Email_Verification__c
            WHERE Verification_Key_Hash__c = :keyHash AND Context__c = :OptimaLoanOtpService.CONTEXT LIMIT 1
        ];
        return rows.isEmpty() ? null : rows[0];
    }

    private static Optima_Email_Verification__c find(String mobileKey) {
        String key = normalizeKey(mobileKey);
        if (!Pattern.matches('[0-9a-f]{64}', key)) {
            return null;
        }
        String keyHash = OptimaTokenService.hashToken(key);
        List<Optima_Email_Verification__c> rows = [
            SELECT Id, Email__c, Status__c, Code_Hash__c, Expires_At__c, Attempts__c, Resend_Count__c, Last_Sent__c,
                Payload_JSON__c, Language__c, Verified_At__c
            FROM Optima_Email_Verification__c
            WHERE Verification_Key_Hash__c = :keyHash AND Context__c = :CONTEXT
            LIMIT 1
        ];
        return rows.isEmpty() ? null : rows[0];
    }

    private static Map<String, Object> payload(Optima_Email_Verification__c v) {
        return String.isBlank(v.Payload_JSON__c)
            ? new Map<String, Object>()
            : (Map<String, Object>) JSON.deserializeUntyped(v.Payload_JSON__c);
    }

    private static Challenge challenge(String key, String phone) {
        Challenge c = new Challenge();
        c.mobileKey = key;
        c.phoneEnding = OptimaSmsService.lastFour(phone);
        c.channel = OptimaSmsService.channel();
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