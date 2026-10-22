import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import getApplication from '@salesforce/apex/OptimaApplicationRecordController.getApplication';
import { makeT, valueLabel, intlLocale, isSpanish } from 'c/optimaLosI18n';
import LABELS from './labels';

const t = makeT(LABELS);
const L = isSpanish ? { ...LABELS.en, ...LABELS.es } : LABELS.en;

// Spanish labels for values the shared map does not cover (application steps, languages, verification context/status).
const LOCAL_ES = {
    personal: 'Datos personales',
    documents: 'Documentos',
    review: 'Revisión',
    Spanish: 'Español',
    English: 'Inglés',
    Registration: 'Registro',
    Resume: 'Reanudar solicitud',
    'Existing Customer': 'Cliente existente',
    Expired: 'Vencido',
    Locked: 'Bloqueado',
    Failed: 'Fallido'
};
const label = (v) => (isSpanish && LOCAL_ES[v] != null ? LOCAL_ES[v] : valueLabel(v));

const dash = (v) => (v === null || v === undefined || v === '' ? '—' : v);

export default class OptimaApplicationDetails extends NavigationMixin(LightningElement) {
    @api recordId;
    app;
    errorMessage;

    get L() {
        return L;
    }

    connectedCallback() {
        getApplication({ recordId: this.recordId })
            .then((result) => {
                this.app = result;
            })
            .catch((e) => {
                this.errorMessage = e?.body?.message || t('loadError');
            });
    }

    get currentStep() {
        const s = this.app.currentStep;
        if (!s) return '—';
        return isSpanish && LOCAL_ES[s] ? LOCAL_ES[s] : s.charAt(0).toUpperCase() + s.slice(1);
    }

    get channel() {
        return dash(label(this.app.channel));
    }

    get language() {
        return dash(label(this.app.language));
    }

    get opportunityChip() {
        const tone = this.app.opportunityWon ? 'chip-green' : this.app.opportunityClosed ? 'chip-red' : 'chip-info';
        return 'chip ' + tone;
    }

    get opportunityAmount() {
        const v = this.app.opportunityAmount;
        return v == null ? null : new Intl.NumberFormat(intlLocale('en-US'), { style: 'currency', currency: 'USD', maximumFractionDigits: 0 }).format(v);
    }

    get statusText() {
        return valueLabel(this.app.status);
    }

    get statusChip() {
        const s = this.app.status;
        let tone = 'chip-info';
        if (s === 'Approved') tone = 'chip-green';
        else if (s === 'Rejected') tone = 'chip-red';
        else if (s === 'More Information Required') tone = 'chip-amber';
        else if (s === 'Registered' || s === 'In Progress') tone = 'chip-grey';
        return `chip ${tone}`;
    }

    get productCode() { return dash(this.app.productCode); }
    get productName() { return dash(this.app.productName); }
    get productType() { return dash(label(this.app.productType)); }
    get loanPurpose() { return dash(this.app.loanPurpose); }
    get termText() { return this.app.termMonths ? t('months', { n: this.app.termMonths }) : '—'; }
    get hasDeposit() { return this.app.initialDeposit !== null && this.app.initialDeposit !== undefined; }

    consentChip(value) {
        return value ? { cls: 'chip chip-green', label: t('given') } : { cls: 'chip chip-grey', label: t('notGiven') };
    }
    get privacyChip() { return this.consentChip(this.app.privacyConsent); }
    get declarationChip() { return this.consentChip(this.app.declarationAccepted); }

    get linkStateChip() {
        if (!this.app.linkExpires) return { cls: 'chip chip-grey', label: t('noLink') };
        return new Date(this.app.linkExpires) > new Date()
            ? { cls: 'chip chip-green', label: t('active') }
            : { cls: 'chip chip-red', label: t('expired') };
    }

    get linkSentCount() {
        return this.app.linkSentCount === null || this.app.linkSentCount === undefined ? '0' : String(this.app.linkSentCount);
    }

    get hasVerifications() {
        return this.app.verifications && this.app.verifications.length > 0;
    }

    get verificationItems() {
        return (this.app.verifications || []).map((ev) => {
            const status = ev.status || 'Pending';
            let chipClass = 'chip chip-amber';
            if (status === 'Verified') chipClass = 'chip chip-green';
            else if (status === 'Expired' || status === 'Failed' || status === 'Locked') chipClass = 'chip chip-red';
            const when = isSpanish ? new Date(ev.verifiedAt).toLocaleString(intlLocale()) : new Date(ev.verifiedAt).toLocaleString();
            const verified = ev.verifiedAt ? t('verifiedAt', { when }) : t('notVerified');
            const attempts = ev.attempts ? ' · ' + t(ev.attempts === 1 ? 'attempt' : 'attempts', { n: ev.attempts }) : '';
            return { ...ev, chipClass, statusLabel: label(status), detail: (ev.context ? label(ev.context) + ' · ' : '') + verified + attempts };
        });
    }

    openRecord(event) {
        const { id, object } = event.currentTarget.dataset;
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: id, objectApiName: object, actionName: 'view' }
        });
    }
}