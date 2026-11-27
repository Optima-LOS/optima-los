import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { notifyRecordUpdateAvailable, updateRecord } from 'lightning/uiRecordApi';
import getLead from '@salesforce/apex/OptimaLeadRecordController.getLead';
import convertToCustomer from '@salesforce/apex/OptimaLeadRecordController.convertToCustomer';
import OptimaRecordEditModal from 'c/optimaRecordEditModal';
import { makeT, valueLabel, intlLocale, isSpanish } from 'c/optimaLosI18n';
import LABELS from './labels';

const t = makeT(LABELS);
const L = isSpanish ? { ...LABELS.en, ...LABELS.es } : LABELS.en;

const EDIT_SECTIONS = [
    {
        title: t('secContact'),
        description: t('secContactDesc'),
        fields: ['FirstName', 'LastName', 'Email', 'MobilePhone', 'Phone', 'Preferred_Language__c']
    },
    {
        title: t('secProspect'),
        description: t('secProspectDesc'),
        fields: ['LeadSource', 'Campaign__c', 'Product_Interest__c', 'Company', 'Title', 'DUI_Number__c', { name: 'Description', span: 2 }]
    },
    {
        title: t('secAddress'),
        description: t('secAddressDesc'),
        fields: [{ name: 'Street', span: 2 }, 'City', 'State', 'PostalCode', 'Country']
    }
];

const STATUS_TONE = {
    Approved: 'green',
    Rejected: 'red',
    'More Information Required': 'amber',
    'Pending Manager Approval': 'navy',
    'Under Review': 'sky',
    Submitted: 'sky'
};

const money = (value) =>
    new Intl.NumberFormat(intlLocale('en-US'), { style: 'currency', currency: 'USD', maximumFractionDigits: 0 }).format(value);

const dateTime = (value) =>
    value
        ? new Intl.DateTimeFormat(intlLocale('en-GB'), { day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit' }).format(new Date(value))
        : null;

export default class OptimaLeadRecord extends NavigationMixin(LightningElement) {
    @api recordId;

    l;
    loading = true;
    errorMessage;
    selectedStatus;
    savingStatus = false;

    get L() {
        return L;
    }

    connectedCallback() {
        this.load();
    }

    load = async () => {
        this.loading = !this.l;
        try {
            this.l = await getLead({ recordId: this.recordId });
            this.errorMessage = undefined;
            this.selectedStatus = undefined;
        } catch (e) {
            this.errorMessage = e?.body?.message || e?.message || t('genericError');
        } finally {
            this.loading = false;
        }
    };

    // ---------- header ----------

    get initials() {
        return (this.l?.name || '?').split(' ').filter(Boolean).slice(0, 2).map((p) => p[0].toUpperCase()).join('');
    }

    get subtitle() {
        const parts = [];
        if (this.l.productInterest) parts.push(t('interestedIn', { product: this.l.productInterest }));
        if (this.l.createdDate) parts.push(t('registered', { when: dateTime(this.l.createdDate) }));
        return parts.join(' · ');
    }

    get statusBadge() {
        if (this.l.isConverted) return { cls: 'badge badge-success', label: t('customer') };
        return { cls: 'badge badge-navy', label: this.l.status ? this.stageLabel({ value: this.l.status, label: this.l.status }) : t('open') };
    }

    get hasLatestApplication() {
        return this.l.applications && this.l.applications.length > 0;
    }

    // ---------- status path ----------

    get showPath() {
        return this.l.statuses && this.l.statuses.length > 0;
    }

    get pathStages() {
        const open = this.l.statuses.filter((s) => !s.converted);
        const converted = this.l.statuses.find((s) => s.converted);
        const stages = [...open];
        if (converted) stages.push(converted);
        const currentIndex = this.l.isConverted
            ? stages.length - 1
            : stages.findIndex((s) => s.value === this.l.status);
        return stages.map((s, i) => {
            let state = 'incomplete';
            if (this.l.isConverted) state = 'won';
            else if (i < currentIndex) state = 'complete';
            else if (i === currentIndex) state = 'current';
            if (this.selectedStatus && s.value === this.selectedStatus && i !== currentIndex) state = 'selected';
            return {
                ...s,
                label: this.stageLabel(s),
                key: s.value,
                cls: 'ps-stage ps-stage-' + state,
                done: state === 'complete' || state === 'won',
                disabled: !this.l.canEdit || s.converted,
                title: s.converted ? t('convertedStageTitle') : this.stageLabel(s)
            };
        });
    }

    selectStatus(event) {
        const value = event.currentTarget.dataset.value;
        this.selectedStatus = value === this.l.status ? undefined : value;
    }

    get selectedLabel() {
        const s = (this.l.statuses || []).find((x) => x.value === this.selectedStatus);
        return s ? this.stageLabel(s) : '';
    }

    /** Lead status label in the user's language (Spanish from the value map, else the org label). */
    stageLabel(s) {
        if (!isSpanish) return s.label;
        const byValue = valueLabel(s.value);
        return byValue !== s.value ? byValue : valueLabel(s.label);
    }

    get statusButtonLabel() {
        return this.savingStatus ? t('saving') : t('markAs', { status: this.selectedLabel });
    }

    async saveStatus() {
        this.savingStatus = true;
        try {
            await updateRecord({ fields: { Id: this.recordId, Status: this.selectedStatus } });
            this.toast('success', t('statusUpdated'), t('statusUpdatedMsg', { name: this.l.name, status: this.selectedLabel }));
            await this.load();
            await this.notify();
        } catch (e) {
            this.toast('error', t('notSaved'), e?.body?.output?.errors?.[0]?.message || e?.body?.message || t('genericError'));
        } finally {
            this.savingStatus = false;
        }
    }

    // ---------- figures ----------

    get mailtoHref() {
        return 'mailto:' + this.l.email;
    }

    get mobile() {
        return this.l.mobile || this.l.phone;
    }

    get telHref() {
        return 'tel:' + String(this.mobile).replace(/[^+0-9]/g, '');
    }

    get productInterest() {
        return this.l.productInterest || '—';
    }

    get duiText() {
        return this.l.duiMasked || '—';
    }

    get language() {
        return this.l.language || '—';
    }

    // ---------- applications ----------

    get applicationCount() {
        return (this.l.applications || []).length;
    }

    get applicationTotal() {
        return t('total', { count: this.applicationCount });
    }

    get sourceLabel() {
        return valueLabel(this.l.source);
    }

    get applicationRows() {
        return (this.l.applications || []).map((a) => ({
            ...a,
            productName: a.product || t('application'),
            statusLabel: valueLabel(a.status),
            detail: [
                a.amount != null ? money(a.amount) : null,
                a.termMonths ? t('months', { n: a.termMonths }) : null,
                t('started', { when: dateTime(a.createdDate) })
            ].filter(Boolean).join(' · '),
            chipClass: 'chip chip-' + (STATUS_TONE[a.status] || 'grey')
        }));
    }

    // ---------- profile ----------

    get facts() {
        const l = this.l;
        return [
            { key: 'address', label: t('address'), value: l.address || '—', wide: true },
            { key: 'source', label: t('leadSource'), value: valueLabel(l.source) || '—' },
            { key: 'campaign', label: t('campaign'), value: l.campaignName || '—', id: l.campaignId, object: 'Campaign' },
            { key: 'language', label: t('language'), value: this.language },
            { key: 'owner', label: t('owner'), value: l.ownerName || '—', id: l.ownerId, object: 'User' },
            { key: 'company', label: t('company'), value: l.company || '—' },
            { key: 'title', label: t('occupation'), value: l.title || '—' },
            { key: 'created', label: t('created'), value: dateTime(l.createdDate) || '—' },
            { key: 'modified', label: t('lastUpdated'), value: dateTime(l.lastModifiedDate) || '—' }
        ].map((f) => ({ ...f, isLink: !!f.id, cls: f.wide ? 'fact-wide' : '' }));
    }

    // ---------- journey ----------

    get journeySteps() {
        const steps = this.l.journey || [];
        const firstOpen = steps.findIndex((s) => !s.done);
        return steps.map((s, i) => {
            const state = s.done ? 'done' : i === firstOpen ? 'next' : 'todo';
            return {
                ...s,
                when: dateTime(s.at),
                cls: 'step step-' + state + (s.done ? ' tone-' + s.tone : ''),
                icon: s.done ? (s.tone === 'red' ? 'utility:close' : 'utility:check') : i === firstOpen ? 'utility:clock' : null,
                number: i + 1
            };
        });
    }

    // ---------- navigation and edit ----------

    openRecord(event) {
        const { id, object } = event.currentTarget.dataset;
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: id, objectApiName: object, actionName: 'view' }
        });
    }

    /** Optima conversion: a Person Account named after the person, plus an Opportunity for the latest application. */
    async convertLead() {
        try {
            const accountId = await convertToCustomer({ leadId: this.recordId });
            this.toast('success', t('converted'), t('convertedMsg', { name: this.l.name }));
            this[NavigationMixin.Navigate]({
                type: 'standard__recordPage',
                attributes: { recordId: accountId, objectApiName: 'Account', actionName: 'view' }
            });
        } catch (e) {
            this.toast('error', t('notConverted'), e?.body?.message || e?.message || t('genericError'));
        }
    }

    async openEdit() {
        const result = await OptimaRecordEditModal.open({
            size: 'medium',
            label: t('editLabel', { name: this.l.name }),
            kicker: t('editKicker'),
            heading: this.l.name,
            subheading: this.l.email,
            icon: 'utility:lead',
            objectApiName: 'Lead',
            recordId: this.recordId,
            sections: EDIT_SECTIONS
        });
        if (result === 'saved') {
            this.toast('success', t('saved'), t('savedMsg', { name: this.l.name }));
            await this.load();
            await this.notify();
        }
    }

    async notify() {
        try {
            await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
        } catch (e) {
            // The standard tabs refresh on their next load.
        }
    }

    toast(variant, title, message) {
        this.dispatchEvent(new ShowToastEvent({ variant, title, message }));
    }
}