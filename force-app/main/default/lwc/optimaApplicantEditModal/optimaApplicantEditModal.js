import { api } from 'lwc';
import LightningModal from 'lightning/modal';

/** Record edit form (Applicant by default), opened at page level so the record page never clips it. */
export default class OptimaApplicantEditModal extends LightningModal {
    @api recordId;
    @api objectApiName = 'Applicant';
    @api heading;
    @api fields = [];

    saving = false;

    save() {
        this.saving = true;
        this.refs.form.submit();
    }

    handleSuccess() {
        this.close('saved');
    }

    handleError() {
        this.saving = false;
    }

    cancel() {
        this.close();
    }
}
