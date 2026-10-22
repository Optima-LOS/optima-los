import { api, wire } from 'lwc';
import LightningModal from 'lightning/modal';
import { getObjectInfo, getPicklistValuesByRecordType } from 'lightning/uiObjectInfoApi';
import { getRecord, updateRecord } from 'lightning/uiRecordApi';
import { makeT, isSpanish } from 'c/optimaLosI18n';
import LABELS from './labels';

const t = makeT(LABELS);
const L = isSpanish ? { ...LABELS.en, ...LABELS.es } : LABELS.en;

const NUMBER_TYPES = new Set(['Double', 'Currency', 'Int', 'Percent']);
const TEXT_INPUT_TYPES = { Email: 'email', Phone: 'tel', Url: 'url', String: 'text' };

/**
 * Optima record editor in a page-level modal: sticky header and footer, numbered sections and
 * Optima-styled inputs built from the object's field definitions (labels, help, picklists).
 * Saves only the changed fields through the standard record API.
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
    picklists = {};
    original = {};
    values = {};
    loaded = false;
    saving = false;
    errorMessage;

    get L() {
        return L;
    }

    get fieldNames() {
        return (this.sections || []).flatMap((s) => (s.fields || []).map((f) => (typeof f === 'string' ? f : f.name)));
    }

    get qualifiedFields() {
        return this.fieldNames.map((f) => this.objectApiName + '.' + f);
    }

    get recordTypeId() {
        return this.info?.defaultRecordTypeId;
    }

    @wire(getObjectInfo, { objectApiName: '$objectApiName' })
    wiredInfo({ data, error }) {
        if (data) {
            this.info = data;
        } else if (error) {
            this.errorMessage = t('formLoadError');
        }
    }

    @wire(getPicklistValuesByRecordType, { objectApiName: '$objectApiName', recordTypeId: '$recordTypeId' })
    wiredPicklists({ data }) {
        if (data) {
            this.picklists = data.picklistFieldValues || {};
        }
    }

    @wire(getRecord, { recordId: '$recordId', optionalFields: '$qualifiedFields' })
    wiredRecord({ data, error }) {
        if (data && !this.loaded) {
            const values = {};
            this.fieldNames.forEach((f) => {
                const v = data.fields[f] ? data.fields[f].value : null;
                values[f] = v === undefined ? null : v;
            });
            this.original = values;
            this.values = { ...values };
            this.loaded = true;
        } else if (error) {
            this.errorMessage = t('recordLoadError');
        }
    }

    get ready() {
        return this.loaded && !!this.info;
    }

    get sectionViews() {
        const fields = this.info?.fields || {};
        return (this.sections || []).map((s, i) => ({
            ...s,
            key: 'section-' + i,
            number: i + 1,
            fields: (s.fields || [])
                .map((f) => this.fieldView(typeof f === 'string' ? f : f.name, f.span, fields))
                .filter(Boolean)
        }));
    }

    fieldView(name, span, fields) {
        const meta = fields[name];
        if (!meta) {
            return null;
        }
        const type = meta.dataType;
        const value = this.values[name];
        const readOnly = !meta.updateable;
        const view = {
            name,
            label: meta.label,
            help: meta.inlineHelpText,
            required: meta.required && type !== 'Boolean' && !readOnly,
            readOnly,
            cls: span === 2 ? 'm-field span-2' : 'm-field',
            maxLength: meta.length || null,
            isText: false,
            isNumber: false,
            isDate: false,
            isTextarea: false,
            isPicklist: false,
            isLookup: false,
            isToggle: false
        };
        if (type === 'Boolean') {
            view.isToggle = true;
            view.checked = value ? 'true' : 'false';
            view.stateLabel = value ? t('yes') : t('no');
        } else if (type === 'Picklist') {
            view.isPicklist = true;
            const options = (this.picklists[name]?.values || []).map((o) => ({ label: o.label, value: o.value }));
            view.options = view.required ? options : [{ label: t('none'), value: '' }, ...options];
            view.value = value === null ? '' : value;
        } else if (type === 'Reference' && meta.referenceToInfos?.length) {
            view.isLookup = true;
            view.lookupObject = meta.referenceToInfos[0].apiName;
            view.value = value || null;
        } else if (type === 'TextArea') {
            view.isTextarea = true;
            view.value = value || '';
        } else if (NUMBER_TYPES.has(type)) {
            view.isNumber = true;
            view.value = value === null ? '' : value;
            view.step = meta.scale > 0 ? String(1 / 10 ** meta.scale) : '1';
        } else if (type === 'Date') {
            view.isDate = true;
            view.value = value || '';
        } else {
            view.isText = true;
            view.inputType = TEXT_INPUT_TYPES[type] || 'text';
            view.value = value || '';
        }
        return view;
    }

    handleInput(event) {
        const field = event.target.dataset.field;
        this.values = { ...this.values, [field]: event.detail.value };
    }

    handleLookup(event) {
        const field = event.target.dataset.field;
        this.values = { ...this.values, [field]: event.detail.recordId || null };
    }

    toggle(event) {
        const field = event.currentTarget.dataset.field;
        this.values = { ...this.values, [field]: !this.values[field] };
    }

    get saveLabel() {
        return this.saving ? t('saving') : t('saveChanges');
    }

    get saveDisabled() {
        return this.saving || !this.ready;
    }

    normalize(field, value) {
        const type = this.info.fields[field]?.dataType;
        if (value === '' || value === undefined) {
            return null;
        }
        if (NUMBER_TYPES.has(type) && value !== null) {
            return Number(value);
        }
        return value;
    }

    async save() {
        this.errorMessage = undefined;
        const inputs = [...this.template.querySelectorAll('[data-validate]')];
        const valid = inputs.reduce((ok, input) => input.reportValidity() && ok, true);
        if (!valid) {
            this.errorMessage = t('checkFields');
            return;
        }
        const changed = {};
        this.fieldNames.forEach((f) => {
            const next = this.normalize(f, this.values[f]);
            const before = this.normalize(f, this.original[f]);
            if (next !== before && this.info.fields[f]?.updateable) {
                changed[f] = next;
            }
        });
        if (!Object.keys(changed).length) {
            this.close();
            return;
        }
        this.saving = true;
        try {
            await updateRecord({ fields: { Id: this.recordId, ...changed } });
            this.close('saved');
        } catch (e) {
            const output = e?.body?.output || {};
            const messages = [
                ...(output.errors || []).map((x) => x.message),
                ...Object.values(output.fieldErrors || {}).flat().map((x) => x.message)
            ];
            this.errorMessage = messages.join(' ') || e?.body?.message || t('saveError');
        } finally {
            this.saving = false;
        }
    }

    cancel() {
        this.close();
    }
}