/**
 * Single Apex entry point for the Optima guest portal (Experience Cloud LWR, guest users).
 * Runs without sharing: guests have no record access, so every application-level operation is
 * authorised by the emailed link token inside OptimaPortalService. Errors reach the client as an
 * AuraHandledException whose message is exactly one OptimaPortalException code.
 */
public without sharing class OptimaPortalController {
    @AuraEnabled(cacheable=true)
    public static List<OptimaPortalModels.ProductDTO> getProducts() {
        try {
            return OptimaPortalService.getProducts();
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    @AuraEnabled(cacheable=true)
    public static OptimaPortalModels.ProductDTO getProduct(String productCode) {
        try {
            return OptimaPortalService.getProduct(productCode);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    /** Direct registration; throws OTP_REQUIRED while email verification is enabled. */
    @AuraEnabled
    public static OptimaPortalModels.RegistrationResult registerApplicant(String payloadJson) {
        try {
            return OptimaPortalService.registerApplicant(payloadJson);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    @AuraEnabled
    public static OptimaPortalModels.OtpChallenge startRegistration(String payloadJson) {
        try {
            return OptimaOtpService.startRegistration(payloadJson);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    /** Code problems come back in the result (errorCode), never as exceptions. */
    @AuraEnabled
    public static OptimaPortalModels.OtpVerifyResult verifyRegistration(String verificationKey, String code) {
        try {
            return OptimaOtpService.verifyRegistration(verificationKey, code);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    @AuraEnabled
    public static OptimaPortalModels.OtpChallenge startResume(
        String email,
        String applicationNumber,
        String language,
        String siteUrl,
        String applicationPath
    ) {
        try {
            return OptimaOtpService.startResume(email, applicationNumber, language, siteUrl, applicationPath);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    /** Code problems come back in the result (errorCode), never as exceptions. */
    @AuraEnabled
    public static OptimaPortalModels.OtpVerifyResult verifyResume(String verificationKey, String code) {
        try {
            return OptimaOtpService.verifyResume(verificationKey, code);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    /** Existing customer applying again: email + ID number, then the emailed code. */
    @AuraEnabled
    public static OptimaPortalModels.OtpChallenge startExistingCustomer(
        String email,
        String idNumber,
        String productCode,
        String language,
        String siteUrl,
        String applicationPath
    ) {
        try {
            return OptimaOtpService.startExistingCustomer(email, idNumber, productCode, language, siteUrl, applicationPath);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    /** Code problems come back in the result (errorCode), never as exceptions. */
    @AuraEnabled
    public static OptimaPortalModels.OtpVerifyResult verifyExistingCustomer(String verificationKey, String code) {
        try {
            return OptimaOtpService.verifyExistingCustomer(verificationKey, code);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    @AuraEnabled
    public static OptimaPortalModels.OtpChallenge resendOtp(String verificationKey) {
        try {
            return OptimaOtpService.resendOtp(verificationKey);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    @AuraEnabled
    public static Boolean requestResumeLink(
        String email,
        String applicationNumber,
        String language,
        String siteUrl,
        String applicationPath
    ) {
        try {
            return OptimaPortalService.requestResumeLink(email, applicationNumber, language, siteUrl, applicationPath);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    @AuraEnabled
    public static OptimaPortalModels.ApplicationDTO getApplication(String token) {
        try {
            return OptimaPortalService.getApplication(token);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    @AuraEnabled
    public static OptimaPortalModels.ApplicationDTO savePersonalInfo(String token, String applicantJson) {
        try {
            return OptimaPortalService.savePersonalInfo(token, applicantJson);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    @AuraEnabled
    public static OptimaPortalModels.DocumentDTO uploadDocument(
        String token,
        String documentId,
        String fileName,
        String base64Data,
        String contentType
    ) {
        try {
            return OptimaPortalService.uploadDocument(token, documentId, fileName, base64Data, contentType);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    @AuraEnabled
    public static OptimaPortalModels.DocumentDTO removeDocument(String token, String documentId) {
        try {
            return OptimaPortalService.removeDocument(token, documentId);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    @AuraEnabled
    public static OptimaPortalModels.ApplicationDTO submitApplication(String token, Boolean declarationAccepted) {
        try {
            return OptimaPortalService.submitApplication(token, declarationAccepted);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    /** Maps known business errors to their code; anything unexpected is logged and hidden behind GENERIC_ERROR. */
    @TestVisible
    private static AuraHandledException toAuraException(Exception e) {
        String code;
        if (e instanceof OptimaPortalException) {
            code = e.getMessage();
        } else {
            code = OptimaPortalException.GENERIC_ERROR;
            System.debug(
                LoggingLevel.ERROR,
                'Optima portal error: ' + e.getTypeName() + ': ' + e.getMessage() + '\n' + e.getStackTraceString()
            );
        }
        AuraHandledException auraException = new AuraHandledException(code);
        auraException.setMessage(code);
        return auraException;
    }
}