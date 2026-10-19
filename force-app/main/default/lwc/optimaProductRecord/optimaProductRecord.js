import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { notifyRecordUpdateAvailable, updateRecord } from 'lightning/uiRecordApi';
import getProduct from '@salesforce/apex/OptimaProductRecordController.getProduct';
import OptimaRecordEditModal from 'c/optimaRecordEditModal';
import OptimaProductDocumentModal from 'c/optimaProductDocumentModal';
import LightningConfirm from 'lightning/confirm';
import setDocumentRequired from '@salesforce/apex/OptimaProductDocumentAdmin.setRequired';
import setDocumentActive from '@salesforce/apex/OptimaProductDocumentAdmin.setActive';
import moveDocument from '@salesforce/apex/OptimaProductDocumentAdmin.move';
import deleteProductDocument from '@salesforce/apex/OptimaProductDocumentAdmin.deleteDocument';
import { asset } from 'c/optimaAssets';

const EDIT_SECTIONS = [
    {
        title: 'Product',
        description: 'How the product is named and grouped.',
        fields: ['Name', 'Name_ES__c', 'ProductCode', 'Family', 'Portal_Product_Type__c', 'IsActive']
    },
    {
        title: 'Limits',
        description: 'Applicants choose an amount and term within these limits.',
        fields: ['Min_Amount__c', 'Max_Amount__c', 'Min_Term_Months__c', 'Max_Term_Months__c', 'Min_Age__c']
    },
    {
        title: 'Website',
        description: 'Whether and where the product appears on the Optima website.',
        fields: ['Display_on_Portal__c', 'Portal_Sort_Order__c', { name: 'Portal_Image_Path__c', span: 2 }]
    }
];

/** Website text fields per language (edited in the Website content panel). */
const CONTENT_FIELDS = {
    en: { tagline: 'Tagline__c', description: 'Description', benefits: 'Benefits__c', requirements: 'Requirements__c' },
    es: { tagline: 'Tagline_ES__c', description: 'Description_ES__c', benefits: 'Benefits_ES__c', requirements: 'Requirements_ES__c' }
};

const STATUS_ORDER = ['Registered', 'In Progress', 'Submitted', 'Under Review', 'More Information Required',
    'Pending Manager Approval', 'Approved', 'Rejected'];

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

/** Splits website text into bullet lines (one per line, leading "-", "•" or "*" removed). */
const lines = (text) =>
    (text || '')
        .split(/\r?\n/)
        .map((l) => l.replace(/^\s*[-•*]\s*/, '').trim())
        .filter(Boolean);

export default class OptimaProductRecord extends NavigationMixin(LightningElement) {
    @api recordId;

    p;
    loading = true;
    errorMessage;
    lang = 'en';
    editingContent = false;
    savingContent = false;
    drafts;

    connectedCallback() {
        this.load();
    }

    load = async () => {
        this.loading = !this.p;
        try {
            this.p = await getProduct({ recordId: this.recordId });
            this.errorMessage = undefined;
        } catch (e) {
            this.errorMessage = e?.body?.message || e?.message || 'Something went wrong.';
        } finally {
            this.loading = false;
        }
    };

    // ---------- header ----------

    get imageUrl() {
        return this.p.imagePath ? asset(this.p.imagePath) : null;
    }

    get initials() {
        return (this.p.name || '?').split(' ').filter(Boolean).slice(0, 2).map((w) => w[0].toUpperCase()).join('');
    }

    get subtitle() {
        return [this.p.code, this.p.family, this.p.nameEs].filter(Boolean).join(' · ');
    }

    get typeBadge() {
        return this.p.productType === 'Savings' ? 'badge badge-info' : 'badge badge-navy';
    }

    get activeBadge() {
        return this.p.isActive
            ? { cls: 'badge badge-success', label: 'Active' }
            : { cls: 'badge badge-neutral', label: 'Inactive' };
    }

    get portalBadge() {
        return this.p.onPortal
            ? { cls: 'badge badge-success', label: 'On website', icon: 'utility:world' }
            : { cls: 'badge badge-neutral', label: 'Not on website', icon: 'utility:hide' };
    }

    // ---------- figures ----------

    get isSavings() {
        return this.p.productType === 'Savings';
    }

    get amountText() {
        const { minAmount, maxAmount } = this.p;
        if (minAmount == null && maxAmount == null) return '—';
        if (maxAmount == null) return 'From ' + money(minAmount);
        if (minAmount == null) return 'Up to ' + money(maxAmount);
        return money(minAmount) + ' – ' + money(maxAmount);
    }

    get amountLabel() {
        return this.isSavings ? 'Opening deposit' : 'Loan amount';
    }

    get termText() {
        const { minTerm, maxTerm } = this.p;
        if (minTerm == null && maxTerm == null) return '—';
        if (maxTerm == null) return 'From ' + minTerm + ' months';
        if (minTerm == null) return 'Up to ' + maxTerm + ' months';
        return minTerm + ' – ' + maxTerm + ' months';
    }

    get termHint() {
        const { minTerm, maxTerm } = this.p;
        if (minTerm == null || maxTerm == null) return null;
        const years = (m) => (m % 12 === 0 ? m / 12 + (m === 12 ? ' year' : ' years') : m + ' mo');
        return years(minTerm) + ' to ' + years(maxTerm);
    }

    get rateText() {
        return this.p.rate == null ? '—' : this.p.rate + '% per year';
    }

    get rateHint() {
        return this.p.rate == null ? 'No list rate set' : 'Current list rate';
    }

    get ageText() {
        return this.p.minAge == null ? '—' : this.p.minAge + '+ years';
    }

    // ---------- website content ----------

    get isEn() {
        return this.lang === 'en';
    }

    get isEs() {
        return this.lang === 'es';
    }

    get enClass() {
        return this.lang === 'en' ? 'seg seg-on' : 'seg';
    }

    get esClass() {
        return this.lang === 'es' ? 'seg seg-on' : 'seg';
    }

    showEn() {
        this.lang = 'en';
    }

    showEs() {
        this.lang = 'es';
    }

    // ---------- website content editing ----------

    get contentPanelClass() {
        return this.editingContent ? 'surface panel panel-editing' : 'surface panel';
    }

    get showContentEdit() {
        return this.p.canEditProduct && !this.editingContent && !this.content.isEmpty;
    }

    get draft() {
        return this.drafts ? this.drafts[this.lang] : {};
    }

    get editingNote() {
        return 'Editing the ' + (this.lang === 'es' ? 'Spanish' : 'English') + ' text · switch language above to edit the other one';
    }

    get saveContentLabel() {
        return this.savingContent ? 'Saving…' : 'Save text';
    }

    startContentEdit() {
        const pick = (c) => ({
            tagline: c?.tagline || '',
            description: c?.description || '',
            benefits: c?.benefits || '',
            requirements: c?.requirements || ''
        });
        this.drafts = { en: pick(this.p.en), es: pick(this.p.es) };
        this.editingContent = true;
    }

    cancelContentEdit() {
        this.editingContent = false;
        this.drafts = undefined;
    }

    handleDraft(event) {
        const field = event.target.dataset.field;
        this.drafts = {
            ...this.drafts,
            [this.lang]: { ...this.drafts[this.lang], [field]: event.detail.value }
        };
    }

    async saveContent() {
        const fields = { Id: this.recordId };
        ['en', 'es'].forEach((lang) => {
            Object.entries(CONTENT_FIELDS[lang]).forEach(([key, api]) => {
                const value = (this.drafts[lang][key] || '').trim();
                fields[api] = value || null;
            });
        });
        this.savingContent = true;
        try {
            await updateRecord({ fields });
            this.toast('success', 'Saved', 'Website text updated in English and Spanish.');
            this.editingContent = false;
            this.drafts = undefined;
            await this.load();
        } catch (e) {
            const output = e?.body?.output || {};
            const messages = [
                ...(output.errors || []).map((x) => x.message),
                ...Object.values(output.fieldErrors || {}).flat().map((x) => x.message)
            ];
            this.toast('error', 'Not saved', messages.join(' ') || e?.body?.message || 'Something went wrong.');
        } finally {
            this.savingContent = false;
        }
    }

    get content() {
        const c = (this.lang === 'es' ? this.p.es : this.p.en) || {};
        const benefits = lines(c.benefits);
        const requirements = lines(c.requirements);
        return {
            name: c.name,
            tagline: c.tagline,
            description: c.description,
            benefits,
            requirements,
            hasBenefits: benefits.length > 0,
            hasRequirements: requirements.length > 0,
            isEmpty: !c.tagline && !c.description && !benefits.length && !requirements.length
        };
    }

    // ---------- documents ----------

    get hasDocuments() {
        return this.p.documents && this.p.documents.length > 0;
    }

    get requiredCount() {
        return (this.p.documents || []).filter((d) => d.required && d.active).length;
    }

    get optionalCount() {
        return (this.p.documents || []).filter((d) => !d.required && d.active).length;
    }

    get inactiveCount() {
        return (this.p.documents || []).filter((d) => !d.active).length;
    }

    get documentItems() {
        const docs = this.p.documents || [];
        const readOnly = !this.p.canManageDocuments;
        return docs.map((d, i) => {
            const rules = (d.rules || []).filter((r) => r.active);
            return {
                ...d,
                index: i + 1,
                first: i === 0,
                last: i === docs.length - 1,
                readOnly,
                inactive: !d.active,
                rowClass: d.active ? 'req-row' : 'req-row req-inactive',
                reqClass: d.required ? 'seg seg-on' : 'seg',
                optClass: d.required ? 'seg' : 'seg seg-on',
                reqPressed: d.required ? 'true' : 'false',
                optPressed: d.required ? 'false' : 'true',
                toggleLabel: d.active ? 'Deactivate (stop asking for it)' : 'Activate',
                toggleIcon: d.active ? 'utility:hide' : 'utility:preview',
                usedText: d.usedCount ? 'Used in ' + d.usedCount + (d.usedCount === 1 ? ' application' : ' applications') : null,
                hasRules: rules.length > 0,
                ruleChips: rules.map((r) => {
                    const compares = r.fieldLabels && r.fieldLabels.length > 0;
                    return {
                        key: r.id,
                        name: r.name,
                        icon: compares ? 'utility:link' : 'utility:preview',
                        cls: r.mustPass ? 'check-chip' : 'check-chip check-soft',
                        title: (compares ? 'Compares: ' + r.fieldLabels.join(', ') : 'Visual check')
                            + (r.mustPass ? ' · must pass' : ' · advisory')
                            + (r.mismatchReason ? ' · if it fails: ' + r.mismatchReason : '')
                    };
                })
            };
        });
    }

    findDocument(id) {
        return (this.p.documents || []).find((d) => d.id === id);
    }

    async openDocumentModal(document) {
        const result = await OptimaProductDocumentModal.open({
            size: 'medium',
            label: document ? 'Edit document' : 'Add document',
            productId: this.recordId,
            productName: this.p.name,
            compareOptions: this.p.compareOptions || [],
            document
        });
        if (result === 'saved') {
            this.toast('success', document ? 'Document updated' : 'Document added', (document ? document.name : 'The document') + ' is saved.');
            await this.load();
        }
    }

    addDocument() {
        this.openDocumentModal(null);
    }

    editDocument(event) {
        this.openDocumentModal(this.findDocument(event.currentTarget.dataset.id));
    }

    async setRequired(event) {
        const { id, required } = event.currentTarget.dataset;
        const doc = this.findDocument(id);
        const value = required === 'true';
        if (!doc || doc.required === value) {
            return;
        }
        // Show the change at once; the server confirms it.
        this.p = { ...this.p, documents: this.p.documents.map((d) => (d.id === id ? { ...d, required: value } : d)) };
        await this.run(() => setDocumentRequired({ documentId: id, required: value }));
    }

    async handleMenu(event) {
        const id = event.currentTarget.dataset.id;
        const doc = this.findDocument(id);
        const action = event.detail.value;
        if (action === 'edit') {
            this.openDocumentModal(doc);
        } else if (action === 'up' || action === 'down') {
            await this.run(() => moveDocument({ documentId: id, direction: action === 'up' ? -1 : 1 }));
        } else if (action === 'toggle') {
            await this.run(() => setDocumentActive({ documentId: id, active: !doc.active }),
                doc.active ? doc.name + ' is no longer asked for on new applications.' : doc.name + ' is active again.');
        } else if (action === 'delete') {
            const ok = await LightningConfirm.open({
                label: 'Delete document',
                message: 'Delete "' + doc.name + '" and its checks? This cannot be undone.',
                theme: 'error'
            });
            if (ok) {
                await this.run(() => deleteProductDocument({ documentId: id }), doc.name + ' was deleted.');
            }
        }
    }

    async run(action, successMessage) {
        try {
            await action();
            if (successMessage) {
                this.toast('success', 'Saved', successMessage);
            }
        } catch (e) {
            this.toast('error', 'Not saved', e?.body?.message || e?.message || 'Something went wrong.');
        }
        await this.load();
    }

    toast(variant, title, message) {
        this.dispatchEvent(new ShowToastEvent({ variant, title, message }));
    }

    // ---------- applications ----------

    get hasApplications() {
        return this.p.applicationCount > 0;
    }

    get statusRows() {
        const total = this.p.applicationCount || 1;
        return [...(this.p.statusCounts || [])]
            .sort((a, b) => STATUS_ORDER.indexOf(a.status) - STATUS_ORDER.indexOf(b.status))
            .map((s) => {
                const tone = STATUS_TONE[s.status] || 'grey';
                return {
                    ...s,
                    key: s.status || 'none',
                    label: s.status || 'No status',
                    barClass: 'bar-fill fill-' + tone,
                    barStyle: 'width:' + Math.max(4, Math.round((s.count / total) * 100)) + '%'
                };
            });
    }

    get recentRows() {
        return (this.p.recentApplications || []).map((a) => ({
            ...a,
            applicantName: a.applicant || '—',
            detail: [a.amount != null ? money(a.amount) : null, a.termMonths ? a.termMonths + ' months' : null]
                .filter(Boolean)
                .join(' · '),
            chipClass: 'doc-chip chip-' + (STATUS_TONE[a.status] || 'grey')
        }));
    }

    get hasRecent() {
        return this.p.recentApplications && this.p.recentApplications.length > 0;
    }

    // ---------- navigation and edit ----------

    openRecord(event) {
        const { id, object } = event.currentTarget.dataset;
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: id, objectApiName: object, actionName: 'view' }
        });
    }

    async openEdit() {
        const result = await OptimaRecordEditModal.open({
            size: 'medium',
            label: 'Edit ' + this.p.name,
            kicker: 'Edit product',
            heading: this.p.name,
            subheading: this.subtitle,
            icon: 'utility:product',
            objectApiName: 'Product2',
            recordId: this.recordId,
            sections: EDIT_SECTIONS
        });
        if (result === 'saved') {
            this.toast('success', 'Saved', this.p.name + ' was updated.');
            await this.load();
            try {
                await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
            } catch (e) {
                // The standard tabs refresh on their next load.
            }
        }
    }
}
