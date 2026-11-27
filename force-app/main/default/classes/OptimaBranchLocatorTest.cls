@IsTest
private class OptimaBranchLocatorTest {

    private static void setUpData() {
        OptimaBranchLocator.testBranches = new List<Optima_Branch__mdt>{
            new Optima_Branch__mdt(MasterLabel = 'Escalón', DeveloperName = 'Escalon', Address__c = '75 Avenida Norte, San Salvador',
                Municipality__c = 'San Salvador', Department__c = 'San Salvador', Latitude__c = 13.7032, Longitude__c = -89.2398,
                Phone__c = '(503) 2121-0606', Hours_EN__c = 'Mon-Fri 8:30-4:30', Hours_ES__c = 'Lun-Vie 8:30-4:30',
                Search_Terms__c = 'Colonia Escalón, San Benito', Image_Url__c = 'https://example.com/escalon.jpg'),
            new Optima_Branch__mdt(MasterLabel = 'Santa Ana', DeveloperName = 'Santa_Ana', Address__c = 'Centro, Santa Ana',
                Municipality__c = 'Santa Ana', Department__c = 'Santa Ana', Latitude__c = 13.9942, Longitude__c = -89.5597,
                Hours_EN__c = 'Mon-Fri', Hours_ES__c = 'Lun-Vie')
        };
        OptimaBranchLocator.testPlaces = new List<Optima_Place__mdt>{
            new Optima_Place__mdt(MasterLabel = 'Santa Tecla', Department__c = 'La Libertad', Aliases__c = 'La Libertad, Nueva San Salvador',
                Latitude__c = 13.6769, Longitude__c = -89.2797),
            new Optima_Place__mdt(MasterLabel = 'Chalchuapa', Department__c = 'Santa Ana', Latitude__c = 13.9833, Longitude__c = -89.6833)
        };
    }

    private static OptimaFindBranchAction.Response call(String sessionId, String text, String language) {
        OptimaFindBranchAction.Request req = new OptimaFindBranchAction.Request();
        req.messagingSessionId = sessionId;
        req.locationText = text;
        req.language = language;
        return OptimaFindBranchAction.run(new List<OptimaFindBranchAction.Request>{ req })[0];
    }

    @IsTest
    static void typedPlaceFindsNearestBranchFirst() {
        setUpData();
        OptimaFindBranchAction.Response res = call(null, 'I live in Chalchuapa', 'en');
        Assert.areEqual('text', res.locationSource);
        Assert.isFalse(res.needsLocation);
        Assert.isTrue(res.message.indexOf('Santa Ana') < res.message.indexOf('Escalón'), res.message);
        Assert.isTrue(res.message.contains('Optima branches nearest to Chalchuapa'), res.message);
        Assert.areEqual(2, res.branches.size());
        Assert.areEqual('Santa Ana', res.branches[0].title);
        Assert.areEqual('https://example.com/escalon.jpg', res.branches[1].imageUrl);
        Assert.isTrue(res.branches[1].linkUrl.startsWith('https://www.google.com/maps/'), res.branches[1].linkUrl);
        Assert.isTrue(res.branches[1].description.contains('km'), res.branches[1].description);
    }

    @IsTest
    static void matchesBranchSearchTermsIgnoringAccentsInSpanish() {
        setUpData();
        OptimaFindBranchAction.Response res = call(null, 'estoy en la colonia escalon', 'es');
        Assert.areEqual('text', res.locationSource);
        Assert.isTrue(res.message.startsWith('Agencias de Optima más cercanas a Escalón'), res.message);
        Assert.isTrue(res.message.indexOf('1. Escalón') >= 0, res.message);
    }

    @IsTest
    static void departmentAliasMatches() {
        setUpData();
        OptimaFindBranchAction.Response res = call(null, 'La Libertad', 'en');
        Assert.areEqual('text', res.locationSource);
        Assert.isTrue(res.message.contains('1. Escalón'), res.message);
    }

    @IsTest
    static void unknownPlaceAsksAgain() {
        setUpData();
        OptimaFindBranchAction.Response res = call(null, 'Atlantis', 'en');
        Assert.areEqual('not_found', res.locationSource);
        Assert.isTrue(res.needsLocation);
    }

    @IsTest
    static void noLocationAsksForIt() {
        setUpData();
        OptimaFindBranchAction.Response res = call(null, null, 'en');
        Assert.areEqual('none', res.locationSource);
        Assert.isTrue(res.needsLocation);
        res = call('not-an-id', '', 'es');
        Assert.isTrue(res.needsLocation);
        // An Id of another object is ignored.
        res = call(UserInfo.getUserId(), null, 'en');
        Assert.isTrue(res.needsLocation);
    }

    @IsTest
    static void otherContextIdsAreAccepted() {
        // Fake Ids of each supported kind: no records exist, so the location stays unknown.
        String sessionId = MessagingSession.SObjectType.getDescribe().getKeyPrefix() + '000000000001';
        String endUserId = MessagingEndUser.SObjectType.getDescribe().getKeyPrefix() + '000000000001';
        String conversationId = Conversation.SObjectType.getDescribe().getKeyPrefix() + '000000000001';
        Assert.isNull(OptimaBranchLocator.deviceLocation(sessionId));
        Assert.isNull(OptimaBranchLocator.deviceLocation(endUserId));
        Assert.isNull(OptimaBranchLocator.deviceLocation(conversationId));
    }

    @IsTest
    static void deviceCoordinatesParsing() {
        Assert.isNotNull(OptimaBranchLocator.toLocation(' 13.70 ', '-89.20'));
        Assert.isNull(OptimaBranchLocator.toLocation('', '-89.20'));
        Assert.isNull(OptimaBranchLocator.toLocation(null, null));
        Assert.isNull(OptimaBranchLocator.toLocation('abc', '1'));
        Assert.isNull(OptimaBranchLocator.toLocation('95', '1'));
        Assert.isNull(OptimaBranchLocator.toLocation('0', '0'));
    }

    @IsTest
    static void normalizesText() {
        Assert.areEqual('san jose villanueva', OptimaBranchLocator.normalize('  San José-Villanueva!! '));
        Assert.areEqual('', OptimaBranchLocator.normalize(null));
    }

    @IsTest
    static void noBranchesConfigured() {
        OptimaBranchLocator.testBranches = new List<Optima_Branch__mdt>();
        OptimaFindBranchAction.Response res = call(null, 'Santa Ana', 'es');
        Assert.isTrue(res.message.contains('2121-0606'), res.message);
    }

    @IsTest
    static void failureReturnsCallCenter() {
        OptimaBranchLocator.testBranches = new List<Optima_Branch__mdt>{ new Optima_Branch__mdt(MasterLabel = 'Broken') };
        OptimaBranchLocator.testPlaces = new List<Optima_Place__mdt>();
        OptimaFindBranchAction.Response res = call(null, 'Broken', 'en');
        Assert.isTrue(res.message.contains('2121-0606'), res.message);
        Assert.isFalse(res.needsLocation);
    }

    @IsTest
    static void realMetadataQueriesRun() {
        // Uses the deployed branch and place records.
        OptimaFindBranchAction.Response res = call(null, 'Santa Tecla', 'en');
        Assert.isNotNull(res.message);
    }
}