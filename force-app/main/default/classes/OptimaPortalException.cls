/**
 * Business error raised by the Optima portal services. The message is always exactly one of
 * the codes below; OptimaPortalController turns it into an AuraHandledException for the LWCs.
 */
public class OptimaPortalException extends Exception {
    public static final String REQUIRED_FIELDS = 'REQUIRED_FIELDS';
    public static final String INVALID_EMAIL = 'INVALID_EMAIL';
    public static final String INVALID_DUI = 'INVALID_DUI';
    public static final String INVALID_PHONE = 'INVALID_PHONE';
    public static final String INVALID_NIT = 'INVALID_NIT';
    public static final String UNDERAGE = 'UNDERAGE';
    public static final String INVALID_PRODUCT = 'INVALID_PRODUCT';
    public static final String AMOUNT_OUT_OF_RANGE = 'AMOUNT_OUT_OF_RANGE';
    public static final String TERM_OUT_OF_RANGE = 'TERM_OUT_OF_RANGE';
    public static final String CONSENT_REQUIRED = 'CONSENT_REQUIRED';
    public static final String INVALID_LINK = 'INVALID_LINK';
    public static final String LINK_EXPIRED = 'LINK_EXPIRED';
    public static final String ALREADY_SUBMITTED = 'ALREADY_SUBMITTED';
    public static final String FILE_TOO_LARGE = 'FILE_TOO_LARGE';
    public static final String INVALID_FILE_TYPE = 'INVALID_FILE_TYPE';
    // Per-document upload rules (Product Document) and the application's total upload allowance.
    public static final String EMPTY_FILE = 'EMPTY_FILE';
    public static final String FILE_TOO_SMALL = 'FILE_TOO_SMALL';
    public static final String TOTAL_SIZE_EXCEEDED = 'TOTAL_SIZE_EXCEEDED';
    public static final String PERSONAL_INFO_INCOMPLETE = 'PERSONAL_INFO_INCOMPLETE';
    public static final String DOCUMENTS_MISSING = 'DOCUMENTS_MISSING';
    public static final String DECLARATION_REQUIRED = 'DECLARATION_REQUIRED';
    public static final String GENERIC_ERROR = 'GENERIC_ERROR';
    // Email one-time passcode
    public static final String OTP_REQUIRED = 'OTP_REQUIRED';
    public static final String INVALID_CODE = 'INVALID_CODE';
    public static final String CODE_EXPIRED = 'CODE_EXPIRED';
    public static final String TOO_MANY_ATTEMPTS = 'TOO_MANY_ATTEMPTS';
    public static final String RESEND_LIMIT = 'RESEND_LIMIT';
    public static final String RESEND_TOO_SOON = 'RESEND_TOO_SOON';
    public static final String OTP_SEND_FAILED = 'OTP_SEND_FAILED';
    public static final String DOCUMENT_LOCKED = 'DOCUMENT_LOCKED';
    public static final String REQUEST_INCOMPLETE = 'REQUEST_INCOMPLETE';
    // Existing customers: registration with a customer's email is redirected to the Existing customer screen.
    public static final String EXISTING_CUSTOMER = 'EXISTING_CUSTOMER';
    // Only when OTP is switched off: email + ID number did not match a customer.
    public static final String CUSTOMER_NOT_FOUND = 'CUSTOMER_NOT_FOUND';
}