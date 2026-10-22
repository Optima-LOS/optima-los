/**
 * Optima LOS (internal Lightning app) i18n helpers.
 *
 * The internal app follows the signed-in user's Salesforce language (User.LanguageLocaleKey):
 * 'es' (any es_* variant) shows Spanish, everything else shows English. Each component keeps its
 * own EN/ES dictionary (e.g. `labels.js` in the bundle) and builds a translator with makeT().
 *
 * Staff-facing Spanish uses "usted" and El Salvador banking terms:
 * Solicitud, Solicitante, Oficial de crédito, Gerente de crédito, Documentos, Aprobar, Rechazar,
 * Solicitar más información, Pendiente de aprobación del gerente.
 */
import LANG from '@salesforce/i18n/lang';
import LOCALE from '@salesforce/i18n/locale';

export const lang = String(LANG || 'en').toLowerCase().startsWith('es') ? 'es' : 'en';
export const isSpanish = lang === 'es';

/** BCP-47 locale for Intl formatting. Spanish users get their own locale (es-SV); English keeps `fallback`. */
export function intlLocale(fallback = 'en-US') {
    if (!isSpanish) {
        return fallback;
    }
    const loc = String(LOCALE || 'es-SV').replace('_', '-');
    return loc.toLowerCase().startsWith('es') ? loc : 'es-SV';
}

export function format(template, values) {
    if (template == null) {
        return '';
    }
    return Object.keys(values || {}).reduce((text, key) => text.split(`{${key}}`).join(values[key] == null ? '' : values[key]), String(template));
}

/**
 * Builds a translator from { en: {...}, es: {...} }. Missing Spanish keys fall back to English, then to the key.
 * Usage: const t = makeT(LABELS); t('greeting', { name: 'Ana' })
 */
export function makeT(dict) {
    const en = (dict && dict.en) || {};
    const es = (dict && dict.es) || {};
    return (key, values) => {
        const template = isSpanish && es[key] != null ? es[key] : en[key] != null ? en[key] : key;
        return format(template, values);
    };
}

/** Choose between an English and a Spanish literal. */
export function pick(enText, esText) {
    return isSpanish && esText != null ? esText : enText;
}

/**
 * Spanish display labels for picklist / status API values used across the internal app.
 * API values stay in English (or whatever is stored); only the displayed label changes.
 */
const VALUE_ES = {
    // ApplicationForm.Status__c
    Registered: 'Registrada',
    'In Progress': 'En proceso',
    Submitted: 'Enviada',
    'Under Review': 'En revisión',
    'More Information Required': 'Se requiere más información',
    'Pending Manager Approval': 'Pendiente de aprobación del gerente',
    Approved: 'Aprobada',
    Rejected: 'Rechazada',
    // Application_Review__c.Action__c / Review_Stage__c
    'Approved for Manager Review': 'Aprobada para revisión del gerente',
    'Final Approval': 'Aprobación final',
    'Owner Changed': 'Cambio de responsable',
    'More Information Requested': 'Más información solicitada',
    'Loan Officer': 'Oficial de crédito',
    'Loan Manager': 'Gerente de crédito',
    // Document checklist item statuses
    Pending: 'Pendiente',
    New: 'Nuevo',
    Uploaded: 'Cargado',
    Received: 'Recibido',
    'Pending Review': 'Pendiente de revisión',
    Verified: 'Verificado',
    Accepted: 'Aceptado',
    Missing: 'Faltante',
    Waived: 'Exonerado',
    // Channel__c
    Website: 'Sitio web',
    Email: 'Correo electrónico',
    Phone: 'Teléfono',
    WalkIn: 'Visita en agencia',
    Campaign: 'Campaña',
    // Product types
    Savings: 'Ahorro',
    Loan: 'Préstamo',
    // Lead
    Open: 'Abierto',
    'Open - Not Contacted': 'Abierto - Sin contactar',
    'Working - Contacted': 'En gestión - Contactado',
    Working: 'En gestión',
    Contacted: 'Contactado',
    Qualified: 'Calificado',
    Unqualified: 'No calificado',
    'Closed - Converted': 'Cerrado - Convertido',
    'Closed - Not Converted': 'Cerrado - No convertido',
    Converted: 'Convertido',
    Nurturing: 'En seguimiento',
    Verde: 'Verde',
    Ambar: 'Ámbar',
    Rojo: 'Rojo',
    Recontactar_90: 'Recontactar en 90 días',
    Sin_Capacidad: 'Sin capacidad de pago',
    No_Contactable: 'No contactable',
    Ya_Tiene_Credito: 'Ya tiene crédito',
    Otro: 'Otro',
    Call_Center: 'Centro de llamadas',
    Web: 'Web',
    Feria: 'Feria',
    Slack: 'Slack',
    Portal: 'Portal',
    // Applicant
    Female: 'Femenino',
    Male: 'Masculino',
    Other: 'Otro',
    'Prefer not to say': 'Prefiere no decirlo',
    Single: 'Soltero(a)',
    Married: 'Casado(a)',
    'Common-law': 'Unión libre',
    Divorced: 'Divorciado(a)',
    Widowed: 'Viudo(a)',
    'Micro-business': 'Microempresa',
    'SME - Individual': 'Empresa - persona natural',
    'SME - Company': 'Empresa - persona jurídica',
    Individual: 'Persona',
    // Tasks
    'Not Started': 'No iniciada',
    Completed: 'Completada',
    High: 'Alta',
    Normal: 'Normal',
    Low: 'Baja',
    // Generic
    Active: 'Activo',
    Inactive: 'Inactivo',
    Yes: 'Sí',
    No: 'No',
    Required: 'Obligatorio',
    Optional: 'Opcional'
};

/** Display label for a stored picklist/status value in the user's language. */
export function valueLabel(value) {
    if (value == null || value === '') {
        return value;
    }
    return isSpanish && VALUE_ES[value] != null ? VALUE_ES[value] : value;
}

/** Alias kept for readability where the value is an application status. */
export const statusLabel = valueLabel;

/** Locale-aware currency formatting (USD). */
export function formatMoney(value, options = {}, fallbackLocale = 'en-US') {
    return new Intl.NumberFormat(intlLocale(fallbackLocale), {
        style: 'currency',
        currency: 'USD',
        maximumFractionDigits: 0,
        ...options
    }).format(value || 0);
}

/** Locale-aware date formatting. */
export function formatDate(value, options = { day: 'numeric', month: 'short', year: 'numeric' }, fallbackLocale = 'en-GB') {
    if (value == null || value === '') {
        return '';
    }
    const d = value instanceof Date ? value : new Date(value);
    if (isNaN(d.getTime())) {
        return String(value);
    }
    return new Intl.DateTimeFormat(intlLocale(fallbackLocale), options).format(d);
}
