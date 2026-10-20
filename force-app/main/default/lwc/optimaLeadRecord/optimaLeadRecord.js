import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { notifyRecordUpdateAvailable, updateRecord } from 'lightning/uiRecordApi';
import getLead from '@salesforce/apex/OptimaLeadRecordController.getLead';
import OptimaRecordEditModal from 'c/optimaRecordEditModal';

const EDIT_SECTIONS = [
    {
        title: 'Contact',
        description: 'How Optima reaches this prospect.',
        fields: ['FirstName', 'LastName', 'Email', 'MobilePhone', 'Phone', 'Preferred_Language__c']
    },
    {
        title: 'Prospect',
        description: 'Where the lead came from and what they are interested in.',
        fields: ['LeadSource', 'Product_Interest__c', 'Company', 'Title', 'DUI_Number__c', { name: 'Description', span: 2 }]
    },
    {
        title: 'Address',
        description: 'Filled in from the application; you can correct it here.',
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
    new Intl.NumberFormat('en-US', { style: 'currency', currency: 'USD', maximumFractionDigits: 0 }).format(value);

const dateTime = (value) =>
    value
        ? new Intl.DateTimeFormat('en-GB', { day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit' }).format(new Date(value))
        : null;

export default class OptimaLeadRecord extends NavigationMixin(LightningElement) {
    @api recordId;

    l;
    loading = true;
    errorMessage;
    selectedStatus;
    savingStatus = false;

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
            this.errorMessage = e?.body?.message || e?.message || 'Something went wrong.';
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
        if (this.l.productInterest) parts.push('Interested in ' + this.l.productInterest);
        if (this.l.createdDate) parts.push('Registered ' + dateTime(this.l.createdDate));
        return parts.join(' · ');
    }

    get statusBadge() {
        if (this.l.isConverted) return { cls: 'badge badge-success', label: 'Customer' };
        return { cls: 'badge badge-navy', label: this.l.status || 'Open' };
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
                key: s.value,
                cls: 'ps-stage ps-stage-' + state,
                done: state === 'complete' || state === 'won',
                disabled: !this.l.canEdit || s.converted,
                title: s.converted ? 'Leads become customers automatically when an application is approved' : s.label
            };
        });
    }

    selectStatus(event) {
        const value = event.currentTarget.dataset.value;
        this.selectedStatus = value === this.l.status ? undefined : value;
    }

    get selectedLabel() {
        const s = (this.l.statuses || []).find((x) => x.value === this.selectedStatus);
        return s ? s.label : '';
    }

    get statusButtonLabel() {
        return this.savingStatus ? 'Saving…' : 'Mark as ' + this.selectedLabel;
    }

    async saveStatus() {
        this.savingStatus = true;
        try {
            await updateRecord({ fields: { Id: this.recordId, Status: this.selectedStatus } });
            this.toast('success', 'Status updated', this.l.name + ' is now ' + this.selectedLabel + '.');
            await this.load();
            await this.notify();
        } catch (e) {
            this.toast('error', 'Not saved', e?.body?.output?.errors?.[0]?.message || e?.body?.message || 'Something went wrong.');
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

    get applicationRows() {
        return (this.l.applications || []).map((a) => ({
            ...a,
            productName: a.product || 'Application',
            detail: [
                a.amount != null ? money(a.amount) : null,
                a.termMonths ? a.termMonths + ' months' : null,
                'Started ' + dateTime(a.createdDate)
            ].filter(Boolean).join(' · '),
            chipClass: 'chip chip-' + (STATUS_TONE[a.status] || 'grey')
        }));
    }

    // ---------- profile ----------

    get facts() {
        const l = this.l;
        return [
            { key: 'address', label: 'Address', value: l.address || '—', wide: true },
            { key: 'source', label: 'Lead source', value: l.source || '—' },
            { key: 'language', label: 'Language', value: this.language },
            { key: 'owner', label: 'Owner', value: l.ownerName || '—', id: l.ownerId, object: 'User' },
            { key: 'company', label: 'Company / business', value: l.company || '—' },
            { key: 'title', label: 'Occupation', value: l.title || '—' },
            { key: 'created', label: 'Created', value: dateTime(l.createdDate) || '—' },
            { key: 'modified', label: 'Last updated', value: dateTime(l.lastModifiedDate) || '—' }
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

    /** Opens Salesforce's standard Convert Lead screen (account, contact, optional opportunity). */
    convertLead() {
        this[NavigationMixin.Navigate]({
            type: 'standard__webPage',
            attributes: {
                url: '/lightning/cmp/runtime_sales_lead__convertDesktopConsole?leadConvert__leadId=' + this.recordId
            }
        });
    }

    async openEdit() {
        const result = await OptimaRecordEditModal.open({
            size: 'medium',
            label: 'Edit ' + this.l.name,
            kicker: 'Edit lead',
            heading: this.l.name,
            subheading: this.l.email,
            icon: 'utility:lead',
            objectApiName: 'Lead',
            recordId: this.recordId,
            sections: EDIT_SECTIONS
        });
        if (result === 'saved') {
            this.toast('success', 'Saved', this.l.name + ' was updated.');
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
