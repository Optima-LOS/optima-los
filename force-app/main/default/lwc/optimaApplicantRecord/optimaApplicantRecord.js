import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import getApplicant from '@salesforce/apex/OptimaApplicantRecordController.getApplicant';
import revealIdentity from '@salesforce/apex/OptimaApplicantRecordController.revealIdentity';
import OptimaRecordEditModal from 'c/optimaRecordEditModal';
import { makeT, valueLabel, isSpanish } from 'c/optimaLosI18n';
import LABELS from './labels';

const t = makeT(LABELS);
const L = isSpanish ? { ...LABELS.en, ...LABELS.es } : LABELS.en;
// Spanish labels for applicant values the shared map does not cover.
const LOCAL_ES = {
    'Primary Applicant': 'Solicitante principal',
    'Co-Applicant': 'Cosolicitante',
    Guarantor: 'Fiador',
    Spouse: 'Cónyuge',
    Salvadoran: 'Salvadoreña',
    Other: 'Otra'
};
const label = (v) => (isSpanish && LOCAL_ES[v] != null ? LOCAL_ES[v] : valueLabel(v));
const docStatus = (v) => (isSpanish && v === 'Rejected' ? 'Rechazado' : valueLabel(v));

const EDIT_SECTIONS = [
    {
        title: t('secPersonal'),
        description: t('secPersonalDesc'),
        fields: ['FirstName', 'LastName', 'BirthDate', 'Gender__c', 'Marital_Status__c', 'Nationality__c', 'Role', 'Preferred_Language__c']
    },
    {
        title: t('secContact'),
        description: t('secContactDesc'),
        fields: ['Email', 'Phone']
    },
    {
        title: t('secAddress'),
        fields: [{ name: 'Address_Line__c', span: 2 }, 'Municipality__c', 'Department__c']
    },
    {
        title: t('secBusiness'),
        description: t('secBusinessDesc'),
        fields: ['Employment_Type__c', 'Occupation__c', { name: 'Employer_Business_Name__c', span: 2 }, 'Monthly_Income__c', 'Years_In_Business__c']
    }
];

const dash = (v) => (v === null || v === undefined || v === '' ? '—' : v);

export default class OptimaApplicantRecord extends NavigationMixin(LightningElement) {
    @api recordId;

    a;
    loading = true;
    errorMessage;
    identity;

    get L() {
        return L;
    }

    connectedCallback() {
        this.load();
    }

    load = async () => {
        this.loading = !this.a;
        try {
            this.a = await getApplicant({ recordId: this.recordId });
            this.errorMessage = undefined;
        } catch (e) {
            this.errorMessage = e?.body?.message || e?.message || t('genericError');
        } finally {
            this.loading = false;
        }
    };

    get initials() {
        return (this.a?.name || '?').split(' ').filter(Boolean).slice(0, 2).map((p) => p[0].toUpperCase()).join('');
    }

    get typeLabel() {
        return this.a.applicantType ? label(this.a.applicantType) : t('kicker');
    }

    get applicationStatusLabel() {
        return valueLabel(this.a.applicationStatus);
    }

    get ageText() {
        return t('years', { n: this.a.age });
    }

    get uploadedText() {
        return t('uploaded', { uploaded: this.uploadedCount, total: this.documentCount });
    }

    get hasIncome() {
        return this.a.monthlyIncome !== null && this.a.monthlyIncome !== undefined;
    }

    get gender() { return dash(valueLabel(this.a.gender)); }
    get maritalStatus() { return dash(valueLabel(this.a.maritalStatus)); }
    get nationality() { return dash(label(this.a.nationality)); }
    get language() { return dash(this.a.language); }
    get addressLine() { return dash(this.a.addressLine); }
    get municipality() { return dash(this.a.municipality); }
    get department() { return dash(this.a.department); }
    get employmentType() { return dash(this.a.employmentType); }
    get employer() { return dash(this.a.employer); }
    get occupation() { return dash(this.a.occupation); }
    get yearsInBusiness() { return dash(this.a.yearsInBusiness); }

    // ---------- identity ----------

    get duiText() {
        return dash(this.identity ? this.identity.dui : this.a.duiMasked);
    }

    get nitText() {
        return dash(this.identity ? this.identity.nit : this.a.nitMasked);
    }

    get canReveal() {
        return !!(this.a.duiMasked || this.a.nitMasked);
    }

    get revealLabel() {
        return this.identity ? t('hide') : t('show');
    }

    get revealed() {
        return this.identity ? 'true' : 'false';
    }

    get revealIcon() {
        return this.identity ? 'utility:hide' : 'utility:preview';
    }

    get mailtoHref() {
        return 'mailto:' + this.a.email;
    }

    get telHref() {
        return 'tel:' + String(this.a.mobile).replace(/[^+0-9]/g, '');
    }

    async reveal() {
        if (this.identity) {
            this.identity = undefined;
            return;
        }
        try {
            this.identity = await revealIdentity({ recordId: this.recordId });
        } catch (e) {
            this.dispatchEvent(new ShowToastEvent({ variant: 'error', title: t('notAvailable'), message: e?.body?.message || t('noAccess') }));
        }
    }

    // ---------- documents ----------

    get hasDocuments() {
        return this.a.documents && this.a.documents.length > 0;
    }

    get documentCount() {
        return (this.a.documents || []).length;
    }

    get uploadedCount() {
        return (this.a.documents || []).filter((d) => d.contentDocumentId).length;
    }

    get documentItems() {
        return (this.a.documents || []).map((d) => {
            const status = d.status || 'Pending';
            let icon = 'utility:clock';
            let iconClass = 'doc-icon-tile tile-grey';
            let chipClass = 'doc-chip chip-grey';
            if (status === 'Uploaded') {
                icon = 'utility:upload';
                iconClass = 'doc-icon-tile tile-sky';
            } else if (status === 'Verified') {
                icon = 'utility:success';
                iconClass = 'doc-icon-tile tile-green';
            } else if (status === 'Rejected') {
                icon = 'utility:error';
                iconClass = 'doc-icon-tile tile-red';
                chipClass = 'doc-chip chip-red';
            } else if (d.required) {
                icon = 'utility:warning';
                iconClass = 'doc-icon-tile tile-amber';
                chipClass = 'doc-chip chip-amber';
            }
            const statusLabel = docStatus(status);
            let detail = statusLabel;
            if (d.fileName) detail = statusLabel + ' · ' + d.fileName;
            if (status === 'Rejected' && d.reviewerComments) detail = docStatus('Rejected') + ' · ' + d.reviewerComments;
            return { ...d, status, statusLabel, icon, iconClass, chipClass, detail, optional: !d.required };
        });
    }

    previewFile(event) {
        this[NavigationMixin.Navigate]({
            type: 'standard__namedPage',
            attributes: { pageName: 'filePreview' },
            state: { selectedRecordId: event.currentTarget.dataset.id }
        });
    }

    openApplication() {
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: this.a.applicationId, objectApiName: 'ApplicationForm', actionName: 'view' }
        });
    }

    // ---------- edit ----------

    async openEdit() {
        const result = await OptimaRecordEditModal.open({
            size: 'medium',
            label: t('editLabel', { name: this.a.name }),
            kicker: t('editKicker'),
            heading: this.a.name,
            subheading: [this.a.applicationName, this.a.productName].filter(Boolean).join(' · '),
            icon: 'utility:user',
            objectApiName: 'Applicant',
            recordId: this.recordId,
            sections: EDIT_SECTIONS
        });
        if (result === 'saved') {
            await this.handleEditSuccess();
        }
    }

    async handleEditSuccess() {
        this.dispatchEvent(new ShowToastEvent({ variant: 'success', title: t('saved'), message: t('savedMsg', { name: this.a.name }) }));
        this.identity = undefined;
        await this.load();
        try {
            await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
        } catch (e) {
            // The standard tabs refresh on their next load.
        }
    }
}