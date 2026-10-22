@IsTest
private class OptimaLosI18nTest {
    @IsTest
    static void englishByDefault() {
        OptimaLosI18n.languageOverride = 'en_US';
        System.assertEquals(false, OptimaLosI18n.isSpanish());
        System.assertEquals('Approve', OptimaLosI18n.t('Approve', 'Aprobar'));
        System.assertEquals('Approved', OptimaLosI18n.valueLabel('Approved'));
        System.assertEquals('Hello Ana', OptimaLosI18n.t('Hello {0}', 'Hola {0}', new List<Object>{ 'Ana' }));
    }

    @IsTest
    static void spanishForEsUsers() {
        OptimaLosI18n.languageOverride = 'es';
        System.assertEquals(true, OptimaLosI18n.isSpanish());
        System.assertEquals('Aprobar', OptimaLosI18n.t('Approve', 'Aprobar'));
        System.assertEquals('Approve', OptimaLosI18n.t('Approve', null));
        System.assertEquals('Pendiente de aprobación del gerente', OptimaLosI18n.valueLabel('Pending Manager Approval'));
        System.assertEquals('Unknown', OptimaLosI18n.valueLabel('Unknown'));
        System.assertEquals('Solicitud de Ana', OptimaLosI18n.t('{0}\'s application', 'Solicitud de {0}', new List<Object>{ 'Ana' }));
        System.assertEquals(null, OptimaLosI18n.valueLabel(null));
    }
}
