/**
 * Optima portal i18n: EN/ES dictionary plus a tiny language store shared by every
 * Optima component on the page (persisted in localStorage, broadcast via a window event).
 */
const STORAGE_KEY = 'optima.lang';
const CHANGE_EVENT = 'optimalangchange';
const DEFAULT_LANG = 'en';
const SUPPORTED = ['en', 'es'];

let currentLang;

function safeStorageGet() {
    try {
        return window.localStorage.getItem(STORAGE_KEY);
    } catch (e) {
        return null;
    }
}

function safeStorageSet(lang) {
    try {
        window.localStorage.setItem(STORAGE_KEY, lang);
    } catch (e) {
        // storage blocked (private mode) - language still works for this page view
    }
}

function langFromUrl() {
    try {
        const value = new URLSearchParams(window.location.search).get('lang');
        return value && SUPPORTED.includes(value.toLowerCase()) ? value.toLowerCase() : null;
    } catch (e) {
        return null;
    }
}

export function getLang() {
    if (!currentLang) {
        const fromUrl = langFromUrl();
        if (fromUrl) {
            safeStorageSet(fromUrl);
        }
        const stored = safeStorageGet();
        currentLang = fromUrl || (SUPPORTED.includes(stored) ? stored : DEFAULT_LANG);
    }
    return currentLang;
}

export function setLang(lang) {
    const next = SUPPORTED.includes(lang) ? lang : DEFAULT_LANG;
    currentLang = next;
    safeStorageSet(next);
    try {
        document.documentElement.setAttribute('lang', next);
    } catch (e) {
        // ignore
    }
    window.dispatchEvent(new CustomEvent(CHANGE_EVENT, { detail: { lang: next } }));
}

export function subscribe(callback) {
    const handler = (event) => callback(event.detail.lang);
    window.addEventListener(CHANGE_EVENT, handler);
    return () => window.removeEventListener(CHANGE_EVENT, handler);
}

/*
 * Spanish read-aloud voice for the Opti chat, chosen in the header when the site is in Spanish.
 * 'standard' = the original read-aloud behaviour (unchanged); 'latam' = a Latin American Spanish voice.
 * The header (site page) saves the choice and the chat bubble (chat window, same web address) reads it
 * fresh on every click. The site page runs Lightning Locker, which saves keys as 'LSKey[c]<key>', so both
 * spellings are read, then a cookie as a last resort.
 */
export const ES_VOICE_STANDARD = 'standard';
export const ES_VOICE_LATAM = 'latam';
const ES_VOICES = [ES_VOICE_STANDARD, ES_VOICE_LATAM];
const ES_VOICE_KEY = 'optima.esVoice';
const ES_VOICE_COOKIE = 'optima_es_voice';
const ES_VOICE_EVENT = 'optimaesvoicechange';

function readStored(key) {
    try {
        return window.localStorage.getItem(key);
    } catch (e) {
        return null;
    }
}

function readCookie(name) {
    try {
        const match = document.cookie.split(';').map((part) => part.trim()).find((part) => part.startsWith(name + '='));
        return match ? match.slice(name.length + 1) : null;
    } catch (e) {
        return null;
    }
}

export function getSpanishVoice() {
    const saved = [readStored(ES_VOICE_KEY), readStored('LSKey[c]' + ES_VOICE_KEY), readCookie(ES_VOICE_COOKIE)];
    return saved.find((value) => ES_VOICES.includes(value)) || ES_VOICE_STANDARD;
}

export function setSpanishVoice(value) {
    const next = ES_VOICES.includes(value) ? value : ES_VOICE_STANDARD;
    try {
        window.localStorage.setItem(ES_VOICE_KEY, next);
    } catch (e) {
        // storage blocked (private mode) - the cookie below still carries the choice
    }
    try {
        document.cookie = `${ES_VOICE_COOKIE}=${next}; path=/; max-age=31536000; SameSite=Lax; Secure`;
    } catch (e) {
        // ignore
    }
    window.dispatchEvent(new CustomEvent(ES_VOICE_EVENT, { detail: { voice: next } }));
}

export function subscribeSpanishVoice(callback) {
    const handler = (event) => callback(event.detail.voice);
    window.addEventListener(ES_VOICE_EVENT, handler);
    return () => window.removeEventListener(ES_VOICE_EVENT, handler);
}

export function format(template, values) {
    if (!template) {
        return '';
    }
    return Object.keys(values || {}).reduce((text, key) => text.split(`{${key}}`).join(values[key]), template);
}

const EN = {
    // header / footer
    navHome: 'Home',
    navProducts: 'Products',
    navResume: 'Resume application',
    navExistingCustomer: 'Login as existing customer',
    applyNow: 'Apply now',
    menu: 'Menu',
    switchLanguage: 'Cambiar a español',
    esVoiceLabel: 'Spanish voice for read aloud',
    esVoiceStandard: 'Spanish',
    esVoiceLatam: 'Latin American Spanish',
    footerTagline: 'Financial products and services for micro, small and medium businesses in El Salvador.',
    footerContact: 'Contact us',
    footerCallCenter: 'Call center',
    footerOffice: 'Head office',
    footerOfficeAddress: '75 Avenida Norte y 9a Calle Pte. N° 536, Colonia Escalón, San Salvador',
    footerHours: 'Branches: Mon–Fri 8:30 am – 4:30 pm · Sat 8:30 am – 12:00 pm',
    footerSupervised: 'Authorized and supervised',
    footerSupervisedText: 'Authorized by the Superintendencia del Sistema Financiero. Savings and deposits backed by the Instituto de Garantía de Depósitos (IGD).',
    footerQuickLinks: 'Quick links',
    footerRights: 'Sociedad de Ahorro y Crédito Optima S.A. All rights reserved.',

    // home
    heroEyebrow: 'Digital banking for entrepreneurs',
    heroTitle: 'Your business grows when you have the right partner',
    heroSubtitle: 'Apply online for savings and credit products designed for micro and small businesses in El Salvador. Simple, secure and from wherever you are.',
    heroPrimary: 'Start my application',
    heroSecondary: 'Explore products',
    heroBadgeOnline: '100% online application',
    heroBadgeAdvice: 'Personalized advice',
    heroBadgeIgd: 'Deposits backed by IGD',
    heroCardTitle: 'Your application, step by step',
    heroCardStep1: 'Register in 2 minutes',
    heroCardStep2: 'Get your secure link by email',
    heroCardStep3: 'Upload your documents',
    whyTitle: 'Why Optima?',
    whySubtitle: 'Financial solutions made for people who build El Salvador every day.',
    why1Title: 'Apply in minutes',
    why1Text: 'Register with your basic details and continue anytime from the secure link we email you.',
    why2Title: 'Personalized advice',
    why2Text: 'Our advisors accompany you at every step, from your application to your first payment.',
    why3Title: 'Safe and supervised',
    why3Text: 'Authorized by the Superintendencia del Sistema Financiero, with deposits backed by the IGD.',
    why4Title: 'Built for entrepreneurs',
    why4Text: 'Savings and credit for micro, small and medium businesses and their families.',
    productsEyebrow: 'Products',
    productsTitle: 'Find the right product for you',
    productsSubtitle: 'Save with confidence or finance the next step of your business.',
    filterAll: 'All',
    filterSavings: 'Savings',
    filterLoans: 'Loans',
    savings: 'Savings',
    loan: 'Loan',
    business: 'Business',
    personal: 'Personal',
    amountFromTo: '{min} – {max}',
    minimumOpening: 'Minimum opening',
    amount: 'Amount',
    term: 'Term',
    months: 'months',
    termRange: '{min} – {max} months',

    // EMI calculator
    navCalculator: 'Calculator',
    calcEyebrow: 'Loan calculator',
    calcTitle: 'Estimate your monthly payment',
    calcSubtitle: 'Adjust the amount, rate and term to see what your loan could cost before you apply.',
    calcProduct: 'Loan product',
    calcCustom: 'Custom amount',
    calcAmount: 'Loan amount',
    calcRate: 'Interest rate (per year)',
    calcTerm: 'Term',
    calcMonthsShort: '{n} mo',
    calcMonthly: 'Monthly payment (EMI)',
    calcSummary: '{amount} over {n} months at {rate}% per year',
    calcPrincipal: 'Principal',
    calcInterest: 'Total interest',
    calcTotal: 'Total payable',
    calcApply: 'Apply for this loan',
    calcDisclaimer: 'Estimate only, using a fixed rate and equal monthly payments. Your final rate and payment depend on credit evaluation.',
    calcShowSchedule: 'Show yearly breakdown',
    calcHideSchedule: 'Hide yearly breakdown',
    calcYear: 'Year',
    calcPrincipalPaid: 'Principal paid',
    calcInterestPaid: 'Interest paid',
    calcBalance: 'Remaining balance',
    viewDetails: 'View details',
    apply: 'Apply',
    howEyebrow: 'How it works',
    howTitle: 'Three simple steps',
    how1Title: 'Register',
    how1Text: 'Choose a product and share your basic details.',
    how2Title: 'Check your email',
    how2Text: 'We send you a secure link and your application number.',
    how3Title: 'Complete your application',
    how3Text: 'Add your personal information, upload your documents and submit.',
    resumeBandTitle: 'Already started an application?',
    resumeBandText: 'Enter your email and application number and we will send you a new secure link.',
    resumeBandButton: 'Resume my application',
    loadingProducts: 'Loading products…',

    // product detail
    backToProducts: 'All products',
    applyForProduct: 'Apply for this product',
    benefitsTitle: 'What you get',
    requirementsTitle: 'Requirements',
    minimumAge: 'Minimum age',
    years: 'years',
    readyTitle: 'Ready to start?',
    readyText: 'Register in minutes and finish your application from the link we send to your email.',
    productNotFound: 'We could not find this product.',

    // registration
    regEyebrow: 'New application',
    regTitle: 'Let’s get started',
    regSubtitle: 'Tell us a little about you. We will email you a secure link to complete your application.',
    regStepProduct: 'Choose your product',
    regStepAbout: 'About you',
    regStepRequest: 'Your request',
    firstName: 'First name',
    lastName: 'Last name',
    email: 'Email',
    mobilePhone: 'Mobile phone',
    dui: 'DUI',
    duiHint: 'Your Documento Único de Identidad: 8 digits, a hyphen and 1 digit (00000000-0).',
    dateOfBirth: 'Date of birth',
    requestedAmount: 'Amount requested (USD)',
    termMonths: 'Term (months)',
    loanPurpose: 'What will you use it for?',
    loanPurposePlaceholder: 'E.g. buy inventory for the holiday season',
    initialDeposit: 'Initial deposit (USD)',
    optional: 'optional',
    consentText: 'I authorize Optima to process my personal data to evaluate this application and to contact me about it.',
    submitRegistration: 'Create my application',
    submitting: 'Sending…',
    whatYouNeed: 'Have these ready',
    needDui: 'Your DUI (front and back)',
    needAddress: 'A recent water or electricity bill',
    needIncome: 'Proof of income or sales (loans)',
    secureNote: 'Your information travels encrypted and is only used for your application.',
    successTitle: 'Check your email!',
    successText: 'We sent a secure link to {email}. Open it to complete your application.',
    successTextNoEmail: 'Your application was created, but we could not send the email right now. Use “Resume application” to receive your link.',
    applicationNumber: 'Application number',
    successNext: 'What happens next?',
    successNext1: 'Open the email from Optima and select “Continue my application”.',
    successNext2: 'Complete your personal information.',
    successNext3: 'Upload your documents and submit.',
    didntGetEmail: 'Didn’t get the email?',
    backHome: 'Back to home',
    selectProductFirst: 'Select a product to continue.',

    // resume
    resumeEyebrow: 'Resume application',
    resumeTitle: 'Continue where you left off',
    resumeSubtitle: 'Enter the email you registered with and your application number. We will send you a new secure link.',
    applicationNumberPlaceholder: 'AF-00001001',
    applicationNumberHint: 'You can find it in the email we sent when you registered.',
    sendLink: 'Send me a new link',
    resumeSuccessTitle: 'Check your inbox',
    resumeSuccessText: 'If the details match an open application, we have sent a new secure link to {email}. Remember to check your spam folder.',
    resumeAgain: 'Use different details',
    noApplication: 'Don’t have an application yet?',
    startNew: 'Start a new one',

    // application form
    appEyebrow: 'Your application',
    appLoading: 'Loading your application…',
    stepPersonal: 'Personal information',
    stepDocuments: 'Documents',
    stepReview: 'Review & submit',
    summaryTitle: 'Application summary',
    product: 'Product',
    status: 'Status',
    applicant: 'Applicant',
    secIdentity: 'Identity',
    secContact: 'Contact',
    secAddress: 'Address',
    secEmployment: 'Your business & income',
    nit: 'NIT',
    nitHint: 'Your DUI number (00000000-0) or the 14-digit NIT (0000-000000-000-0).',
    gender: 'Gender',
    maritalStatus: 'Marital status',
    nationality: 'Nationality',
    addressLine: 'Address',
    addressPlaceholder: 'Street, number, neighborhood',
    department: 'Department',
    municipality: 'Municipality',
    occupation: 'Economic activity',
    occupationPlaceholder: 'e.g. grocery store, tailoring, transport',
    employmentType: 'Customer type',
    employerName: 'Business or company name',
    monthlyIncome: 'Monthly sales or income (USD)',
    yearsInBusiness: 'Years in business',
    select: 'Select…',
    emailLocked: 'Your email identifies your application and cannot be changed here.',
    fromRegistration: 'From your registration.',
    saveContinue: 'Save and continue',
    saving: 'Saving…',
    back: 'Back',
    continueReview: 'Continue to review',
    docsTitle: 'Upload your documents (KYC)',
    docsSubtitle: 'Each document shows the formats and file sizes it accepts. Photos are optimized automatically — take them in good light.',
    required: 'Required',
    upload: 'Upload',
    remove: 'Remove',
    removing: 'Removing…',
    uploading: 'Uploading…',
    fileRange: '{min} – {max}',
    fileUpTo: 'up to {max}',
    fileImage: '({formats}): {range}',
    filePdf: 'PDF: {range}',
    docsProgress: '{done} of {total} required documents uploaded',
    reviewTitle: 'Review and submit',
    reviewSubtitle: 'Check your information before sending your application.',
    edit: 'Edit',
    declaration: 'I declare that the information provided is true and complete, and I authorize Optima to verify it.',
    submitApplication: 'Submit application',
    missingItems: 'Before submitting, please complete:',
    missingPersonal: 'Your personal information',
    missingRequest: 'Your request (amount and term)',
    viewProductDetails: 'View product details',
    missingDocument: 'Document: {name}',
    submittedTitle: 'Application submitted!',
    submittedText: 'Thank you, {name}. Our team will review your application {number} and contact you soon.',
    submittedOn: 'Submitted on',
    invalidLinkTitle: 'This link is no longer valid',
    invalidLinkText: 'For your security, application links expire. Request a new one and we will send it to your email.',
    requestNewLink: 'Request a new link',
    statusRegistered: 'Registered',
    statusInProgress: 'In progress',
    statusSubmitted: 'Submitted',
    statusUnderReview: 'Under review',
    statusMoreInfo: 'More information needed',
    moreInfoTitle: 'Optima needs a little more information',
    moreInfoText: 'Please update your application below and send it again. Everything else you entered is saved.',
    moreInfoDocs: 'Documents to upload again',
    docReason: 'Reason',
    statusApproved: 'Approved',
    statusRejected: 'Rejected',
    docPending: 'Pending',
    docUploaded: 'Uploaded',
    docVerified: 'Verified',
    docRejected: 'Rejected',

    // one-time code (OTP)
    otpTitle: 'Verify your email',
    otpSubtitle: 'Enter the {length}-digit code we sent to {email}.',
    otpResumeSubtitle: 'If the details match an open application, we sent a {length}-digit code to {email}.',
    otpCodeLabel: 'Verification code',
    otpDigit: 'Digit {n}',
    otpNote: 'We will email you a verification code to confirm it’s you.',
    verify: 'Verify and continue',
    verifying: 'Verifying…',
    resendCode: 'Resend code',
    resending: 'Sending…',
    resendIn: 'Resend code in {time}',
    codeExpiresIn: 'Code expires in {time}',
    codeExpiredHint: 'Your code expired. Request a new one.',
    changeDetails: 'Change my details',
    otpSpamHint: 'Can’t find it? Check your spam or promotions folder.',
    attemptsLeft: '{n} attempts left.',
    codeResent: 'We sent you a new code.',
    sendCode: 'Send me a code',
    continueApplication: 'Continue my application',
    verifiedTitle: 'Your email is verified!',
    verifiedText: 'Your application {number} is ready. Continue now, or use the link we emailed you to come back later.',
    openingApplication: 'Opening your application…',
    resumeSubtitleOtp: 'Enter the email you registered with and your application number. We will send you a verification code.',

    // existing customer
    existingFoundTitle: 'Welcome back! You’re already an Optima customer',
    existingFoundText: 'We found this email in our records, so you don’t need to register again. Just verify your identity with your email and DUI, and we’ll start your new application with your details already filled in.',
    existingContinue: 'Verify and continue',
    close: 'Close',
    existingEyebrow: 'Existing customer',
    existingTitle: 'Welcome back',
    existingSubtitle: 'Enter your email and DUI. We will send you a verification code and prefill your new application with your details.',
    existingProduct: 'Product you want to apply for',
    existingProductPlaceholder: 'Select a product',
    existingNotCustomer: 'Not a customer yet?',
    existingRegister: 'Register here',
    otpExistingSubtitle: 'If the details match a customer, we sent a {length}-digit code to {email}.',
    preparingApplication: 'Preparing your application…',

    // validation + server errors
    OTP_REQUIRED: 'Please verify your email to continue.',
    INVALID_CODE: 'The code is incorrect.',
    CODE_EXPIRED: 'This code has expired. Request a new one.',
    TOO_MANY_ATTEMPTS: 'Too many incorrect attempts. Request a new code.',
    RESEND_LIMIT: 'You have reached the limit of codes. Please start again in a few minutes.',
    RESEND_TOO_SOON: 'Please wait a moment before requesting another code.',
    OTP_SEND_FAILED: 'We couldn’t send the code right now. Please try again later.',
    errRequired: 'This field is required.',
    errEmail: 'Enter a valid email address.',
    errDui: 'Enter the DUI in the format 00000000-0.',
    errPhone: 'Enter an El Salvador number: 8 digits starting with 2, 6 or 7.',
    errNit: 'Enter the NIT as 00000000-0 (DUI) or 0000-000000-000-0.',
    errAmount: 'Enter an amount between {min} and {max}.',
    errAmountMin: 'The minimum is {min}.',
    errTerm: 'Enter a term between {min} and {max} months.',
    errAge: 'You must be at least {age} years old to apply. Check your date of birth.',
    errConsent: 'Please accept to continue.',
    errFix: 'Please review the highlighted fields.',
    errFileType: '“{name}” is not a supported file type. Upload a PDF, JPG or PNG file.',
    errFileSize: '“{name}” is larger than {size} MB. Choose a smaller file.',
    errPdfSize: '“{name}” is larger than {size}, the limit for PDF files. Compress it or upload a photo (JPG or PNG) instead.',
    errEmptyFile: '“{name}” is empty (0 bytes). Choose another file.',
    errFormatNotAllowed: '“{name}” is not an accepted format for this document. Upload {formats}.',
    errTooSmall: '“{name}” is too small ({size}). The minimum for this document is {min}.',
    errTooLarge: '“{name}” is too large ({size}). The maximum for this document is {max}.',
    errTotalSize: '“{name}” does not fit: your application already uses {used} of the {total} allowed for all documents. Remove a file or choose a smaller one.',
    REQUIRED_FIELDS: 'Please complete all required fields.',
    INVALID_EMAIL: 'Enter a valid email address.',
    INVALID_DUI: 'Enter the DUI in the format 00000000-0.',
    INVALID_PHONE: 'Enter an El Salvador number: 8 digits starting with 2, 6 or 7.',
    INVALID_NIT: 'Enter the NIT as 00000000-0 (DUI) or 0000-000000-000-0.',
    UNDERAGE: 'You do not meet the minimum age to apply (18 years or older).',
    INVALID_PRODUCT: 'This product is not available.',
    AMOUNT_OUT_OF_RANGE: 'The amount is outside the range for this product.',
    TERM_OUT_OF_RANGE: 'The term is outside the range for this product.',
    CONSENT_REQUIRED: 'Please accept the data processing authorization.',
    INVALID_LINK: 'This link is not valid.',
    LINK_EXPIRED: 'This link has expired.',
    ALREADY_SUBMITTED: 'This application was already submitted.',
    FILE_TOO_LARGE: 'The file is too large.',
    INVALID_FILE_TYPE: 'This file format is not accepted for this document.',
    EMPTY_FILE: 'The file is empty. Choose another file.',
    FILE_TOO_SMALL: 'The file is smaller than the minimum size for this document.',
    TOTAL_SIZE_EXCEEDED: 'Your documents would exceed the 100 MB total allowed. Remove a file or choose a smaller one.',
    PERSONAL_INFO_INCOMPLETE: 'Please complete your personal information.',
    DOCUMENTS_MISSING: 'Please upload all required documents.',
    DOCUMENT_LOCKED: 'This document has already been verified and can no longer be changed.',
    DECLARATION_REQUIRED: 'Please accept the declaration.',
    REQUEST_INCOMPLETE: 'Please enter the amount and term of your loan.',
    EXISTING_CUSTOMER: 'This email already belongs to an Optima customer.',
    CUSTOMER_NOT_FOUND: 'We could not find a customer with this email and DUI.',
    GENERIC_ERROR: 'Something went wrong. Please try again in a moment.'
};

const ES = {
    navHome: 'Inicio',
    navProducts: 'Productos',
    navResume: 'Retomar solicitud',
    navExistingCustomer: 'Ingresar como cliente existente',
    applyNow: 'Solicitar ahora',
    menu: 'Menú',
    switchLanguage: 'Switch to English',
    esVoiceLabel: 'Voz para leer en voz alta',
    esVoiceStandard: 'Español',
    esVoiceLatam: 'Español latinoamericano',
    footerTagline: 'Productos y servicios financieros para la micro, pequeña y mediana empresa en El Salvador.',
    footerContact: 'Contáctanos',
    footerCallCenter: 'Call center',
    footerOffice: 'Oficinas administrativas',
    footerOfficeAddress: '75 Avenida Norte y 9a Calle Pte. N° 536, Colonia Escalón, San Salvador',
    footerHours: 'Agencias: lunes a viernes 8:30 am – 4:30 pm · sábado 8:30 am – 12:00 pm',
    footerSupervised: 'Autorizados y supervisados',
    footerSupervisedText: 'Autorizada por la Superintendencia del Sistema Financiero. Ahorros y depósitos respaldados por el Instituto de Garantía de Depósitos (IGD).',
    footerQuickLinks: 'Enlaces rápidos',
    footerRights: 'Sociedad de Ahorro y Crédito Optima S.A. Todos los derechos reservados.',

    heroEyebrow: 'Banca digital para emprendedores',
    heroTitle: 'Tu negocio crece cuando tienes al aliado correcto',
    heroSubtitle: 'Solicita en línea productos de ahorro y crédito diseñados para la micro y pequeña empresa en El Salvador. Simple, seguro y desde donde estés.',
    heroPrimary: 'Iniciar mi solicitud',
    heroSecondary: 'Conocer productos',
    heroBadgeOnline: 'Solicitud 100% en línea',
    heroBadgeAdvice: 'Asesoría personalizada',
    heroBadgeIgd: 'Depósitos respaldados por el IGD',
    heroCardTitle: 'Tu solicitud, paso a paso',
    heroCardStep1: 'Regístrate en 2 minutos',
    heroCardStep2: 'Recibe tu enlace seguro por correo',
    heroCardStep3: 'Sube tus documentos',
    whyTitle: '¿Por qué Optima?',
    whySubtitle: 'Soluciones financieras hechas para quienes construyen El Salvador todos los días.',
    why1Title: 'Solicita en minutos',
    why1Text: 'Regístrate con tus datos básicos y continúa cuando quieras desde el enlace seguro que te enviamos.',
    why2Title: 'Asesoría personalizada',
    why2Text: 'Nuestros asesores te acompañan en cada paso, desde tu solicitud hasta tu primer pago.',
    why3Title: 'Seguro y supervisado',
    why3Text: 'Autorizados por la Superintendencia del Sistema Financiero, con depósitos respaldados por el IGD.',
    why4Title: 'Hecho para emprendedores',
    why4Text: 'Ahorro y crédito para la micro, pequeña y mediana empresa y sus familias.',
    productsEyebrow: 'Productos',
    productsTitle: 'Encuentra el producto ideal para ti',
    productsSubtitle: 'Ahorra con confianza o financia el siguiente paso de tu negocio.',
    filterAll: 'Todos',
    filterSavings: 'Ahorro',
    filterLoans: 'Créditos',
    savings: 'Ahorro',
    loan: 'Crédito',
    business: 'Negocios',
    personal: 'Personal',
    amountFromTo: '{min} – {max}',
    minimumOpening: 'Apertura mínima',
    amount: 'Monto',
    term: 'Plazo',
    months: 'meses',
    termRange: '{min} – {max} meses',

    // EMI calculator
    navCalculator: 'Calculadora',
    calcEyebrow: 'Calculadora de crédito',
    calcTitle: 'Calcula tu cuota mensual',
    calcSubtitle: 'Ajusta el monto, la tasa y el plazo para conocer el costo de tu crédito antes de solicitarlo.',
    calcProduct: 'Producto de crédito',
    calcCustom: 'Monto personalizado',
    calcAmount: 'Monto del crédito',
    calcRate: 'Tasa de interés (anual)',
    calcTerm: 'Plazo',
    calcMonthsShort: '{n} m',
    calcMonthly: 'Cuota mensual',
    calcSummary: '{amount} a {n} meses con {rate}% anual',
    calcPrincipal: 'Capital',
    calcInterest: 'Intereses totales',
    calcTotal: 'Total a pagar',
    calcApply: 'Solicitar este crédito',
    calcDisclaimer: 'Cálculo referencial con tasa fija y cuotas mensuales iguales. La tasa y cuota final dependen de la evaluación crediticia.',
    calcShowSchedule: 'Ver detalle por año',
    calcHideSchedule: 'Ocultar detalle por año',
    calcYear: 'Año',
    calcPrincipalPaid: 'Capital pagado',
    calcInterestPaid: 'Intereses pagados',
    calcBalance: 'Saldo pendiente',
    viewDetails: 'Ver detalles',
    apply: 'Solicitar',
    howEyebrow: 'Cómo funciona',
    howTitle: 'Tres pasos sencillos',
    how1Title: 'Regístrate',
    how1Text: 'Elige un producto y comparte tus datos básicos.',
    how2Title: 'Revisa tu correo',
    how2Text: 'Te enviamos un enlace seguro y tu número de solicitud.',
    how3Title: 'Completa tu solicitud',
    how3Text: 'Agrega tu información personal, sube tus documentos y envía.',
    resumeBandTitle: '¿Ya iniciaste una solicitud?',
    resumeBandText: 'Ingresa tu correo y tu número de solicitud y te enviaremos un nuevo enlace seguro.',
    resumeBandButton: 'Retomar mi solicitud',
    loadingProducts: 'Cargando productos…',

    backToProducts: 'Todos los productos',
    applyForProduct: 'Solicitar este producto',
    benefitsTitle: 'Beneficios',
    requirementsTitle: 'Requisitos',
    minimumAge: 'Edad mínima',
    years: 'años',
    readyTitle: '¿Listo para empezar?',
    readyText: 'Regístrate en minutos y termina tu solicitud desde el enlace que enviaremos a tu correo.',
    productNotFound: 'No encontramos este producto.',

    regEyebrow: 'Nueva solicitud',
    regTitle: 'Comencemos',
    regSubtitle: 'Cuéntanos un poco sobre ti. Te enviaremos un enlace seguro a tu correo para completar tu solicitud.',
    regStepProduct: 'Elige tu producto',
    regStepAbout: 'Sobre ti',
    regStepRequest: 'Tu solicitud',
    firstName: 'Nombre',
    lastName: 'Apellido',
    email: 'Correo electrónico',
    mobilePhone: 'Teléfono celular',
    dui: 'DUI',
    duiHint: 'Tu Documento Único de Identidad: 8 dígitos, guion y 1 dígito (00000000-0).',
    dateOfBirth: 'Fecha de nacimiento',
    requestedAmount: 'Monto solicitado (USD)',
    termMonths: 'Plazo (meses)',
    loanPurpose: '¿Para qué lo usarás?',
    loanPurposePlaceholder: 'Ej. comprar inventario para la temporada navideña',
    initialDeposit: 'Depósito inicial (USD)',
    optional: 'opcional',
    consentText: 'Autorizo a Optima a tratar mis datos personales para evaluar esta solicitud y contactarme sobre ella.',
    submitRegistration: 'Crear mi solicitud',
    submitting: 'Enviando…',
    whatYouNeed: 'Ten a la mano',
    needDui: 'Tu DUI (frente y reverso)',
    needAddress: 'Un recibo reciente de agua o luz',
    needIncome: 'Comprobante de ingresos o ventas (créditos)',
    secureNote: 'Tu información viaja cifrada y solo se usa para tu solicitud.',
    successTitle: '¡Revisa tu correo!',
    successText: 'Enviamos un enlace seguro a {email}. Ábrelo para completar tu solicitud.',
    successTextNoEmail: 'Tu solicitud fue creada, pero no pudimos enviar el correo en este momento. Usa “Retomar solicitud” para recibir tu enlace.',
    applicationNumber: 'Número de solicitud',
    successNext: '¿Qué sigue?',
    successNext1: 'Abre el correo de Optima y selecciona “Continuar mi solicitud”.',
    successNext2: 'Completa tu información personal.',
    successNext3: 'Sube tus documentos y envía.',
    didntGetEmail: '¿No recibiste el correo?',
    backHome: 'Volver al inicio',
    selectProductFirst: 'Selecciona un producto para continuar.',

    resumeEyebrow: 'Retomar solicitud',
    resumeTitle: 'Continúa donde te quedaste',
    resumeSubtitle: 'Ingresa el correo con el que te registraste y tu número de solicitud. Te enviaremos un nuevo enlace seguro.',
    applicationNumberPlaceholder: 'AF-00001001',
    applicationNumberHint: 'Lo encuentras en el correo que te enviamos al registrarte.',
    sendLink: 'Enviarme un nuevo enlace',
    resumeSuccessTitle: 'Revisa tu bandeja de entrada',
    resumeSuccessText: 'Si los datos coinciden con una solicitud abierta, enviamos un nuevo enlace seguro a {email}. Recuerda revisar tu carpeta de spam.',
    resumeAgain: 'Usar otros datos',
    noApplication: '¿Aún no tienes una solicitud?',
    startNew: 'Inicia una nueva',

    appEyebrow: 'Tu solicitud',
    appLoading: 'Cargando tu solicitud…',
    stepPersonal: 'Información personal',
    stepDocuments: 'Documentos',
    stepReview: 'Revisar y enviar',
    summaryTitle: 'Resumen de la solicitud',
    product: 'Producto',
    status: 'Estado',
    applicant: 'Solicitante',
    secIdentity: 'Identidad',
    secContact: 'Contacto',
    secAddress: 'Dirección',
    secEmployment: 'Tu negocio e ingresos',
    nit: 'NIT',
    nitHint: 'Tu número de DUI (00000000-0) o el NIT de 14 dígitos (0000-000000-000-0).',
    gender: 'Género',
    maritalStatus: 'Estado civil',
    nationality: 'Nacionalidad',
    addressLine: 'Dirección',
    addressPlaceholder: 'Calle, número, colonia',
    department: 'Departamento',
    municipality: 'Municipio',
    occupation: 'Actividad económica',
    occupationPlaceholder: 'Ej.: tienda, sastrería, transporte',
    employmentType: 'Tipo de cliente',
    employerName: 'Nombre del negocio o razón social',
    monthlyIncome: 'Ventas o ingresos mensuales (USD)',
    yearsInBusiness: 'Años en el negocio',
    select: 'Selecciona…',
    emailLocked: 'Tu correo identifica tu solicitud y no puede cambiarse aquí.',
    fromRegistration: 'Tomado de tu registro.',
    saveContinue: 'Guardar y continuar',
    saving: 'Guardando…',
    back: 'Atrás',
    continueReview: 'Continuar a revisión',
    docsTitle: 'Sube tus documentos (KYC)',
    docsSubtitle: 'Cada documento indica los formatos y tamaños de archivo que acepta. Las fotos se optimizan automáticamente — tómalas con buena luz.',
    required: 'Obligatorio',
    upload: 'Subir',
    remove: 'Eliminar',
    removing: 'Eliminando…',
    uploading: 'Subiendo…',
    fileRange: '{min} – {max}',
    fileUpTo: 'hasta {max}',
    fileImage: '({formats}): {range}',
    filePdf: 'PDF: {range}',
    docsProgress: '{done} de {total} documentos obligatorios cargados',
    reviewTitle: 'Revisa y envía',
    reviewSubtitle: 'Verifica tu información antes de enviar tu solicitud.',
    edit: 'Editar',
    declaration: 'Declaro que la información proporcionada es verdadera y completa, y autorizo a Optima a verificarla.',
    submitApplication: 'Enviar solicitud',
    missingItems: 'Antes de enviar, completa:',
    missingPersonal: 'Tu información personal',
    missingRequest: 'Tu solicitud (monto y plazo)',
    viewProductDetails: 'Ver detalles del producto',
    missingDocument: 'Documento: {name}',
    submittedTitle: '¡Solicitud enviada!',
    submittedText: 'Gracias, {name}. Nuestro equipo revisará tu solicitud {number} y te contactará pronto.',
    submittedOn: 'Enviada el',
    invalidLinkTitle: 'Este enlace ya no es válido',
    invalidLinkText: 'Por tu seguridad, los enlaces de solicitud expiran. Solicita uno nuevo y te lo enviaremos a tu correo.',
    requestNewLink: 'Solicitar un nuevo enlace',
    statusRegistered: 'Registrada',
    statusInProgress: 'En proceso',
    statusSubmitted: 'Enviada',
    statusUnderReview: 'En revisión',
    statusMoreInfo: 'Se necesita más información',
    moreInfoTitle: 'Optima necesita un poco más de información',
    moreInfoText: 'Actualiza tu solicitud a continuación y envíala de nuevo. Todo lo demás que ingresaste está guardado.',
    moreInfoDocs: 'Documentos para cargar de nuevo',
    docReason: 'Motivo',
    statusApproved: 'Aprobada',
    statusRejected: 'Rechazada',
    docPending: 'Pendiente',
    docUploaded: 'Cargado',
    docVerified: 'Verificado',
    docRejected: 'Rechazado',

    otpTitle: 'Verifica tu correo',
    otpSubtitle: 'Ingresa el código de {length} dígitos que enviamos a {email}.',
    otpResumeSubtitle: 'Si los datos coinciden con una solicitud abierta, enviamos un código de {length} dígitos a {email}.',
    otpCodeLabel: 'Código de verificación',
    otpDigit: 'Dígito {n}',
    otpNote: 'Te enviaremos un código de verificación por correo para confirmar que eres tú.',
    verify: 'Verificar y continuar',
    verifying: 'Verificando…',
    resendCode: 'Reenviar código',
    resending: 'Enviando…',
    resendIn: 'Reenviar código en {time}',
    codeExpiresIn: 'El código vence en {time}',
    codeExpiredHint: 'Tu código venció. Solicita uno nuevo.',
    changeDetails: 'Cambiar mis datos',
    otpSpamHint: '¿No lo encuentras? Revisa tu carpeta de spam o promociones.',
    attemptsLeft: 'Te quedan {n} intentos.',
    codeResent: 'Te enviamos un nuevo código.',
    sendCode: 'Enviarme un código',
    continueApplication: 'Continuar mi solicitud',
    verifiedTitle: '¡Tu correo está verificado!',
    verifiedText: 'Tu solicitud {number} está lista. Continúa ahora o usa el enlace que te enviamos por correo para volver después.',
    openingApplication: 'Abriendo tu solicitud…',
    resumeSubtitleOtp: 'Ingresa el correo con el que te registraste y tu número de solicitud. Te enviaremos un código de verificación.',

    // cliente existente
    existingFoundTitle: '¡Qué gusto tenerte de vuelta! Ya eres cliente de Optima',
    existingFoundText: 'Encontramos este correo en nuestros registros, así que no necesitas registrarte de nuevo. Solo verifica tu identidad con tu correo y tu DUI, y comenzaremos tu nueva solicitud con tus datos ya completados.',
    existingContinue: 'Verificar y continuar',
    close: 'Cerrar',
    existingEyebrow: 'Cliente existente',
    existingTitle: 'Qué bueno verte de nuevo',
    existingSubtitle: 'Ingresa tu correo y tu DUI. Te enviaremos un código de verificación y prellenaremos tu nueva solicitud con tus datos.',
    existingProduct: 'Producto que deseas solicitar',
    existingProductPlaceholder: 'Selecciona un producto',
    existingNotCustomer: '¿Aún no eres cliente?',
    existingRegister: 'Regístrate aquí',
    otpExistingSubtitle: 'Si los datos coinciden con un cliente, enviamos un código de {length} dígitos a {email}.',
    preparingApplication: 'Preparando tu solicitud…',

    OTP_REQUIRED: 'Verifica tu correo para continuar.',
    INVALID_CODE: 'El código es incorrecto.',
    CODE_EXPIRED: 'Este código venció. Solicita uno nuevo.',
    TOO_MANY_ATTEMPTS: 'Demasiados intentos incorrectos. Solicita un nuevo código.',
    RESEND_LIMIT: 'Alcanzaste el límite de códigos. Intenta de nuevo en unos minutos.',
    RESEND_TOO_SOON: 'Espera un momento antes de solicitar otro código.',
    OTP_SEND_FAILED: 'No pudimos enviar el código en este momento. Intenta más tarde.',
    errRequired: 'Este campo es obligatorio.',
    errEmail: 'Ingresa un correo electrónico válido.',
    errDui: 'Ingresa el DUI con el formato 00000000-0.',
    errPhone: 'Ingresa un número de El Salvador: 8 dígitos que empiecen con 2, 6 o 7.',
    errNit: 'Ingresa el NIT como 00000000-0 (DUI) o 0000-000000-000-0.',
    errAmount: 'Ingresa un monto entre {min} y {max}.',
    errAmountMin: 'El mínimo es {min}.',
    errTerm: 'Ingresa un plazo entre {min} y {max} meses.',
    errAge: 'Debes tener al menos {age} años para solicitar. Revisa tu fecha de nacimiento.',
    errConsent: 'Debes aceptar para continuar.',
    errFix: 'Revisa los campos marcados.',
    errFileType: '“{name}” no es un tipo de archivo admitido. Sube un archivo PDF, JPG o PNG.',
    errFileSize: '“{name}” supera {size} MB. Elige un archivo más pequeño.',
    errPdfSize: '“{name}” supera {size}, el límite para archivos PDF. Comprímelo o sube una foto (JPG o PNG).',
    errEmptyFile: '“{name}” está vacío (0 bytes). Elige otro archivo.',
    errFormatNotAllowed: '“{name}” no tiene un formato aceptado para este documento. Sube {formats}.',
    errTooSmall: '“{name}” es demasiado pequeño ({size}). El mínimo para este documento es {min}.',
    errTooLarge: '“{name}” es demasiado grande ({size}). El máximo para este documento es {max}.',
    errTotalSize: '“{name}” no cabe: tu solicitud ya usa {used} de los {total} permitidos para todos los documentos. Elimina un archivo o elige uno más pequeño.',
    REQUIRED_FIELDS: 'Completa todos los campos obligatorios.',
    INVALID_EMAIL: 'Ingresa un correo electrónico válido.',
    INVALID_DUI: 'Ingresa el DUI con el formato 00000000-0.',
    INVALID_PHONE: 'Ingresa un número de El Salvador: 8 dígitos que empiecen con 2, 6 o 7.',
    INVALID_NIT: 'Ingresa el NIT como 00000000-0 (DUI) o 0000-000000-000-0.',
    UNDERAGE: 'No cumples la edad mínima para solicitar (18 años o más).',
    INVALID_PRODUCT: 'Este producto no está disponible.',
    AMOUNT_OUT_OF_RANGE: 'El monto está fuera del rango de este producto.',
    TERM_OUT_OF_RANGE: 'El plazo está fuera del rango de este producto.',
    CONSENT_REQUIRED: 'Debes aceptar la autorización de tratamiento de datos.',
    INVALID_LINK: 'Este enlace no es válido.',
    LINK_EXPIRED: 'Este enlace ha expirado.',
    ALREADY_SUBMITTED: 'Esta solicitud ya fue enviada.',
    FILE_TOO_LARGE: 'El archivo es demasiado grande.',
    INVALID_FILE_TYPE: 'Este formato de archivo no se acepta para este documento.',
    EMPTY_FILE: 'El archivo está vacío. Elige otro archivo.',
    FILE_TOO_SMALL: 'El archivo es más pequeño que el tamaño mínimo para este documento.',
    TOTAL_SIZE_EXCEEDED: 'Tus documentos superarían el total permitido de 100 MB. Elimina un archivo o elige uno más pequeño.',
    PERSONAL_INFO_INCOMPLETE: 'Completa tu información personal.',
    DOCUMENTS_MISSING: 'Sube todos los documentos obligatorios.',
    DOCUMENT_LOCKED: 'Este documento ya fue verificado y ya no se puede cambiar.',
    DECLARATION_REQUIRED: 'Debes aceptar la declaración.',
    REQUEST_INCOMPLETE: 'Ingresa el monto y el plazo de tu crédito.',
    EXISTING_CUSTOMER: 'Este correo ya pertenece a un cliente de Optima.',
    CUSTOMER_NOT_FOUND: 'No encontramos un cliente con este correo y DUI.',
    GENERIC_ERROR: 'Algo salió mal. Intenta de nuevo en un momento.'
};

export const LABELS = { en: EN, es: ES };

/** Picklist API values (stored in English) with display labels per language. */
export const OPTIONS = {
    gender: [
        { value: 'Female', en: 'Female', es: 'Femenino' },
        { value: 'Male', en: 'Male', es: 'Masculino' },
        { value: 'Other', en: 'Other', es: 'Otro' },
        { value: 'Prefer not to say', en: 'Prefer not to say', es: 'Prefiero no decirlo' }
    ],
    maritalStatus: [
        { value: 'Single', en: 'Single', es: 'Soltero(a)' },
        { value: 'Married', en: 'Married', es: 'Casado(a)' },
        { value: 'Common-law', en: 'Common-law', es: 'Unión libre' },
        { value: 'Divorced', en: 'Divorced', es: 'Divorciado(a)' },
        { value: 'Widowed', en: 'Widowed', es: 'Viudo(a)' }
    ],
    // Optima's customer segments (optima.com.sv). category = the product catalog category they borrow from.
    employmentType: [
        { value: 'Micro-business', category: 'Business', en: 'Micro-business (Negocios)', es: 'Negocio – microempresa' },
        { value: 'SME - Individual', category: 'Business', en: 'Small or medium business – individual (persona natural)', es: 'Empresa – persona natural' },
        { value: 'SME - Company', category: 'Business', en: 'Small or medium business – company (persona jurídica)', es: 'Empresa – persona jurídica' },
        { value: 'Individual', category: 'Personal', en: 'Individual (Personas)', es: 'Persona' }
    ],
    department: [
        { value: 'Ahuachapan', en: 'Ahuachapán', es: 'Ahuachapán' },
        { value: 'Cabanas', en: 'Cabañas', es: 'Cabañas' },
        { value: 'Chalatenango', en: 'Chalatenango', es: 'Chalatenango' },
        { value: 'Cuscatlan', en: 'Cuscatlán', es: 'Cuscatlán' },
        { value: 'La_Libertad', en: 'La Libertad', es: 'La Libertad' },
        { value: 'La_Paz', en: 'La Paz', es: 'La Paz' },
        { value: 'La_Union', en: 'La Unión', es: 'La Unión' },
        { value: 'Morazan', en: 'Morazán', es: 'Morazán' },
        { value: 'San_Miguel', en: 'San Miguel', es: 'San Miguel' },
        { value: 'San_Salvador', en: 'San Salvador', es: 'San Salvador' },
        { value: 'San_Vicente', en: 'San Vicente', es: 'San Vicente' },
        { value: 'Santa_Ana', en: 'Santa Ana', es: 'Santa Ana' },
        { value: 'Sonsonate', en: 'Sonsonate', es: 'Sonsonate' },
        { value: 'Usulutan', en: 'Usulután', es: 'Usulután' }
    ]
};

export function localizedOptions(key, lang, selected) {
    return (OPTIONS[key] || []).map((option) => ({
        value: option.value,
        label: option[lang] || option.en,
        selected: option.value === selected
    }));
}

export function optionLabel(key, value, lang) {
    const match = (OPTIONS[key] || []).find((option) => option.value === value);
    return match ? match[lang] || match.en : value || '';
}