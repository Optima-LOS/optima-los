import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import getApplicant from '@salesforce/apex/OptimaApplicantRecordController.getApplicant';
import revealIdentity from '@salesforce/apex/OptimaApplicantRecordController.revealIdentity';
import OptimaRecordEditModal from 'c/optimaRecordEditModal';

const EDIT_SECTIONS = [
    {
        title: 'Personal details',
        description: 'As shown on the applicant’s ID document.',
        fields: ['FirstName', 'LastName', 'BirthDate', 'Gender__c', 'Marital_Status__c', 'Nationality__c', 'Role', 'Preferred_Language__c']
    },
    {
        title: 'Contact',
        description: 'Where Optima sends codes, links and updates.',
        fields: ['Email', 'Phone']
    },
    {
        title: 'Address',
        fields: [{ name: 'Address_Line__c', span: 2 }, 'Municipality__c', 'Department__c']
    },
    {
        title: 'Employment and income',
        description: 'Used to assess repayment capacity.',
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

    connectedCallback() {
        this.load();
    }

    load = async () => {
        this.loading = !this.a;
        try {
            this.a = await getApplicant({ recordId: this.recordId });
            this.errorMessage = undefined;
        } catch (e) {
            this.errorMessage = e?.body?.message || e?.message || 'Something went wrong.';
        } finally {
            this.loading = false;
        }
    };

    get initials() {
        return (this.a?.name || '?').split(' ').filter(Boolean).slice(0, 2).map((p) => p[0].toUpperCase()).join('');
    }

    get typeLabel() {
        return this.a.applicantType || 'Applicant';
    }

    get hasIncome() {
        return this.a.monthlyIncome !== null && this.a.monthlyIncome !== undefined;
    }

    get gender() { return dash(this.a.gender); }
    get maritalStatus() { return dash(this.a.maritalStatus); }
    get nationality() { return dash(this.a.nationality); }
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
        return this.identity ? 'Hide' : 'Show';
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
            this.dispatchEvent(new ShowToastEvent({ variant: 'error', title: 'Not available', message: e?.body?.message || 'No access.' }));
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
            let detail = status;
            if (d.fileName) detail = status + ' · ' + d.fileName;
            if (status === 'Rejected' && d.reviewerComments) detail = 'Rejected · ' + d.reviewerComments;
            return { ...d, status, icon, iconClass, chipClass, detail, optional: !d.required };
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
            label: 'Edit ' + this.a.name,
            kicker: 'Edit applicant',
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
        this.dispatchEvent(new ShowToastEvent({ variant: 'success', title: 'Saved', message: this.a.name + ' was updated.' }));
        this.identity = undefined;
        await this.load();
        try {
            await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
        } catch (e) {
            // The standard tabs refresh on their next load.
        }
    }
}