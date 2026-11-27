/**
 * Language helper for messages Apex returns to the INTERNAL Optima LOS screens (LWCs used by loan
 * officers and managers). Follows the running user's Salesforce language: any es_* language gets
 * Spanish, everything else English.
 *
 * Only use this on paths that end in an internal Lightning page. Slack and the public website
 * have their own language handling (OptimaCopilotSummary, OptimaPortalService) and must not call it.
 */
public with sharing class OptimaLosI18n {
    @TestVisible
    private static String languageOverride;

    public static Boolean isSpanish() {
        String lang = languageOverride != null ? languageOverride : UserInfo.getLanguage();
        return lang != null && lang.toLowerCase().startsWith('es');
    }

    /** Returns the Spanish text for Spanish users, otherwise the English text. */
    public static String t(String english, String spanish) {
        return isSpanish() && spanish != null ? spanish : english;
    }

    /** Product name for the user: the product's Spanish name for Spanish users, when it has one. */
    public static String productName(String english, String spanish) {
        return isSpanish() && String.isNotBlank(spanish) ? spanish : english;
    }

    /** t() plus {0}, {1}… substitution (String.format semantics; single quotes are kept as typed). */
    public static String t(String english, String spanish, List<Object> args) {
        String template = t(english, spanish);
        if (args == null || args.isEmpty()) {
            return template;
        }
        return String.format(template.replace('\'', '\'\''), args);
    }

    private static final Map<String, String> VALUE_ES = new Map<String, String>{
        'Registered' => 'Registrada',
        'In Progress' => 'En proceso',
        'Submitted' => 'Enviada',
        'Under Review' => 'En revisión',
        'More Information Required' => 'Se requiere más información',
        'Pending Manager Approval' => 'Pendiente de aprobación del gerente',
        'Approved' => 'Aprobada',
        'Rejected' => 'Rechazada',
        'Approved for Manager Review' => 'Aprobada para revisión del gerente',
        'Final Approval' => 'Aprobación final',
        'Owner Changed' => 'Cambio de responsable',
        'More Information Requested' => 'Más información solicitada',
        'Loan Officer' => 'Oficial de crédito',
        'Loan Manager' => 'Gerente de crédito',
        'Pending' => 'Pendiente',
        'Uploaded' => 'Cargado',
        'Verified' => 'Verificado'
    };

    /** Spanish display label for a stored status / picklist value (unchanged for English users). */
    public static String valueLabel(String value) {
        if (String.isBlank(value) || !isSpanish()) {
            return value;
        }
        return VALUE_ES.containsKey(value) ? VALUE_ES.get(value) : value;
    }
}