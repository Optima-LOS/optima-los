/**
 * Unit tests for the Optima token, link, email and normalisation helpers.
 */
@IsTest
private class OptimaPortalServiceTest {

    @TestSetup
    static void createCatalog() {
        OptimaTestDataFactory.createCatalog();
    }
    private static Optima_Portal_Setting__mdt settings(String jsonBody) {
        return (Optima_Portal_Setting__mdt) JSON.deserialize(jsonBody, Optima_Portal_Setting__mdt.class);
    }

    private static void assertCode(String expectedCode, Exception e) {
        Assert.isInstanceOfType(e, OptimaPortalException.class);
        Assert.areEqual(expectedCode, e.getMessage());
    }

    // ------------------------------------------------------------------ tokens

    @IsTest
    static void tokensAreRandomHexAndOnlyHashesAreStored() {
        String first = OptimaTokenService.generateToken();
        String second = OptimaTokenService.generateToken();
        Assert.isTrue(Pattern.matches('[0-9a-f]{64}', first));
        Assert.areNotEqual(first, second);

        String hash = OptimaTokenService.hashToken(first);
        Assert.areEqual(64, hash.length());
        Assert.areEqual(hash, OptimaTokenService.hashToken(first), 'Hashing is deterministic');
        Assert.areNotEqual(first, hash);
    }

    @IsTest
    static void applyNewTokenSetsHashExpiryAndCounters() {
        OptimaPortalService.settingsCache = settings('{"Token_Validity_Hours__c": 48}');
        ApplicationForm form = new ApplicationForm(Link_Sent_Count__c = 2);

        String token = OptimaTokenService.applyNewToken(form);

        Assert.areEqual(token, OptimaTokenService.lastIssuedToken);
        Assert.areEqual(OptimaTokenService.hashToken(token), form.Access_Token_Hash__c);
        Assert.areEqual(3, form.Link_Sent_Count__c.intValue());
        Assert.isNotNull(form.Last_Link_Sent__c);
        Assert.areEqual(48, OptimaTokenService.validityHours());
        Assert.isTrue(form.Access_Token_Expires__c > Datetime.now().addHours(47));
        Assert.isTrue(form.Access_Token_Expires__c <= Datetime.now().addHours(48));

        form.Link_Sent_Count__c = 999;
        OptimaTokenService.applyNewToken(form);
        Assert.areEqual(999, form.Link_Sent_Count__c.intValue(), 'Counter is capped at the field size');

        OptimaPortalService.settingsCache = settings('{}');
        Assert.areEqual(168, OptimaTokenService.validityHours(), 'Falls back to 7 days');
    }

    // ------------------------------------------------------------------ links

    @IsTest
    static void buildApplicationUrlPrefersConfiguredBaseUrl() {
        OptimaPortalService.settingsCache = settings(
            '{"Site_Base_URL__c": "https://portal.optima.example/app/", "Application_Page_Path__c": "solicitud"}'
        );
        Assert.areEqual(
            'https://portal.optima.example/app/solicitud?token=abc&lang=en',
            OptimaTokenService.buildApplicationUrl('abc', 'en', 'https://other.my.site.com', 'javascript:alert(1)')
        );
        Assert.areEqual(
            'https://portal.optima.example/app/apply?token=abc&lang=es',
            OptimaTokenService.buildApplicationUrl('abc', 'es', null, '/apply')
        );
    }

    @IsTest
    static void buildApplicationUrlOnlyTrustsSalesforceHostedSiteUrls() {
        OptimaPortalService.settingsCache = settings('{}');
        Assert.areEqual(
            'https://optima-demo.my.site.com/portal/application?token=abc&lang=es',
            OptimaTokenService.buildApplicationUrl('abc', null, 'https://optima-demo.my.site.com/portal/?x=1#top', null)
        );

        String fallback = OptimaTokenService.buildApplicationUrl(
            'abc',
            'en',
            'https://evil.example.com/portal',
            '//evil.example.com'
        );
        Assert.isFalse(fallback.contains('evil'), fallback);
        Assert.isTrue(fallback.startsWith('https://') || fallback.startsWith('http://'), fallback);
        Assert.isTrue(fallback.endsWith('/application?token=abc&lang=en'), fallback);
    }

    @IsTest
    static void isTrustedSiteUrlChecksSchemeAndHost() {
        for (String trusted : new List<String>{
            'https://optima.my.site.com',
            'https://optima.my.site.com:443/portal',
            'https://optima.force.com/s',
            'https://optima.salesforce-sites.com',
            'https://optima.my.salesforce.com/x?y=1'
        }) {
            Assert.isTrue(OptimaTokenService.isTrustedSiteUrl(trusted), trusted);
        }
        for (String untrusted : new List<String>{
            null,
            '',
            'http://optima.my.site.com',
            'https://optima.my.site.com.evil.com',
            'https://evil.com@optima.my.site.com',
            'https://evil.com\\@optima.my.site.com',
            'https://optima.my.site.com/"onmouseover=alert(1)',
            'https://notsite.com',
            'https:///portal'
        }) {
            Assert.isFalse(OptimaTokenService.isTrustedSiteUrl(untrusted), 'untrusted: ' + untrusted);
        }
    }

    // ------------------------------------------------------------------ emails

    @IsTest
    static void linkEmailIsBrandedBilingualAndEscaped() {
        String link = 'https://optima.my.site.com/application?token=abc&lang=es';
        String spanish = OptimaEmailService.buildApplicationLinkHtml('<b>Ana</b>', 'APP-001001', 'Crédito', link, true);
        Assert.isTrue(spanish.contains('Continuar mi solicitud'));
        Assert.isTrue(spanish.contains('#0A0045'));
        Assert.isTrue(spanish.contains('#8DC63F'));
        Assert.isTrue(spanish.contains('#29ACE4'));
        Assert.isTrue(spanish.contains('>optima<'), 'Text wordmark, no images');
        Assert.isFalse(spanish.contains('<img'));
        Assert.isTrue(spanish.contains('&lt;b&gt;Ana&lt;/b&gt;'), 'Names are HTML-escaped');
        Assert.isFalse(spanish.contains('<b>Ana</b>'));
        Assert.isTrue(spanish.contains('token=abc&amp;lang=es'));
        Assert.isTrue(spanish.contains('APP-001001'));
        Assert.isTrue(OptimaEmailService.expiryNote(true).contains('7 días'));
        Assert.isTrue(spanish.contains(OptimaEmailService.expiryNote(true).escapeHtml4()), 'Expiry note is in the body');

        String english = OptimaEmailService.buildApplicationLinkHtml(null, 'APP-001001', null, link, false);
        Assert.isTrue(english.contains('Continue my application'));
        Assert.isTrue(english.contains('Hello,'));
        Assert.isTrue(english.contains('7 days'));
        Assert.isFalse(english.contains('Product:'), 'Product line is omitted when unknown');
    }

    @IsTest
    static void confirmationEmailMentionsFollowUp() {
        String spanish = OptimaEmailService.buildConfirmationHtml('Ana', 'APP-001002', 'Cuenta de ahorro', true);
        Assert.isTrue(spanish.contains('Nuestro equipo'));
        Assert.isTrue(spanish.contains('APP-001002'));
        Assert.isTrue(spanish.contains('Cuenta de ahorro'));

        String english = OptimaEmailService.buildConfirmationHtml('Ana', 'APP-001002', 'Savings', false);
        Assert.isTrue(english.contains('Our team will review'));
        Assert.isTrue(english.contains('Hello Ana,'));
    }

    @IsTest
    static void expiryNoteUsesHoursWhenNotWholeDays() {
        OptimaPortalService.settingsCache = settings('{"Token_Validity_Hours__c": 36}');
        Assert.isTrue(OptimaEmailService.expiryNote(true).contains('36 horas'));
        Assert.isTrue(OptimaEmailService.expiryNote(false).contains('36 hours'));

        OptimaPortalService.settingsCache = settings('{"Token_Validity_Hours__c": 24}');
        Assert.isTrue(OptimaEmailService.expiryNote(true).contains('1 día'));
        Assert.isTrue(OptimaEmailService.expiryNote(false).contains('1 day'));
    }

    @IsTest
    static void sendingNeverThrows() {
        Assert.isFalse(OptimaEmailService.send(null, 'Subject', '<p>Body</p>', 'Body'), 'No recipient, no email');

        OptimaPortalService.settingsCache = settings(
            '{"Org_Wide_Email_Address__c": "no-such-address@optima.example", "Sender_Name__c": "Optima Test", ' +
            '"Support_Email__c": "help@optima.example", "Support_Phone__c": "(503) 2222-0000"}'
        );
        Test.startTest();
        Boolean linkSent = OptimaEmailService.sendApplicationLink(
            'ana@example.com',
            'Ana',
            'APP-001001',
            'Crédito',
            'https://optima.my.site.com/application?token=abc&lang=en',
            'en'
        );
        Boolean confirmationSent = OptimaEmailService.sendSubmissionConfirmation(
            'ana@example.com',
            'Ana',
            'APP-001001',
            null,
            'es'
        );
        Test.stopTest();

        // Deliverability may be off in the test org; the contract is a Boolean, never an exception.
        Assert.isNotNull(linkSent);
        Assert.isNotNull(confirmationSent);
    }

    // ------------------------------------------------------------------ normalisation

    @IsTest
    static void phoneNumbersAreNormalised() {
        Assert.areEqual('+503 7012-3456', OptimaPortalService.normalizePhone('70123456'));
        Assert.areEqual('+503 7012-3456', OptimaPortalService.normalizePhone('+503 7012 3456'));
        Assert.areEqual('+503 7012-3456', OptimaPortalService.normalizePhone('(503) 7012-3456'));
        Assert.areEqual('+503 2234-5678', OptimaPortalService.normalizePhone('00503 2234-5678'));
        Assert.areEqual('+503 6123-4567', OptimaPortalService.normalizePhone('6123.4567'));
        // El Salvador numbers only: 8 digits starting with 2, 6 or 7.
        for (String invalid : new List<String>{
            '123456', '12345678', '80123456', '7012345', '+1 202 555 0100', '+44 7012 3456 7', '9555333234', 'call me', null
        }) {
            try {
                OptimaPortalService.normalizePhone(invalid);
                Assert.fail('Expected INVALID_PHONE for ' + invalid);
            } catch (Exception e) {
                assertCode('INVALID_PHONE', e);
            }
        }
    }

    @IsTest
    static void nitAcceptsTheDuiAndThe14DigitFormats() {
        Assert.areEqual('01234567-8', OptimaPortalService.normalizeNit('012345678'));
        Assert.areEqual('01234567-8', OptimaPortalService.normalizeNit(' 01234567-8 '));
        // The 14-digit NIT (companies, foreigners, permanent residents).
        Assert.areEqual('0614-150590-101-2', OptimaPortalService.normalizeNit('0614-150590-101-2'));
        Assert.areEqual('9483-010185-001-7', OptimaPortalService.normalizeNit('94830101850017'));
        Assert.isNull(OptimaPortalService.normalizeNit(''));
        Assert.isNull(OptimaPortalService.normalizeNit(null));
        for (String invalid : new List<String>{ '1234567', 'ABCDEFGHI', '01234567-89', '0614-150590-10', '0614-150590-101-23' }) {
            try {
                OptimaPortalService.normalizeNit(invalid);
                Assert.fail('Expected INVALID_NIT for ' + invalid);
            } catch (Exception e) {
                assertCode('INVALID_NIT', e);
            }
        }
    }

    @IsTest
    static void duiAndEmailAreNormalised() {
        Assert.areEqual('01234567-8', OptimaPortalService.normalizeDui('01234567-8'));
        Assert.areEqual('01234567-8', OptimaPortalService.normalizeDui(' 012345678 '));
        // Salvadoran DUI only: passport-style and other ID numbers are rejected.
        for (String invalid : new List<String>{ '12', ' x1234567 ', '97461396524856184984', '0123456789', 'ABCDEFGHI', null }) {
            try {
                OptimaPortalService.normalizeDui(invalid);
                Assert.fail('Expected INVALID_DUI for ' + invalid);
            } catch (Exception e) {
                assertCode('INVALID_DUI', e);
            }
        }

        Assert.areEqual('ana.perez@example.com', OptimaPortalService.normalizeEmail(' Ana.Perez@Example.COM '));
        for (String invalid : new List<String>{ 'ana@', 'ana@example', 'ana example@x.com', null }) {
            try {
                OptimaPortalService.normalizeEmail(invalid);
                Assert.fail('Expected INVALID_EMAIL for ' + invalid);
            } catch (Exception e) {
                assertCode('INVALID_EMAIL', e);
            }
        }
    }

    @IsTest
    static void applicationNumbersAcceptCommonFormats() {
        Assert.areEqual('AF-00001001', OptimaPortalService.normalizeApplicationNumber('AF-00001001'));
        Assert.areEqual('AF-00001001', OptimaPortalService.normalizeApplicationNumber('af-1001'));
        Assert.areEqual('AF-00001001', OptimaPortalService.normalizeApplicationNumber(' 1001 '));
        Assert.areEqual('AF-00001001', OptimaPortalService.normalizeApplicationNumber('AF00001001'));
        Assert.areEqual('AF-123456789', OptimaPortalService.normalizeApplicationNumber('AF-123456789'));
        Assert.isNull(OptimaPortalService.normalizeApplicationNumber('XYZ'));
        Assert.isNull(OptimaPortalService.normalizeApplicationNumber(''));
        Assert.isNull(OptimaPortalService.normalizeApplicationNumber(null));
    }

    @IsTest
    static void smallHelpersBehave() {
        Assert.areEqual('ma***@gmail.com', OptimaPortalService.maskEmail('maria@gmail.com'));
        Assert.areEqual('a***@x.com', OptimaPortalService.maskEmail('ab@x.com'));

        Assert.areEqual(25, OptimaPortalService.ageInYears(Date.newInstance(2000, 6, 15), Date.newInstance(2026, 6, 14)));
        Assert.areEqual(26, OptimaPortalService.ageInYears(Date.newInstance(2000, 6, 15), Date.newInstance(2026, 6, 15)));

        // The upload setting is capped at 20 MB.
        OptimaPortalService.settingsCache = (Optima_Portal_Setting__mdt) JSON.deserialize(
            '{"Max_File_Size_MB__c": 50}',
            Optima_Portal_Setting__mdt.class
        );
        Assert.areEqual(20L * 1024 * 1024, OptimaPortalService.maxFileBytes());
        OptimaPortalService.settingsCache = null;

        String cleaned = OptimaPortalService.cleanText('  <script>Ana</script>   López ', 80);
        Assert.isFalse(cleaned.contains('<'));
        Assert.isFalse(cleaned.contains('  '));
        Assert.isNull(OptimaPortalService.cleanText('   ', 10));
        Assert.areEqual('abc', OptimaPortalService.cleanText('abcdef', 3));

        Assert.areEqual(
            new List<String>{ 'One', 'Two', 'Three' },
            OptimaPortalService.splitLines('One\r\n\n  Two  \rThree\n')
        );
        Assert.isTrue(OptimaPortalService.splitLines(null).isEmpty());

        Assert.areEqual('en', OptimaPortalService.normalizeLanguage('EN-us'));
        Assert.areEqual('es', OptimaPortalService.normalizeLanguage(null));
        Assert.areEqual('es', OptimaPortalService.normalizeLanguage('fr'));
    }

    @IsTest
    static void customerTypeCarriesOverOnlyWithinItsCategory() {
        Assert.isTrue(OptimaPortalService.customerTypeFits('Micro-business', 'Business'));
        Assert.isTrue(OptimaPortalService.customerTypeFits('Individual', 'Personal'));
        Assert.isFalse(OptimaPortalService.customerTypeFits('Micro-business', 'Personal'), 'business type, personal product');
        Assert.isFalse(OptimaPortalService.customerTypeFits('Individual', 'Business'), 'individual, business product');
        Assert.isFalse(OptimaPortalService.customerTypeFits(null, 'Business'));
        Assert.isTrue(OptimaPortalService.customerTypeFits('SME - Company', null), 'no category: keep it');
    }
}