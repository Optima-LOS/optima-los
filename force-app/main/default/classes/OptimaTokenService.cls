/**
 * Secure application links for the Optima portal. The plaintext token only travels inside the
 * emailed URL; Application_Form__c stores its SHA-256 hash, so database access alone cannot be
 * used to open an application. Issuing a new token overwrites the hash, invalidating older links.
 */
public without sharing class OptimaTokenService {
    @TestVisible
    static String lastIssuedToken;

    private static final Integer DEFAULT_VALIDITY_HOURS = 168;
    private static final String DEFAULT_PATH = '/application';
    private static final Decimal MAX_LINK_COUNT = 999;
    private static final List<String> TRUSTED_HOST_SUFFIXES = new List<String>{
        '.my.site.com',
        '.site.com',
        '.force.com',
        '.salesforce-sites.com',
        '.salesforce.com'
    };

    /** 256 random bits as 64 lowercase hex characters. */
    public static String generateToken() {
        return EncodingUtil.convertToHex(Crypto.generateAesKey(256));
    }

    public static String hashToken(String token) {
        return EncodingUtil.convertToHex(Crypto.generateDigest('SHA-256', Blob.valueOf(token)));
    }

    /**
     * Puts a fresh token hash, expiry and send counters on the given record (no DML) and returns
     * the plaintext token for the link. The caller persists the record.
     */
    public static String applyNewToken(Application_Form__c form) {
        String token = generateToken();
        Datetime issuedAt = Datetime.now();
        Decimal sentCount = form.Link_Sent_Count__c == null ? 0 : form.Link_Sent_Count__c;
        form.Access_Token_Hash__c = hashToken(token);
        form.Access_Token_Expires__c = issuedAt.addHours(validityHours());
        form.Link_Sent_Count__c = sentCount >= MAX_LINK_COUNT ? MAX_LINK_COUNT : sentCount + 1;
        form.Last_Link_Sent__c = issuedAt;
        lastIssuedToken = token;
        return token;
    }

    /** Returns the Application_Form__c Id for a link token, or throws INVALID_LINK / LINK_EXPIRED. */
    public static Id resolveFormId(String token) {
        String normalized = token == null ? '' : token.trim().toLowerCase();
        if (!Pattern.matches('[0-9a-f]{64}', normalized)) {
            throw new OptimaPortalException(OptimaPortalException.INVALID_LINK);
        }
        String tokenHash = hashToken(normalized);
        List<Application_Form__c> forms = [
            SELECT Id, Access_Token_Expires__c
            FROM Application_Form__c
            WHERE Access_Token_Hash__c = :tokenHash
            LIMIT 1
        ];
        if (forms.isEmpty()) {
            throw new OptimaPortalException(OptimaPortalException.INVALID_LINK);
        }
        Datetime expiresAt = forms[0].Access_Token_Expires__c;
        if (expiresAt == null || expiresAt < Datetime.now()) {
            throw new OptimaPortalException(OptimaPortalException.LINK_EXPIRED);
        }
        return forms[0].Id;
    }

    public static Integer validityHours() {
        Decimal hours = OptimaPortalService.getSettings().Token_Validity_Hours__c;
        return hours == null || hours <= 0 ? DEFAULT_VALIDITY_HOURS : hours.intValue();
    }

    /**
     * Base URL precedence: configured Site_Base_URL__c, then the client-supplied siteUrl (only
     * https on a Salesforce-hosted domain, so the link can never point elsewhere), then the
     * current site, then the org domain.
     */
    public static String buildApplicationUrl(String token, String language, String siteUrl, String applicationPath) {
        Optima_Portal_Setting__mdt settings = OptimaPortalService.getSettings();
        String base = settings.Site_Base_URL__c;
        if (String.isBlank(base) && isTrustedSiteUrl(siteUrl)) {
            base = siteUrl.trim().substringBefore('?').substringBefore('#');
        }
        if (String.isBlank(base)) {
            base = Site.getBaseUrl();
        }
        if (String.isBlank(base)) {
            base = URL.getOrgDomainUrl().toExternalForm();
        }
        base = base.trim();
        while (base.endsWith('/')) {
            base = base.removeEnd('/');
        }
        return base +
            resolvePath(applicationPath, settings.Application_Page_Path__c) +
            '?token=' +
            EncodingUtil.urlEncode(token, 'UTF-8') +
            '&lang=' +
            OptimaPortalService.normalizeLanguage(language);
    }

    @TestVisible
    private static Boolean isTrustedSiteUrl(String value) {
        if (String.isBlank(value)) {
            return false;
        }
        String candidate = value.trim();
        if (!candidate.toLowerCase().startsWith('https://') || !Pattern.matches('[^\\s"\'<>\\\\]+', candidate)) {
            return false;
        }
        String rest = candidate.substring(8);
        Integer authorityEnd = rest.length();
        for (String separator : new List<String>{ '/', '?', '#' }) {
            Integer separatorIndex = rest.indexOf(separator);
            if (separatorIndex >= 0 && separatorIndex < authorityEnd) {
                authorityEnd = separatorIndex;
            }
        }
        String authority = rest.substring(0, authorityEnd).toLowerCase();
        if (authority.contains('@')) {
            return false;
        }
        String host = authority.substringBefore(':');
        if (!Pattern.matches('[a-z0-9.-]+', host)) {
            return false;
        }
        for (String suffix : TRUSTED_HOST_SUFFIXES) {
            if (host.endsWith(suffix)) {
                return true;
            }
        }
        return false;
    }

    private static String resolvePath(String requested, String configured) {
        String candidate = requested == null ? '' : requested.trim();
        if (Pattern.matches('/[A-Za-z0-9/_~.-]*', candidate) && !candidate.startsWith('//')) {
            return candidate;
        }
        if (String.isNotBlank(configured)) {
            String path = configured.trim();
            return path.startsWith('/') ? path : '/' + path;
        }
        return DEFAULT_PATH;
    }
}