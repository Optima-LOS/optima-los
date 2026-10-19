import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import getApplication from '@salesforce/apex/OptimaApplicationRecordController.getApplication';

const dash = (v) => (v === null || v === undefined || v === '' ? '—' : v);

export default class OptimaApplicationDetails extends NavigationMixin(LightningElement) {
    @api recordId;
    app;
    errorMessage;

    connectedCallback() {
        getApplication({ recordId: this.recordId })
            .then((result) => {
                this.app = result;
            })
            .catch((e) => {
                this.errorMessage = e?.body?.message || 'Could not load the application.';
            });
    }

    get currentStep() {
        const s = this.app.currentStep;
        return s ? s.charAt(0).toUpperCase() + s.slice(1) : '—';
    }

    get channel() {
        return dash(this.app.channel);
    }

    get language() {
        return dash(this.app.language);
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
    get productType() { return dash(this.app.productType); }
    get loanPurpose() { return dash(this.app.loanPurpose); }
    get termText() { return this.app.termMonths ? this.app.termMonths + ' months' : '—'; }
    get hasDeposit() { return this.app.initialDeposit !== null && this.app.initialDeposit !== undefined; }

    consentChip(value) {
        return value ? { cls: 'chip chip-green', label: '✓ Given' } : { cls: 'chip chip-grey', label: '✕ Not given' };
    }
    get privacyChip() { return this.consentChip(this.app.privacyConsent); }
    get declarationChip() { return this.consentChip(this.app.declarationAccepted); }

    get linkStateChip() {
        if (!this.app.linkExpires) return { cls: 'chip chip-grey', label: 'No link' };
        return new Date(this.app.linkExpires) > new Date()
            ? { cls: 'chip chip-green', label: 'Active' }
            : { cls: 'chip chip-red', label: 'Expired' };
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
            const verified = ev.verifiedAt ? 'Verified ' + new Date(ev.verifiedAt).toLocaleString() : 'Not verified yet';
            const attempts = ev.attempts ? ' · ' + ev.attempts + (ev.attempts === 1 ? ' attempt' : ' attempts') : '';
            return { ...ev, chipClass, statusLabel: status, detail: (ev.context ? ev.context + ' · ' : '') + verified + attempts };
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