import { LightningElement, api, wire } from 'lwc';
import getProducts from '@salesforce/apex/OptimaPortalController.getProducts';
import { LABELS, OPTIONS, format, getLang, localizedOptions, subscribe } from 'c/optimaI18n';
import {
    DUI_NUMBER_PATTERN,
    NIT_PATTERN,
    ageFrom,
    formatCurrency,
    formatDuiNumber,
    formatNit,
    isValidPhone,
    localizeProduct,
    normalizePhone,
    siteUrl
} from 'c/optimaShared';

// Nobody under 18 can apply on the website; a product can only raise this.
const LEGAL_MIN_AGE = 18;

// Prefilled when the applicant has none saved yet; the customer can change it.
const DEFAULT_NATIONALITY = 'El Salvador';

// Order on screen: identity, contact, address, employment — "Your request" (product + amounts) comes last.
const SECTIONS = [
    {
        key: 'identity',
        titleKey: 'secIdentity',
        fields: [
            // Captured at registration: shown read-only here.
            { name: 'firstName', type: 'text', required: true, readonly: true, maxlength: 80 },
            { name: 'lastName', type: 'text', required: true, readonly: true, maxlength: 80 },
            // Salvadoran DUI only: 00000000-0.
            { name: 'dui', type: 'text', required: true, maxlength: 10, inputmode: 'numeric', placeholder: '00000000-0', hintKey: 'duiHint' },
            // DUI format (a Salvadoran adult's NIT is their DUI since 2022) or the 14-digit NIT (residents, foreigners).
            { name: 'nit', type: 'text', optional: true, maxlength: 17, inputmode: 'numeric', placeholder: '00000000-0', hintKey: 'nitHint' },
            { name: 'dateOfBirth', type: 'date', required: true },
            { name: 'gender', type: 'select', required: true, options: 'gender' },
            { name: 'maritalStatus', type: 'select', required: true, options: 'maritalStatus' },
            { name: 'nationality', type: 'text', required: true, maxlength: 80 }
        ]
    },
    {
        key: 'contact',
        titleKey: 'secContact',
        fields: [
            { name: 'email', type: 'email', readonly: true },
            { name: 'mobilePhone', type: 'tel', required: true, readonly: true, maxlength: 25, inputmode: 'tel' }
        ]
    },
    {
        key: 'address',
        titleKey: 'secAddress',
        fields: [
            { name: 'addressLine', type: 'text', required: true, maxlength: 255, wide: true, placeholderKey: 'addressPlaceholder' },
            { name: 'department', type: 'select', required: true, options: 'department' },
            { name: 'municipality', type: 'text', required: true, maxlength: 80 }
        ]
    },
    {
        key: 'employment',
        titleKey: 'secEmployment',
        fields: [
            // Customer type = Optima's segment (Negocios, Empresas, Personas); the choices follow the selected product.
            { name: 'employmentType', type: 'select', required: true, options: 'employmentType' },
            { name: 'occupation', type: 'text', optional: true, maxlength: 100, placeholderKey: 'occupationPlaceholder' },
            // Required for business customers (see businessCustomer).
            { name: 'employerName', type: 'text', optional: true, maxlength: 120 },
            { name: 'monthlyIncome', type: 'number', required: true, prefix: '$', min: 0, inputmode: 'decimal' },
            { name: 'yearsInBusiness', type: 'number', optional: true, min: 0, max: 99, inputmode: 'numeric' }
        ]
    }
];

const REQUIRED = SECTIONS.flatMap((section) => section.fields.filter((field) => field.required).map((field) => field.name));

export default class OptimaPersonalInfo extends LightningElement {
    @api saving = false;
    /** Page path of the product details page (opened in a new tab from "Your request"). */
    @api productDetailPath = '/product';

    lang = 'en';
    values = { nationality: DEFAULT_NATIONALITY };
    errors = {};
    products = [];
    selectedCode;
    _product;
    _applicant;
    _request;
    _requestSignature;

    /** ProductDTO currently on the application (the customer can switch it in "Your request"). */
    @api
    get product() {
        return this._product;
    }

    set product(value) {
        this._product = value;
        this.selectedCode = value ? value.code : null;
    }

    /** Request details already on the application: { requestedAmount, termMonths, loanPurpose, initialDeposit }. */
    @api
    get request() {
        return this._request;
    }

    set request(value) {
        // The page hands over a new object every time it re-renders (e.g. after each summary preview):
        // only reset the form when the saved values really changed, or the customer's edits are lost and
        // a loan with no saved amount keeps re-rendering forever.
        const previous = this._request;
        const unchanged = previous !== undefined
            && ['requestedAmount', 'termMonths', 'loanPurpose', 'initialDeposit'].every((name) => (previous || {})[name] === (value || {})[name]);
        this._request = value;
        if (unchanged) {
            return;
        }
        const data = value || {};
        const orBlank = (v) => (v === null || v === undefined ? '' : v);
        this.values = {
            ...this.values,
            requestedAmount: orBlank(data.requestedAmount),
            termMonths: orBlank(data.termMonths),
            loanPurpose: orBlank(data.loanPurpose),
            initialDeposit: orBlank(data.initialDeposit)
        };
    }

    @api
    get applicant() {
        return this._applicant;
    }

    set applicant(value) {
        this._applicant = value;
        const data = { ...(value || {}) };
        if (data.mobilePhone) {
            data.mobilePhone = normalizePhone(data.mobilePhone);
        }
        if (!data.nationality) {
            data.nationality = DEFAULT_NATIONALITY;
        }
        this.values = { ...this.values, ...data };
    }

    @wire(getProducts)
    wiredProducts({ data }) {
        if (data) {
            this.products = data;
        }
    }

    connectedCallback() {
        this.lang = getLang();
        this.unsubscribe = subscribe((lang) => {
            this.lang = lang;
            if (Object.keys(this.errors).length) {
                this.validate();
            }
        });
    }

    disconnectedCallback() {
        if (this.unsubscribe) {
            this.unsubscribe();
        }
    }

    get L() {
        return LABELS[this.lang];
    }

    get hasErrors() {
        return Object.keys(this.errors).length > 0;
    }

    /** The product selected in the dropdown (falls back to the application's product). */
    get activeProduct() {
        return this.products.find((product) => product.code === this.selectedCode) || this._product || null;
    }

    get isLoan() {
        const product = this.activeProduct;
        return Boolean(product && product.productType === 'Loan');
    }

    get minAge() {
        const product = this.activeProduct;
        return Math.max(LEGAL_MIN_AGE, (product && product.minAge) || 0);
    }

    /** Latest birth date allowed: today minus the minimum age (local date, YYYY-MM-DD). */
    get maxBirthDate() {
        const now = new Date();
        const latest = new Date(now.getFullYear() - this.minAge, now.getMonth(), now.getDate());
        const pad = (n) => String(n).padStart(2, '0');
        return `${latest.getFullYear()}-${pad(latest.getMonth() + 1)}-${pad(latest.getDate())}`;
    }

    /** Last section: the product (changeable) and what the customer is asking for. */
    get requestSection() {
        const product = this.activeProduct;
        if (!product) {
            return null;
        }
        const view = localizeProduct(product, this.lang);
        const fields = [];
        if (this.products.length) {
            fields.push({
                name: 'productCode',
                labelKey: 'product',
                type: 'product',
                required: true,
                wide: true,
                productOptions: this.products.map((option) => ({
                    value: option.code,
                    label: localizeProduct(option, this.lang).name,
                    selected: option.code === this.selectedCode
                })),
                description: view.tagline || view.description,
                // from=application: the product page hides its Apply buttons (already applying).
                detailUrl: siteUrl(this.productDetailPath, { product: product.code, from: 'application' })
            });
        }
        if (this.isLoan) {
            const amountHint = product.maxAmount
                ? format(this.L.amountFromTo, {
                      min: formatCurrency(product.minAmount, this.lang),
                      max: formatCurrency(product.maxAmount, this.lang)
                  })
                : format(this.L.errAmountMin, { min: formatCurrency(product.minAmount, this.lang) });
            fields.push(
                {
                    name: 'requestedAmount', type: 'range', required: true, prefix: '$', min: product.minAmount, max: product.maxAmount,
                    step: this.amountStep(product), inputmode: 'decimal', hint: product.maxAmount ? null : amountHint,
                    minLabel: formatCurrency(product.minAmount, this.lang), maxLabel: formatCurrency(product.maxAmount, this.lang)
                },
                {
                    name: 'termMonths', type: 'range', required: true, suffixKey: 'months', min: product.minTerm, max: product.maxTerm, step: 1,
                    inputmode: 'numeric', minLabel: `${product.minTerm} ${this.L.months}`, maxLabel: `${product.maxTerm} ${this.L.months}`
                },
                { name: 'loanPurpose', type: 'textarea', optional: true, wide: true, maxlength: 255, placeholderKey: 'loanPurposePlaceholder' }
            );
        } else {
            fields.push({
                name: 'initialDeposit',
                type: 'number',
                optional: true,
                prefix: '$',
                min: product.minAmount,
                step: 1,
                inputmode: 'decimal',
                hint: `${this.L.minimumOpening}: ${formatCurrency(product.minAmount, this.lang, 2)}`
            });
        }
        return { key: 'request', titleKey: 'regStepRequest', fields };
    }

    get allSections() {
        const request = this.requestSection;
        return request ? [...SECTIONS, request] : SECTIONS;
    }

    /** Customer types for the selected product's catalog category: Business → Negocios / Empresas, Personal → Personas. */
    get segmentOptions() {
        const category = this.activeProduct ? this.activeProduct.category : null;
        return OPTIONS.employmentType.filter((option) => !category || option.category === category);
    }

    /** The customer type on the form; a saved one that no longer fits the product is dropped, a single choice is preselected. */
    get segment() {
        const options = this.segmentOptions;
        const value = this.values.employmentType;
        if (options.some((option) => option.value === value)) {
            return value;
        }
        return options.length === 1 ? options[0].value : '';
    }

    get businessCustomer() {
        const segment = this.segment;
        return OPTIONS.employmentType.some((option) => option.value === segment && option.category === 'Business');
    }

    /** Earliest birth date offered in the calendar: 100 years ago. */
    get minBirthDate() {
        const now = new Date();
        const pad = (n) => String(n).padStart(2, '0');
        return `${now.getFullYear() - 100}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`;
    }

    get sections() {
        const maxBirthDate = this.maxBirthDate;
        const minBirthDate = this.minBirthDate;
        return this.allSections.map((section, index) => ({
            key: section.key,
            index: index + 1,
            title: this.L[section.titleKey],
            fields: section.fields.map((field) => {
                const error = this.errors[field.name];
                const classes = ['o-field'];
                if (error) {
                    classes.push('o-invalid');
                }
                if (field.wide) {
                    classes.push('wide');
                }
                const value = field.name === 'employmentType' ? this.segment : this.values[field.name];
                const segmentAllowed = (option) => this.segmentOptions.some((allowed) => allowed.value === option.value);
                const required = field.name === 'employerName' ? this.businessCustomer : field.required;
                return {
                    ...field,
                    required,
                    optional: field.optional && !required,
                    label: this.L[field.labelKey || field.name],
                    value: value === null || value === undefined ? '' : value,
                    error,
                    hint: field.hintKey ? this.L[field.hintKey] : field.hint || null,
                    placeholder: field.placeholderKey ? this.L[field.placeholderKey] : field.placeholder,
                    isProduct: field.type === 'product',
                    isSelect: field.type === 'select',
                    isTextarea: field.type === 'textarea',
                    isRange: field.type === 'range',
                    isDate: field.type === 'date',
                    suffix: field.suffixKey ? this.L[field.suffixKey] : null,
                    fillStyle: field.type === 'range' ? this.fill(value, field.min, field.max) : null,
                    options: field.options
                        ? localizedOptions(field.options, this.lang, value).filter((option) => field.name !== 'employmentType' || segmentAllowed(option))
                        : null,
                    max: field.type === 'date' ? maxBirthDate : field.max,
                    min: field.type === 'date' ? minBirthDate : field.min,
                    cssClass: classes.join(' '),
                    inputClass: field.prefix ? 'o-input has-prefix' : 'o-input'
                };
            })
        }));
    }

    /** Bigger steps for wide amount ranges, like the calculator. */
    amountStep(product) {
        return product.maxAmount - product.minAmount > 10000 ? 100 : 50;
    }

    /** Slider fill (navy up to the current value), as in the calculator. */
    fill(value, min, max) {
        const n = Number(value);
        const pct = max > min && value !== '' && !Number.isNaN(n) ? Math.min(100, Math.max(0, ((n - min) / (max - min)) * 100)) : 0;
        return `--fill: ${pct}%`;
    }

    /** A slider always has a value: start loans at a sensible amount and term when none is saved yet. */
    renderedCallback() {
        this.notifyRequestChange();
        const product = this.activeProduct;
        if (!this.isLoan || !product) {
            return;
        }
        const v = this.values;
        if (v.requestedAmount === '' || v.requestedAmount === null || v.requestedAmount === undefined
            || v.termMonths === '' || v.termMonths === null || v.termMonths === undefined) {
            const step = this.amountStep(product);
            const max = product.maxAmount || product.minAmount * 10;
            const amount = Math.min(max, Math.max(product.minAmount, Math.round((product.minAmount + (max - product.minAmount) * 0.2) / step) * step));
            const term = Math.min(product.maxTerm, Math.max(product.minTerm, 12));
            this.values = {
                ...v,
                requestedAmount: v.requestedAmount === '' || v.requestedAmount == null ? amount : v.requestedAmount,
                termMonths: v.termMonths === '' || v.termMonths == null ? term : v.termMonths
            };
        }
    }

    /** Tells the page the product, amount, term or deposit on the form changed, so the summary can follow before saving. */
    notifyRequestChange() {
        const v = this.values;
        const toNumber = (value) => (value === '' || value === null || value === undefined ? null : Number(value));
        const detail = {
            product: this.activeProduct,
            requestedAmount: toNumber(v.requestedAmount),
            termMonths: toNumber(v.termMonths),
            initialDeposit: toNumber(v.initialDeposit)
        };
        const signature = JSON.stringify([this.selectedCode, detail.requestedAmount, detail.termMonths, detail.initialDeposit]);
        if (signature !== this._requestSignature) {
            this._requestSignature = signature;
            this.dispatchEvent(new CustomEvent('productpreview', { detail }));
        }
    }

    handleProductChange(event) {
        const code = event.target.value;
        if (!code || code === this.selectedCode) {
            return;
        }
        const previousType = this.activeProduct ? this.activeProduct.productType : null;
        const previousSegment = this.segment;
        this.selectedCode = code;
        // A business type that doesn't fit the new product's category is dropped: its business details go with it.
        if (previousSegment && this.segment !== previousSegment) {
            this.values = { ...this.values, employmentType: this.segment, employerName: '', yearsInBusiness: '' };
        }
        const next = { ...this.errors };
        ['productCode', 'requestedAmount', 'termMonths', 'initialDeposit', 'dateOfBirth'].forEach((name) => delete next[name]);
        this.errors = next;
        // Switching between a loan and a savings account: the other type's amounts no longer apply.
        if (this.activeProduct && previousType !== this.activeProduct.productType) {
            this.values = { ...this.values, requestedAmount: '', termMonths: '', loanPurpose: '', initialDeposit: '' };
        } else if (this.isLoan) {
            // Another loan has other limits: start again from its defaults.
            this.values = { ...this.values, requestedAmount: '', termMonths: '' };
        }
    }

    handleInput(event) {
        const field = event.target.dataset.field;
        let value = event.target.value;
        if (field === 'dui') {
            value = formatDuiNumber(value);
            event.target.value = value;
        } else if (field === 'nit') {
            value = formatNit(value);
            event.target.value = value;
        } else if (field === 'mobilePhone') {
            value = normalizePhone(value);
            event.target.value = value;
        }
        this.values = { ...this.values, [field]: value };
        if (field === 'dateOfBirth') {
            // The picker reports a date that can't exist, is in the future or is too old (with its own message);
            // an underage date is flagged here as soon as it is complete.
            this.invalidDateMessage = event.detail && event.detail.invalid ? event.detail.message : null;
            const dateError = this.invalidDateMessage || (value ? this.ageError(value) : null);
            const next = { ...this.errors };
            if (dateError) {
                next.dateOfBirth = dateError;
            } else {
                delete next.dateOfBirth;
            }
            this.errors = next;
            return;
        }
        if (this.errors[field]) {
            const next = { ...this.errors };
            delete next[field];
            this.errors = next;
        }
    }

    validate() {
        const errors = {};
        const request = this.requestSection;
        const requestRequired = request
            ? request.fields.filter((field) => field.required && field.name !== 'productCode').map((field) => field.name)
            : [];
        const values = { ...this.values, employmentType: this.segment };
        const required = this.businessCustomer ? [...REQUIRED, 'employerName'] : REQUIRED;
        [...required, ...requestRequired].forEach((name) => {
            const value = values[name];
            if (value === null || value === undefined || String(value).trim() === '') {
                errors[name] = this.L.errRequired;
            }
        });
        if (!errors.dui && !DUI_NUMBER_PATTERN.test(String(this.values.dui).trim())) {
            errors.dui = this.L.errDui;
        }
        const nit = String(this.values.nit || '').trim();
        if (nit && !NIT_PATTERN.test(nit)) {
            errors.nit = this.L.errNit;
        }
        // Read-only here (from registration); numbers saved before the El Salvador-only rule stay valid.
        if (!errors.mobilePhone && !isValidPhone(this.values.mobilePhone)) {
            errors.mobilePhone = this.L.errPhone;
        }
        if (this.invalidDateMessage) {
            errors.dateOfBirth = this.invalidDateMessage;
        } else if (!errors.dateOfBirth && this.ageError(this.values.dateOfBirth)) {
            errors.dateOfBirth = this.ageError(this.values.dateOfBirth);
        }
        Object.assign(errors, this.validateRequest(errors));
        if (!errors.monthlyIncome && Number(this.values.monthlyIncome) < 0) {
            errors.monthlyIncome = this.L.errRequired;
        }
        this.errors = errors;
        return !Object.keys(errors).length;
    }

    /** Message when the birth date makes the applicant younger than the minimum age (blank dates are left to the required check). */
    ageError(dateOfBirth) {
        if (!dateOfBirth) {
            return null;
        }
        const age = ageFrom(dateOfBirth);
        return age === null || age < this.minAge ? format(this.L.errAge, { age: this.minAge }) : null;
    }

    /** Amount / term / deposit against the selected product's limits (required checks are done in validate()). */
    validateRequest(existing) {
        const product = this.activeProduct;
        const errors = {};
        if (!product) {
            return errors;
        }
        const v = this.values;
        if (this.isLoan) {
            const amount = Number(v.requestedAmount);
            if (!existing.requestedAmount && (amount < product.minAmount || (product.maxAmount && amount > product.maxAmount))) {
                errors.requestedAmount = format(this.L.errAmount, {
                    min: formatCurrency(product.minAmount, this.lang),
                    max: formatCurrency(product.maxAmount, this.lang)
                });
            }
            const term = Number(v.termMonths);
            if (!existing.termMonths && (!Number.isInteger(term) || term < product.minTerm || term > product.maxTerm)) {
                errors.termMonths = format(this.L.errTerm, { min: product.minTerm, max: product.maxTerm });
            }
        } else if (v.initialDeposit !== '' && v.initialDeposit !== null && Number(v.initialDeposit) < product.minAmount) {
            errors.initialDeposit = format(this.L.errAmountMin, { min: formatCurrency(product.minAmount, this.lang, 2) });
        }
        return errors;
    }

    handleSubmit(event) {
        event.preventDefault();
        if (!this.validate()) {
            // eslint-disable-next-line @lwc/lwc/no-async-operation
            requestAnimationFrame(() => {
                const invalid = this.template.querySelector('.o-invalid input, .o-invalid select, .o-invalid textarea');
                if (invalid) {
                    invalid.focus();
                }
            });
            return;
        }
        const v = this.values;
        const toNumber = (value) => (value === '' || value === null || value === undefined ? null : Number(value));
        const applicant = {
            firstName: (v.firstName || '').trim(),
            lastName: (v.lastName || '').trim(),
            email: v.email,
            mobilePhone: v.mobilePhone,
            dui: v.dui,
            nit: (v.nit || '').trim(),
            dateOfBirth: v.dateOfBirth,
            gender: v.gender,
            maritalStatus: v.maritalStatus,
            nationality: (v.nationality || '').trim(),
            addressLine: (v.addressLine || '').trim(),
            department: v.department,
            municipality: (v.municipality || '').trim(),
            occupation: (v.occupation || '').trim(),
            employmentType: this.segment,
            employerName: (v.employerName || '').trim(),
            monthlyIncome: toNumber(v.monthlyIncome),
            yearsInBusiness: toNumber(v.yearsInBusiness)
        };
        let request = {};
        if (this.activeProduct) {
            request = this.isLoan
                ? { requestedAmount: toNumber(v.requestedAmount), termMonths: toNumber(v.termMonths), loanPurpose: (v.loanPurpose || '').trim() }
                : { initialDeposit: toNumber(v.initialDeposit) };
            request.productCode = this.selectedCode;
        }
        this.dispatchEvent(new CustomEvent('save', { detail: { applicant, request } }));
    }
}