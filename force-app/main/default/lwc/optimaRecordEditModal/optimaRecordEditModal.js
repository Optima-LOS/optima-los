import { api, wire } from 'lwc';
import LightningModal from 'lightning/modal';
import { getObjectInfo } from 'lightning/uiObjectInfoApi';

/**
 * Optima record editor in a page-level modal: sticky header and footer, numbered sections,
 * our own labels and help text (from the object's field definitions), Salesforce saving.
 *
 * sections: [{ title, description, fields: ['FieldApi' | { name: 'FieldApi', span: 2 }] }]
 */
export default class OptimaRecordEditModal extends LightningModal {
    @api recordId;
    @api objectApiName;
    @api kicker;
    @api heading;
    @api subheading;
    @api icon = 'utility:edit';
    @api sections = [];

    info;
    saving = false;
    errorMessage;

    @wire(getObjectInfo, { objectApiName: '$objectApiName' })
    wiredInfo({ data }) {
        if (data) {
            this.info = data;
        }
    }

    get sectionViews() {
        const fields = this.info?.fields || {};
        return (this.sections || []).map((s, i) => ({
            ...s,
            key: 'section-' + i,
            number: i + 1,
            fields: (s.fields || []).map((f) => {
                const name = typeof f === 'string' ? f : f.name;
                const meta = fields[name];
                return {
                    name,
                    label: meta?.label || name,
                    help: meta?.inlineHelpText,
                    required: meta?.required === true,
                    cls: f.span === 2 ? 'm-field span-2' : 'm-field'
                };
            })
        }));
    }

    get saveLabel() {
        return this.saving ? 'Saving…' : 'Save changes';
    }

    save() {
        this.errorMessage = undefined;
        const inputs = [...this.template.querySelectorAll('lightning-input-field')];
        const valid = inputs.reduce((ok, input) => input.reportValidity() && ok, true);
        if (!valid) {
            this.errorMessage = 'Check the highlighted fields.';
            return;
        }
        this.saving = true;
        this.refs.form.submit();
    }

    handleSuccess() {
        this.saving = false;
        this.close('saved');
    }

    handleError(event) {
        this.saving = false;
        const detail = event.detail || {};
        const fieldErrors = Object.values(detail.output?.fieldErrors || {})
            .flat()
            .map((e) => e.message);
        const pageErrors = (detail.output?.errors || []).map((e) => e.message);
        this.errorMessage = [...pageErrors, ...fieldErrors].join(' ') || detail.detail || detail.message || 'The changes could not be saved.';
    }

    cancel() {
        this.close();
    }
}
