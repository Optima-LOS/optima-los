import { api } from 'lwc';
import LightningModal from 'lightning/modal';
import saveDocument from '@salesforce/apex/OptimaProductDocumentAdmin.saveDocument';

let nextKey = 0;
const key = () => 'rule-' + nextKey++;

/** Add or edit one product document and its verification checks, in a single form. */
export default class OptimaProductDocumentModal extends LightningModal {
    @api productId;
    @api compareOptions = [];

    form = { name: '', nameEs: '', help: '', helpEs: '', code: '', required: true, active: true };
    rules = [];
    docId;
    saving = false;
    errorMessage;
    codeTouched = false;

    @api
    get document() {
        return this._document;
    }
    set document(value) {
        this._document = value;
        if (value) {
            this.docId = value.id;
            this.codeTouched = true;
            this.form = {
                name: value.name || '',
                nameEs: value.nameEs || '',
                help: value.help || '',
                helpEs: value.helpEs || '',
                code: value.code || '',
                required: value.required === true,
                active: value.active !== false
            };
            this.rules = (value.rules || []).map((r) => ({
                key: key(),
                id: r.id,
                name: r.name || '',
                fields: [...(r.fields || [])],
                mismatchReason: r.mismatchReason || '',
                mustPass: r.mustPass !== false,
                active: r.active !== false
            }));
        }
    }

    get heading() {
        return this.docId ? 'Edit document' : 'Add document';
    }

    get saveLabel() {
        return this.saving ? 'Saving…' : 'Save';
    }

    // ---------- document fields ----------

    handleField(event) {
        const field = event.target.dataset.field;
        const value = event.target.type === 'toggle' ? event.target.checked : event.target.value;
        this.form = { ...this.form, [field]: value };
        if (field === 'code') {
            this.codeTouched = true;
        }
        if (field === 'name' && !this.codeTouched) {
            this.form = { ...this.form, code: this.codeFrom(value) };
        }
    }

    codeFrom(name) {
        return (name || '').trim().replace(/[^A-Za-z0-9]+/g, '_').replace(/^_+|_+$/g, '').slice(0, 80);
    }

    // ---------- checks ----------

    get hasRules() {
        return this.rules.length > 0;
    }

    get ruleViews() {
        return this.rules.map((r, i) => {
            const selected = new Set(r.fields);
            return {
                ...r,
                number: i + 1,
                cardClass: r.active ? 'rule' : 'rule rule-off',
                kind: selected.size ? 'Compares with the applicant’s data' : 'Visual check (no data compared)',
                options: (this.compareOptions || []).map((o) => ({
                    ...o,
                    key: r.key + '-' + o.value,
                    pressed: selected.has(o.value) ? 'true' : 'false',
                    cls: selected.has(o.value) ? 'opt opt-on' : 'opt'
                }))
            };
        });
    }

    updateRule(ruleKey, changes) {
        this.rules = this.rules.map((r) => (r.key === ruleKey ? { ...r, ...changes } : r));
    }

    handleRuleField(event) {
        const { key: ruleKey, field } = event.target.dataset;
        const value = event.target.type === 'toggle' ? event.target.checked : event.target.value;
        this.updateRule(ruleKey, { [field]: value });
    }

    toggleOption(event) {
        const { key: ruleKey, value } = event.currentTarget.dataset;
        const rule = this.rules.find((r) => r.key === ruleKey);
        const fields = rule.fields.includes(value) ? rule.fields.filter((f) => f !== value) : [...rule.fields, value];
        const order = (this.compareOptions || []).map((o) => o.value);
        fields.sort((a, b) => order.indexOf(a) - order.indexOf(b));
        this.updateRule(ruleKey, { fields });
    }

    addRule() {
        this.rules = [
            ...this.rules,
            { key: key(), id: null, name: '', fields: [], mismatchReason: '', mustPass: true, active: true }
        ];
    }

    removeRule(event) {
        const ruleKey = event.currentTarget.dataset.key;
        this.rules = this.rules.filter((r) => r.key !== ruleKey);
    }

    // ---------- save ----------

    async save() {
        this.errorMessage = undefined;
        if (!this.form.name.trim()) {
            this.errorMessage = 'Enter the document name.';
            return;
        }
        if (this.rules.some((r) => !r.name.trim())) {
            this.errorMessage = 'Every check needs a name.';
            return;
        }
        this.saving = true;
        try {
            const payload = {
                id: this.docId || null,
                productId: this.productId,
                ...this.form,
                rules: this.rules.map((r) => ({
                    id: r.id || null,
                    name: r.name,
                    fields: r.fields,
                    mismatchReason: r.mismatchReason,
                    mustPass: r.mustPass,
                    active: r.active
                }))
            };
            await saveDocument({ payload: JSON.stringify(payload) });
            this.close('saved');
        } catch (e) {
            this.errorMessage = e?.body?.message || e?.message || 'The document could not be saved.';
        } finally {
            this.saving = false;
        }
    }

    cancel() {
        this.close();
    }
}
