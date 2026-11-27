/** Agent action: the Optima branches nearest to the customer, from their device location or a place they typed. */
public with sharing class OptimaFindBranchAction {

    public class Request {
        @InvocableVariable(label='Messaging Session Id' description='The Routable Id (MessagingSession Id) of the current conversation, from the context. Used to read the device location the customer shared. Never ask the customer for it.')
        public String messagingSessionId;
        @InvocableVariable(label='Location' description='Only when the customer said where they are or asked about a specific place: the city, municipality, department or neighbourhood in El Salvador exactly as they wrote it (e.g. Santa Tecla, Soyapango, Colonia Escalón). Leave empty to use their device location.')
        public String locationText;
        @InvocableVariable(label='Language' description='en for English, es for Spanish. Use the language the customer writes in.')
        public String language;
    }

    public class Response {
        @InvocableVariable(label='Message' description='The nearest branches with distance, address, hours, phone and map link, or what to ask the customer.')
        public String message;
        @InvocableVariable(label='Needs Location' description='True when the customer\'s location is unknown: ask them which city, municipality or neighbourhood they are in, then call again with it.')
        public Boolean needsLocation;
        @InvocableVariable(label='Branches' description='The nearest branches as cards (title, description, imageUrl, linkUrl): show them as a carousel of cards.')
        public List<OptimaBranchCard> branches;
        @InvocableVariable(label='Location Source' description='device (shared device location), text (place the customer typed), none or not_found.')
        public String locationSource;
    }

    @InvocableMethod(label='Find Nearest Optima Branch' description='Finds the Optima branches nearest to the customer, using their shared device location or a place they typed, with distance, address, hours, phone and map link.')
    public static List<Response> run(List<Request> requests) {
        List<Response> out = new List<Response>();
        for (Request req : requests) {
            Response res = new Response();
            System.debug(LoggingLevel.INFO, 'OptimaFindBranch input: session=' + req.messagingSessionId
                + ' location=' + req.locationText + ' language=' + req.language);
            try {
                OptimaBranchLocator.Result r = OptimaBranchLocator.find(req.messagingSessionId, req.locationText, req.language);
                res.message = r.message;
                res.needsLocation = r.needsLocation;
                res.locationSource = r.locationSource;
                res.branches = cards(r, req.language);
            } catch (Exception e) {
                res.message = 'Branch lookup failed: ' + e.getMessage() + '. Give the call center number (503) 2121-0606.';
                res.needsLocation = false;
                res.locationSource = OptimaBranchLocator.SOURCE_NONE;
            }
            out.add(res);
        }
        return out;
    }

    /** The branches of a result as cards for the chat carousel. */
    @TestVisible
    private static List<OptimaBranchCard> cards(OptimaBranchLocator.Result r, String language) {
        Boolean es = language != null && language.trim().toLowerCase().startsWith('es');
        List<OptimaBranchCard> out = new List<OptimaBranchCard>();
        for (OptimaBranchLocator.Nearby n : r.branches) {
            Optima_Branch__mdt b = n.branch;
            OptimaBranchCard c = new OptimaBranchCard();
            c.title = b.MasterLabel;
            List<String> parts = new List<String>();
            if (n.km != null) {
                parts.add((es ? 'Aprox. ' : 'About ') + n.km.format() + ' km');
            }
            if (String.isNotBlank(b.Address__c)) {
                parts.add(b.Address__c);
            }
            String hours = es ? b.Hours_ES__c : b.Hours_EN__c;
            if (String.isNotBlank(hours)) {
                parts.add(hours);
            }
            if (String.isNotBlank(b.Phone__c)) {
                parts.add((es ? 'Tel. ' : 'Phone ') + b.Phone__c);
            }
            c.description = String.join(parts, ' · ');
            c.imageUrl = b.Image_Url__c;
            c.linkUrl = 'https://www.google.com/maps/search/?api=1&query=' + b.Latitude__c + ',' + b.Longitude__c;
            c.linkTitle = es ? 'Ver en el mapa' : 'View on map';
            out.add(c);
        }
        return out;
    }
}