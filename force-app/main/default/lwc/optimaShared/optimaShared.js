/**
 * Shared helpers for Optima guest-portal components: asset URLs, site navigation,
 * formatting and server-error decoding.
 */
import OPTIMA_ASSETS from '@salesforce/resourceUrl/OptimaAssets';
import basePath from '@salesforce/community/basePath';
import { LABELS } from 'c/optimaI18n';

export const MAX_FILE_MB = 2;
export const LOGO = `${OPTIMA_ASSETS}/img/optima-sac.png`;

/**
 * Which photo set the portal shows. Both live in the OptimaAssets static resource:
 *   'stock'    - royalty-free Unsplash photos in img/stock/ (credits in img/stock/CREDITS.txt)
 *   'official' - the original photos from optima.com.sv in img/
 * Switching back to Optima's own photos is just setting this to 'official' and redeploying.
 * The logo and the SSF/IGD badges are always the official ones.
 */
export const IMAGE_SET = 'stock';

const STOCK_IMAGES = {
    'img/c_negocios_trabajo.jpg': 'img/stock/working-capital.jpg',
    'img/c_negocios_activos.jpg': 'img/stock/asset-acquisition.jpg',
    'img/c_negocios_temporada.jpg': 'img/stock/seasonal.jpg',
    'img/c_personales_vivienda.jpg': 'img/stock/home-improvement.jpg',
    'img/cuenta-electronica.png': 'img/stock/savings.jpg',
    'img/f_cre_persona.jpg': 'img/stock/resume.jpg',
    'img/f_cre_negocios.jpg': 'img/stock/working-capital.jpg',
    'img/f_cre_empresa.jpg': 'img/stock/asset-acquisition.jpg'
};
const STOCK_HERO = 'img/stock/hero-shop-owner.jpg';
const DEFAULT_HERO = 'img/c_negocios_trabajo.jpg';

export function asset(path) {
    if (!path) {
        return '';
    }
    let clean = path.replace(/^\/+/, '');
    if (IMAGE_SET === 'stock' && STOCK_IMAGES[clean]) {
        clean = STOCK_IMAGES[clean];
    }
    return `${OPTIMA_ASSETS}/${clean}`;
}

/** Home hero gets its own stock photo so it doesn't repeat the working-capital product card. */
export function heroAsset(path) {
    const clean = (path || DEFAULT_HERO).replace(/^\/+/, '');
    if (IMAGE_SET === 'stock' && clean === DEFAULT_HERO) {
        return `${OPTIMA_ASSETS}/${STOCK_HERO}`;
    }
    return asset(clean);
}

/** Absolute origin + site base path, sent to Apex so emailed links point back to this site. */
export function siteRootUrl() {
    return `${window.location.origin}${basePath || ''}`;
}

// Builder stores property values when a component is dropped; map the original default paths
// to the site's real pages so already-placed components link correctly without re-editing.
const LEGACY_PATHS = {
    '/register': '/registration',
    '/resume': '/resumeapplication',
    '/application': '/applicationform'
};

/** Maps the original default paths to the site's real pages (also used for paths sent to Apex). */
export function resolvePath(path) {
    const target = path || '/';
    return LEGACY_PATHS[target.trim().toLowerCase()] || target;
}

export function siteUrl(path, params) {
    let target = resolvePath(path);
    if (!/^https?:\/\//i.test(target)) {
        const base = (basePath || '').replace(/\/+$/, '');
        target = `${base}/${target.replace(/^\/+/, '')}`;
    }
    const query = new URLSearchParams();
    Object.keys(params || {}).forEach((key) => {
        if (params[key] !== undefined && params[key] !== null && params[key] !== '') {
            query.set(key, params[key]);
        }
    });
    const qs = query.toString();
    if (!qs) {
        return target;
    }
    return `${target}${target.includes('?') ? '&' : '?'}${qs}`;
}

export function navigate(path, params) {
    window.location.assign(siteUrl(path, params));
}

export function getParam(name) {
    try {
        return new URLSearchParams(window.location.search).get(name);
    } catch (e) {
        return null;
    }
}

export function formatCurrency(value, lang, decimals = 0) {
    if (value === null || value === undefined || value === '') {
        return '';
    }
    return new Intl.NumberFormat(lang === 'es' ? 'es-SV' : 'en-US', {
        style: 'currency',
        currency: 'USD',
        minimumFractionDigits: decimals,
        maximumFractionDigits: decimals
    }).format(Number(value));
}

export function formatDate(isoValue, lang) {
    if (!isoValue) {
        return '';
    }
    const date = new Date(isoValue);
    if (Number.isNaN(date.getTime())) {
        return isoValue;
    }
    return new Intl.DateTimeFormat(lang === 'es' ? 'es-SV' : 'en-US', { dateStyle: 'long' }).format(date);
}

/** Flattens a ProductDTO into display-ready values for the current language. */
export function localizeProduct(product, lang) {
    if (!product) {
        return null;
    }
    const es = lang === 'es';
    const L = LABELS[lang] || LABELS.en;
    const isLoan = product.productType === 'Loan';
    const hasMax = product.maxAmount !== null && product.maxAmount !== undefined;
    let amountLabel;
    if (isLoan && hasMax) {
        amountLabel = L.amountFromTo.replace('{min}', formatCurrency(product.minAmount, lang)).replace('{max}', formatCurrency(product.maxAmount, lang));
    } else {
        amountLabel = formatCurrency(product.minAmount, lang, 2);
    }
    const hasTerm = product.minTerm !== null && product.minTerm !== undefined && product.maxTerm;
    return {
        code: product.code,
        isLoan,
        isSavings: !isLoan,
        typeLabel: isLoan ? L.loan : L.savings,
        categoryLabel: product.category === 'Business' ? L.business : L.personal,
        name: es ? product.nameEs : product.nameEn,
        tagline: es ? product.taglineEs : product.taglineEn,
        description: es ? product.descriptionEs : product.descriptionEn,
        features: (es ? product.featuresEs : product.featuresEn) || [],
        requirements: (es ? product.requirementsEs : product.requirementsEn) || [],
        minAmount: product.minAmount,
        maxAmount: product.maxAmount,
        minTerm: product.minTerm,
        maxTerm: product.maxTerm,
        minAge: product.minAge,
        image: asset(product.imagePath),
        amountCaption: isLoan ? L.amount : L.minimumOpening,
        amountLabel,
        hasTerm: Boolean(hasTerm),
        termLabel: hasTerm ? L.termRange.replace('{min}', product.minTerm).replace('{max}', product.maxTerm) : ''
    };
}

/** Apex throws AuraHandledException with a code (e.g. INVALID_LINK); map it to a message. */
export function errorCode(error) {
    const message = error && error.body && error.body.message ? error.body.message : error && error.message;
    if (message && /^[A-Z_]+$/.test(message.trim())) {
        return message.trim();
    }
    return 'GENERIC_ERROR';
}

export function errorMessage(error, lang) {
    const L = LABELS[lang] || LABELS.en;
    return L[errorCode(error)] || L.GENERIC_ERROR;
}

/** Message for a failed OtpVerifyResult (success=false, errorCode, attemptsRemaining). */
export function otpErrorMessage(result, lang) {
    const L = LABELS[lang] || LABELS.en;
    const base = L[result && result.errorCode] || L.INVALID_CODE;
    if (result && result.errorCode === 'INVALID_CODE' && result.attemptsRemaining > 0) {
        return `${base} ${L.attemptsLeft.replace('{n}', result.attemptsRemaining)}`;
    }
    return base;
}

export const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;
/** Generic ID number (SSN, national ID, passport): 4-20 letters, digits, spaces or hyphens. */
export const DUI_PATTERN = /^[A-Z0-9][A-Z0-9 -]{3,19}$/;

/** While typing: upper-case and drop characters an ID number can't contain. */
export function normalizeDui(value) {
    return (value || '').toUpperCase().replace(/[^A-Z0-9 -]/g, '').slice(0, 20);
}

/** While typing: keep digits, spaces, - . ( ) and a single leading +. */
export function normalizePhone(value) {
    const text = (value || '').replace(/[^\d\s\-.()+]/g, '');
    const leadingPlus = text.trimStart().startsWith('+');
    return (leadingPlus ? '+' : '') + text.replace(/\+/g, '').trimStart().slice(0, 25);
}

/** Any phone number with 7-15 digits (E.164 maximum), optional leading +. */
export function isValidPhone(value) {
    const text = (value || '').trim();
    if (!/^\+?[\d\s\-.()]+$/.test(text)) {
        return false;
    }
    const digits = text.replace(/\D/g, '').length;
    return digits >= 7 && digits <= 15;
}

export function ageFrom(isoDate) {
    if (!isoDate) {
        return null;
    }
    const dob = new Date(`${isoDate}T00:00:00`);
    if (Number.isNaN(dob.getTime())) {
        return null;
    }
    const now = new Date();
    let age = now.getFullYear() - dob.getFullYear();
    const monthDiff = now.getMonth() - dob.getMonth();
    if (monthDiff < 0 || (monthDiff === 0 && now.getDate() < dob.getDate())) {
        age -= 1;
    }
    return age;
}

export function maskEmail(email) {
    if (!email || !email.includes('@')) {
        return email || '';
    }
    const [user, domain] = email.split('@');
    return `${user.slice(0, 2)}${'*'.repeat(Math.max(user.length - 2, 3))}@${domain}`;
}