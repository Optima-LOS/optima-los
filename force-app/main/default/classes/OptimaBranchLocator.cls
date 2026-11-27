/**
 * Finds the Optima branches nearest to a website visitor for OptiVoice.
 *
 * Where the visitor is comes from, in this order:
 *   1. a place the visitor typed in the chat (city, municipality, department or neighbourhood), matched against
 *      the branches (Optima_Branch__mdt: name, municipality, department, search terms) and known places
 *      (Optima_Place__mdt: name, department, aliases); accents and case are ignored;
 *   2. the device location the browser shared when the chat started. The site sends it as hidden pre-chat fields,
 *      and the Optima Messaging Route flow stores it on MessagingSession.Customer_Latitude__c / Customer_Longitude__c.
 * With neither, the result asks the agent to ask the visitor where they are.
 *
 * A typed place wins over the device location, so "branches near Santa Ana" works from anywhere.
 */
public without sharing class OptimaBranchLocator {

    public static final Integer MAX_RESULTS = 3;
    public static final String SOURCE_DEVICE = 'device';
    public static final String SOURCE_TEXT = 'text';
    public static final String SOURCE_NONE = 'none';
    public static final String SOURCE_NOT_FOUND = 'not_found';

    // Rough box around El Salvador, to tell the visitor when their device seems to be elsewhere.
    private static final Decimal MIN_LAT = 12.9, MAX_LAT = 14.6, MIN_LNG = -90.3, MAX_LNG = -87.5;

    public class Result {
        public String message;
        public Boolean needsLocation = false;
        public String locationSource = SOURCE_NONE;
        public List<Nearby> branches = new List<Nearby>();
    }

    public class Nearby {
        public Optima_Branch__mdt branch;
        public Decimal km;
    }

    @TestVisible private static List<Optima_Branch__mdt> testBranches;
    @TestVisible private static List<Optima_Place__mdt> testPlaces;

    public static Result find(String messagingSessionId, String locationText, String language) {
        Boolean es = isSpanish(language);
        Result r = new Result();
        List<Optima_Branch__mdt> branches = branches();
        if (branches.isEmpty()) {
            r.message = es
                ? 'No hay agencias registradas en este momento. Llame al centro de atención (503) 2121-0606.'
                : 'No branches are set up right now. Please call the call center at (503) 2121-0606.';
            return r;
        }

        Location origin;
        String originName;
        if (String.isNotBlank(locationText)) {
            Match m = matchPlace(locationText, branches);
            if (m == null) {
                r.locationSource = SOURCE_NOT_FOUND;
                r.needsLocation = true;
                r.message = es
                    ? 'No reconozco el lugar "' + locationText.trim() + '". Pida al cliente su municipio o departamento en El Salvador (por ejemplo Santa Tecla o San Miguel).'
                    : 'I could not recognise the place "' + locationText.trim() + '". Ask the customer for their municipality or department in El Salvador (for example Santa Tecla or San Miguel).';
                return r;
            }
            origin = m.point;
            originName = m.name;
            r.locationSource = SOURCE_TEXT;
        } else {
            origin = deviceLocation(messagingSessionId);
            if (origin != null) {
                r.locationSource = SOURCE_DEVICE;
            }
        }

        if (origin == null) {
            r.needsLocation = true;
            r.message = es
                ? 'No se conoce la ubicación del cliente (no compartió la ubicación de su dispositivo). Pregúntele en qué ciudad, municipio o colonia se encuentra y vuelva a llamar a esta acción con ese lugar.'
                : 'The customer\'s location is not known (they did not share their device location). Ask which city, municipality or neighbourhood they are in, then call this action again with that place.';
            return r;
        }

        for (Optima_Branch__mdt b : branches) {
            Nearby n = new Nearby();
            n.branch = b;
            n.km = Decimal.valueOf(Location.getDistance(origin, Location.newInstance(b.Latitude__c, b.Longitude__c), 'km')).setScale(1);
            r.branches.add(n);
        }
        sortByDistance(r.branches);
        while (r.branches.size() > MAX_RESULTS) {
            r.branches.remove(r.branches.size() - 1);
        }
        r.message = format(r, originName, outsideElSalvador(origin), es);
        return r;
    }

    // ---------- location sources ----------

    /**
     * Device location stored on the chat's MessagingSession, or null.
     * Accepts the MessagingSession Id (Routable Id) and, because the agent sometimes passes another context Id,
     * also the Conversation Id or the MessagingEndUser Id (End User Id), using that visitor's latest session.
     */
    @TestVisible
    private static Location deviceLocation(String contextId) {
        Id recordId = asId(contextId);
        if (recordId == null) {
            return null;
        }
        Schema.SObjectType kind = recordId.getSObjectType();
        List<MessagingSession> sessions;
        if (kind == MessagingSession.SObjectType) {
            sessions = [SELECT Customer_Latitude__c, Customer_Longitude__c FROM MessagingSession
                WHERE Id = :recordId WITH SYSTEM_MODE LIMIT 1];
        } else if (kind == MessagingEndUser.SObjectType) {
            sessions = [SELECT Customer_Latitude__c, Customer_Longitude__c FROM MessagingSession
                WHERE MessagingEndUserId = :recordId WITH SYSTEM_MODE ORDER BY CreatedDate DESC LIMIT 1];
        } else if (kind == Conversation.SObjectType) {
            sessions = [SELECT Customer_Latitude__c, Customer_Longitude__c FROM MessagingSession
                WHERE ConversationId = :recordId WITH SYSTEM_MODE ORDER BY CreatedDate DESC LIMIT 1];
        } else {
            return null;
        }
        return sessions.isEmpty() ? null : toLocation(sessions[0].Customer_Latitude__c, sessions[0].Customer_Longitude__c);
    }

    @TestVisible
    private static Location toLocation(String lat, String lng) {
        try {
            Decimal la = Decimal.valueOf(lat.trim());
            Decimal lo = Decimal.valueOf(lng.trim());
            if (la < -90 || la > 90 || lo < -180 || lo > 180 || (la == 0 && lo == 0)) {
                return null;
            }
            return Location.newInstance(la, lo);
        } catch (Exception e) {
            return null; // blank or not a number
        }
    }

    private class Match {
        String name;
        Location point;
        Integer length;
    }

    /** The most specific (longest) branch or place name contained in what the visitor typed. */
    @TestVisible
    private static Match matchPlace(String text, List<Optima_Branch__mdt> branches) {
        String typed = ' ' + normalize(text) + ' ';
        Match best;
        for (Optima_Branch__mdt b : branches) {
            Location p = Location.newInstance(b.Latitude__c, b.Longitude__c);
            for (String term : terms(new List<String>{ b.MasterLabel, b.Municipality__c, b.Search_Terms__c })) {
                best = better(best, typed, term, b.MasterLabel, p);
            }
        }
        for (Optima_Place__mdt pl : places()) {
            Location p = Location.newInstance(pl.Latitude__c, pl.Longitude__c);
            for (String term : terms(new List<String>{ pl.MasterLabel, pl.Department__c, pl.Aliases__c })) {
                best = better(best, typed, term, pl.MasterLabel, p);
            }
        }
        return best;
    }

    private static Match better(Match best, String typed, String term, String name, Location p) {
        if (term.length() < 3 || !typed.contains(' ' + term + ' ')) {
            return best;
        }
        if (best != null && best.length >= term.length()) {
            return best;
        }
        Match m = new Match();
        m.name = name;
        m.point = p;
        m.length = term.length();
        return m;
    }

    private static List<String> terms(List<String> values) {
        List<String> out = new List<String>();
        for (String v : values) {
            if (String.isBlank(v)) {
                continue;
            }
            for (String part : v.split(',')) {
                String n = normalize(part);
                if (n.length() > 0) {
                    out.add(n);
                }
            }
        }
        return out;
    }

    /** Lower case, no accents, letters and digits separated by single spaces. */
    @TestVisible
    private static String normalize(String s) {
        if (s == null) {
            return '';
        }
        String t = s.toLowerCase();
        Map<String, String> plain = new Map<String, String>{
            'á' => 'a', 'à' => 'a', 'ä' => 'a', 'â' => 'a', 'é' => 'e', 'è' => 'e', 'ë' => 'e', 'ê' => 'e',
            'í' => 'i', 'ì' => 'i', 'ï' => 'i', 'î' => 'i', 'ó' => 'o', 'ò' => 'o', 'ö' => 'o', 'ô' => 'o',
            'ú' => 'u', 'ù' => 'u', 'ü' => 'u', 'û' => 'u', 'ñ' => 'n'
        };
        for (String k : plain.keySet()) {
            t = t.replace(k, plain.get(k));
        }
        return t.replaceAll('[^a-z0-9]+', ' ').trim();
    }

    // ---------- data ----------

    private static List<Optima_Branch__mdt> branches() {
        if (testBranches != null) {
            return testBranches;
        }
        return [
            SELECT MasterLabel, DeveloperName, Address__c, Municipality__c, Department__c, Latitude__c, Longitude__c,
                Phone__c, Hours_EN__c, Hours_ES__c, Search_Terms__c, Image_Url__c
            FROM Optima_Branch__mdt
            WHERE Active__c = TRUE AND Latitude__c != NULL AND Longitude__c != NULL
            ORDER BY MasterLabel
        ];
    }

    private static List<Optima_Place__mdt> places() {
        if (testPlaces != null) {
            return testPlaces;
        }
        return [SELECT MasterLabel, Department__c, Aliases__c, Latitude__c, Longitude__c FROM Optima_Place__mdt];
    }

    // ---------- output ----------

    private static void sortByDistance(List<Nearby> items) {
        for (Integer i = 1; i < items.size(); i++) {
            Nearby current = items[i];
            Integer j = i - 1;
            while (j >= 0 && items[j].km > current.km) {
                items[j + 1] = items[j];
                j--;
            }
            items[j + 1] = current;
        }
    }

    private static Boolean outsideElSalvador(Location p) {
        Decimal la = p.getLatitude(), lo = p.getLongitude();
        return la < MIN_LAT || la > MAX_LAT || lo < MIN_LNG || lo > MAX_LNG;
    }

    private static String format(Result r, String originName, Boolean outside, Boolean es) {
        List<String> lines = new List<String>();
        if (r.locationSource == SOURCE_DEVICE) {
            lines.add(es ? 'Agencias de Optima más cercanas a la ubicación de su dispositivo:' : 'Optima branches nearest to your device location:');
            if (outside) {
                lines.add(es ? '(Su ubicación parece estar fuera de El Salvador; nuestras agencias están en El Salvador.)'
                    : '(Your location seems to be outside El Salvador; our branches are in El Salvador.)');
            }
        } else {
            lines.add(es ? 'Agencias de Optima más cercanas a ' + originName + ':' : 'Optima branches nearest to ' + originName + ':');
        }
        Integer i = 1;
        for (Nearby n : r.branches) {
            Optima_Branch__mdt b = n.branch;
            String hours = es ? b.Hours_ES__c : b.Hours_EN__c;
            lines.add(i + '. ' + b.MasterLabel + ' (' + (es ? 'aprox. ' : 'about ') + n.km.format() + ' km)');
            if (String.isNotBlank(b.Address__c)) {
                lines.add('   ' + (es ? 'Dirección: ' : 'Address: ') + b.Address__c);
            }
            if (String.isNotBlank(hours)) {
                lines.add('   ' + (es ? 'Horario: ' : 'Hours: ') + hours);
            }
            if (String.isNotBlank(b.Phone__c)) {
                lines.add('   ' + (es ? 'Teléfono: ' : 'Phone: ') + b.Phone__c);
            }
            lines.add('   ' + (es ? 'Mapa: ' : 'Map: ') + 'https://www.google.com/maps/search/?api=1&query='
                + b.Latitude__c + ',' + b.Longitude__c);
            i++;
        }
        lines.add(es ? 'Las distancias son en línea recta.' : 'Distances are straight-line.');
        return String.join(lines, '\n');
    }

    private static Boolean isSpanish(String language) {
        return language != null && language.trim().toLowerCase().startsWith('es');
    }

    private static Id asId(String value) {
        if (String.isBlank(value)) {
            return null;
        }
        try {
            return Id.valueOf(value.trim());
        } catch (Exception e) {
            return null;
        }
    }
}