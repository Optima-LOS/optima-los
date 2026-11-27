/**
 * Data transfer objects exchanged between the Optima portal LWCs and OptimaPortalController.
 * Dates are ISO strings: yyyy-MM-dd for dates, yyyy-MM-ddTHH:mm:ss.SSSZ (GMT) for datetimes.
 */
public class OptimaPortalModels {
    public class ProductDTO {
        @AuraEnabled
        public String code;
        @AuraEnabled
        public String productType;
        @AuraEnabled
        public String category;
        @AuraEnabled
        public String nameEn;
        @AuraEnabled
        public String nameEs;
        @AuraEnabled
        public String taglineEn;
        @AuraEnabled
        public String taglineEs;
        @AuraEnabled
        public String descriptionEn;
        @AuraEnabled
        public String descriptionEs;
        @AuraEnabled
        public List<String> featuresEn;
        @AuraEnabled
        public List<String> featuresEs;
        @AuraEnabled
        public List<String> requirementsEn;
        @AuraEnabled
        public List<String> requirementsEs;
        @AuraEnabled
        public Decimal minAmount;
        @AuraEnabled
        public Decimal maxAmount;
        @AuraEnabled
        public Integer minTerm;
        @AuraEnabled
        public Integer maxTerm;
        @AuraEnabled
        public Integer minAge;
        @AuraEnabled
        public String imagePath;
        @AuraEnabled
        public Integer sortOrder;
        /** Annual interest rate (percent), managed on the Product record. */
        @AuraEnabled
        public Decimal interestRate;
    }

    public class RegistrationResult {
        @AuraEnabled
        public Boolean success;
        @AuraEnabled
        public String applicationNumber;
        @AuraEnabled
        public String maskedEmail;
        @AuraEnabled
        public Boolean emailSent;
        @AuraEnabled
        public String accessToken;
        @AuraEnabled
        public String language;
    }

    public class OtpChallenge {
        @AuraEnabled
        public Boolean otpRequired;
        @AuraEnabled
        public String verificationKey;
        @AuraEnabled
        public String maskedEmail;
        @AuraEnabled
        public Integer codeLength;
        @AuraEnabled
        public Integer expiresInSeconds;
        @AuraEnabled
        public Integer resendCooldownSeconds;
        @AuraEnabled
        public Integer resendsRemaining;
        @AuraEnabled
        public RegistrationResult registration;
        @AuraEnabled
        public Boolean linkEmailed;
    }

    public class OtpVerifyResult {
        @AuraEnabled
        public Boolean success;
        @AuraEnabled
        public String errorCode;
        @AuraEnabled
        public Integer attemptsRemaining;
        @AuraEnabled
        public RegistrationResult registration;
        @AuraEnabled
        public String accessToken;
        @AuraEnabled
        public String applicationNumber;
        @AuraEnabled
        public String language;
    }

    public class ApplicantDTO {
        @AuraEnabled
        public String firstName;
        @AuraEnabled
        public String lastName;
        @AuraEnabled
        public String email;
        @AuraEnabled
        public String mobilePhone;
        @AuraEnabled
        public String dui;
        @AuraEnabled
        public String nit;
        @AuraEnabled
        public String dateOfBirth;
        @AuraEnabled
        public String gender;
        @AuraEnabled
        public String maritalStatus;
        @AuraEnabled
        public String nationality;
        @AuraEnabled
        public String addressLine;
        @AuraEnabled
        public String department;
        @AuraEnabled
        public String municipality;
        @AuraEnabled
        public String occupation;
        @AuraEnabled
        public String employmentType;
        @AuraEnabled
        public String employerName;
        @AuraEnabled
        public Decimal monthlyIncome;
        @AuraEnabled
        public Integer yearsInBusiness;
        @AuraEnabled
        public Boolean personalInfoCompleted;
    }

    public class DocumentDTO {
        @AuraEnabled
        public String id;
        @AuraEnabled
        public String code;
        @AuraEnabled
        public String nameEn;
        @AuraEnabled
        public String nameEs;
        @AuraEnabled
        public String helpEn;
        @AuraEnabled
        public String helpEs;
        @AuraEnabled
        public Boolean required;
        @AuraEnabled
        public String status;
        @AuraEnabled
        public String fileName;
        @AuraEnabled
        public String uploadedDate;
        @AuraEnabled
        public Integer sortOrder;
        /** Why the reviewer rejected this document (only for rejected documents). */
        @AuraEnabled
        public String reviewNote;
        /** Upload rules for this document: formats (PDF, JPG, PNG) and size range of the picked file. */
        @AuraEnabled
        public List<String> allowedFormats;
        @AuraEnabled
        public Decimal minSizeKb;
        @AuraEnabled
        public Decimal maxSizeMb;
        /** Limit for PDFs, which are uploaded as-is (photos are compressed first). */
        @AuraEnabled
        public Decimal pdfMaxSizeMb;
        /** Bytes of the uploaded file; counts toward the application's total allowance. */
        @AuraEnabled
        public Long fileSize;
        @AuraEnabled
        public Decimal totalLimitMb;
    }

    public class ApplicationDTO {
        @AuraEnabled
        public String applicationNumber;
        @AuraEnabled
        public String status;
        @AuraEnabled
        public Boolean isSubmitted;
        @AuraEnabled
        public String currentStep;
        @AuraEnabled
        public String language;
        @AuraEnabled
        public ProductDTO product;
        @AuraEnabled
        public Decimal requestedAmount;
        @AuraEnabled
        public Integer termMonths;
        @AuraEnabled
        public String loanPurpose;
        @AuraEnabled
        public Decimal initialDeposit;
        @AuraEnabled
        public ApplicantDTO applicant;
        @AuraEnabled
        public List<DocumentDTO> documents;
        @AuraEnabled
        public String submittedDate;
        /** What Optima asked for (only while the status is More Information Required). */
        @AuraEnabled
        public String informationRequested;
    }
}