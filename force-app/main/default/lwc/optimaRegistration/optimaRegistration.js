import { LightningElement, api, wire } from 'lwc';
import getProducts from '@salesforce/apex/OptimaPortalController.getProducts';
import startRegistration from '@salesforce/apex/OptimaPortalController.startRegistration';
import verifyRegistration from '@salesforce/apex/OptimaPortalController.verifyRegistration';
import resendOtp from '@salesforce/apex/OptimaPortalController.resendOtp';
import { LABELS, format, getLang, subscribe } from 'c/optimaI18n';
import {
    EMAIL_PATTERN,
    errorCode,
    errorMessage,
    formatSvPhone,
    getParam,
    isValidSvPhone,
    localizeProduct,
    maskEmail,
    navigate,
    otpErrorMessage,
    resolvePath,
    siteRootUrl,
    siteUrl
} from 'c/optimaShared';

const ABOUT_FIELDS = [
    { name: 'firstName', type: 'text', required: true, maxlength: 80, autocomplete: 'given-name' },
    { name: 'lastName', type: 'text', required: true, maxlength: 80, autocomplete: 'family-name' },
    { name: 'email', type: 'email', required: true, maxlength: 120, autocomplete: 'email', inputmode: 'email' },
    // El Salvador numbers only: the +503 prefix is fixed, the customer types XXXX-XXXX.
    // maxlength leaves room to paste "+503 7012 3456"; formatSvPhone trims it to 8 digits.
    { name: 'mobilePhone', type: 'tel', required: true, maxlength: 16, autocomplete: 'tel-national', inputmode: 'tel', prefix: '+503', placeholder: '7012-3456' }
];
// ID number, date of birth and the request details (amount, term, purpose, deposit) are captured in the application form.

export default class OptimaRegistration extends LightningElement {
    @api homePath = '/';
    @api resumePath = '/resumeapplication';
    @api applicationPath = '/applicationform';
    @api existingCustomerPath = '/existingcustomer';

    lang = 'en';
    products = [];
    // The email already belongs to a customer: the "we found your records" modal is shown.
    existingCustomer = false;
    loadingProducts = true;
    submitting = false;
    serverError;
    success;
    challenge;
    verifying = false;
    resending = false;
    otpError;
    otpInfo;
    otpEnabledHint = true;
    errors = {};
    form = {
        productCode: null,
        firstName: '',
        lastName: '',
        email: '',
        mobilePhone: '',
        privacyConsent: false
    };

    connectedCallback() {
        this.lang = getLang();
        this.unsubscribe = subscribe((lang) => {
            this.lang = lang;
            if (Object.keys(this.errors).length) {
                this.validate();
            }
        });
        const preselected = getParam('product');
        if (preselected) {
            this.form = { ...this.form, productCode: preselected };
        }
    }

    disconnectedCallback() {
        if (this.unsubscribe) {
            this.unsubscribe();
        }
    }

    @wire(getProducts)
    wiredProducts({ data, error }) {
        if (data) {
            this.products = data;
            this.loadingProducts = false;
            if (this.form.productCode && !data.some((product) => product.code === this.form.productCode)) {
                this.form = { ...this.form, productCode: null };
            }
        } else if (error) {
            this.loadingProducts = false;
            this.serverError = errorMessage(error, this.lang);
        }
    }

    get L() {
        return LABELS[this.lang];
    }

    get homeUrl() {
        return siteUrl(this.homePath);
    }

    get resumeUrl() {
        return siteUrl(this.resumePath);
    }

    get selectedProduct() {
        return this.products.find((product) => product.code === this.form.productCode);
    }

    get selectedView() {
        return localizeProduct(this.selectedProduct, this.lang);
    }

    get productOptions() {
        return this.products.map((product) => {
            const view = localizeProduct(product, this.lang);
            const selected = product.code === this.form.productCode;
            return {
                ...view,
                pressed: selected ? 'true' : 'false',
                cssClass: selected ? 'option is-selected' : 'option'
            };
        });
    }

    get productError() {
        return this.errors.productCode;
    }

    get aboutFields() {
        return ABOUT_FIELDS.map((field) =>
            this.decorate({ ...field, label: this.L[field.name], hint: field.hintKey ? this.L[field.hintKey] : field.hint })
        );
    }

    get consentClass() {
        return this.errors.privacyConsent ? 'consent invalid' : 'consent';
    }

    get canContinueNow() {
        return Boolean(this.success && this.success.accessToken);
    }

    get successTitle() {
        return this.canContinueNow ? this.L.verifiedTitle : this.L.successTitle;
    }

    get successMessage() {
        if (!this.success) {
            return '';
        }
        if (this.canContinueNow) {
            return format(this.L.verifiedText, { number: this.success.applicationNumber });
        }
        return this.success.emailSent
            ? format(this.L.successText, { email: this.success.maskedEmail || maskEmail(this.form.email) })
            : this.L.successTextNoEmail;
    }

    decorate(field) {
        const error = this.errors[field.name];
        const classes = ['o-field'];
        if (error) {
            classes.push('o-invalid');
        }
        if (field.wide) {
            classes.push('wide');
        }
        return {
            ...field,
            value: this.form[field.name],
            error,
            cssClass: classes.join(' '),
            inputClass: field.prefix ? 'o-input has-prefix' : 'o-input'
        };
    }

    selectProduct(event) {
        const code = event.currentTarget.dataset.code;
        this.form = { ...this.form, productCode: code };
        this.clearError('productCode');
    }

    handleInput(event) {
        const field = event.target.dataset.field;
        let value = event.target.value;
        if (field === 'mobilePhone') {
            value = formatSvPhone(value);
            event.target.value = value;
        }
        this.form = { ...this.form, [field]: value };
        this.clearError(field);
    }

    handleCheckbox(event) {
        this.form = { ...this.form, [event.target.dataset.field]: event.target.checked };
        this.clearError(event.target.dataset.field);
    }

    clearError(field) {
        if (this.errors[field]) {
            const next = { ...this.errors };
            delete next[field];
            this.errors = next;
        }
        this.serverError = null;
    }

    validate() {
        const L = this.L;
        const f = this.form;
        const errors = {};
        const product = this.selectedProduct;

        if (!product) {
            errors.productCode = L.selectProductFirst;
        }
        ['firstName', 'lastName', 'email', 'mobilePhone'].forEach((name) => {
            if (!String(f[name] || '').trim()) {
                errors[name] = L.errRequired;
            }
        });
        if (!errors.email && !EMAIL_PATTERN.test(f.email.trim())) {
            errors.email = L.errEmail;
        }
        if (!errors.mobilePhone && !isValidSvPhone(f.mobilePhone)) {
            errors.mobilePhone = L.errPhone;
        }
        if (!f.privacyConsent) {
            errors.privacyConsent = L.errConsent;
        }
        this.errors = errors;
        return Object.keys(errors).length === 0;
    }

    async handleSubmit(event) {
        event.preventDefault();
        if (this.submitting) {
            return;
        }
        if (!this.validate()) {
            this.serverError = this.L.errFix;
            this.focusFirstError();
            return;
        }
        this.submitting = true;
        this.serverError = null;
        const f = this.form;
        const payload = {
            productCode: f.productCode,
            firstName: f.firstName.trim(),
            lastName: f.lastName.trim(),
            email: f.email.trim().toLowerCase(),
            mobilePhone: '+503 ' + f.mobilePhone,
            privacyConsent: f.privacyConsent,
            language: this.lang,
            siteUrl: siteRootUrl(),
            applicationPath: resolvePath(this.applicationPath)
        };
        try {
            const challenge = await startRegistration({ payloadJson: JSON.stringify(payload) });
            if (challenge.otpRequired) {
                this.otpError = null;
                this.otpInfo = null;
                this.challenge = challenge;
            } else {
                this.otpEnabledHint = false;
                this.success = challenge.registration;
            }
            window.scrollTo({ top: 0, behavior: 'smooth' });
        } catch (error) {
            if (errorCode(error) === 'EXISTING_CUSTOMER') {
                this.openExistingCustomer();
            } else {
                this.serverError = errorMessage(error, this.lang);
            }
        } finally {
            this.submitting = false;
        }
    }

    openExistingCustomer() {
        this.existingCustomer = true;
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        requestAnimationFrame(() => {
            const button = this.template.querySelector('.modal .o-btn-primary');
            if (button) {
                button.focus();
            }
        });
    }

    closeExistingCustomer() {
        this.existingCustomer = false;
    }

    handleModalKeydown(event) {
        if (event.key === 'Escape') {
            this.closeExistingCustomer();
        }
    }

    // Only the product goes in the address; the customer types their email again on the next screen.
    continueAsExistingCustomer() {
        const params = { lang: this.lang };
        if (this.form.productCode) {
            params.product = this.form.productCode;
        }
        navigate(this.existingCustomerPath, params);
    }

    async handleVerify(event) {
        if (this.verifying || !this.challenge) {
            return;
        }
        this.verifying = true;
        this.otpError = null;
        this.otpInfo = null;
        try {
            const result = await verifyRegistration({
                verificationKey: this.challenge.verificationKey,
                code: event.detail.code
            });
            if (result.success) {
                this.success = { ...result.registration, accessToken: result.accessToken || result.registration.accessToken };
                this.challenge = null;
                window.scrollTo({ top: 0, behavior: 'smooth' });
            } else {
                this.otpError = otpErrorMessage(result, this.lang);
            }
        } catch (error) {
            this.otpError = errorMessage(error, this.lang);
        } finally {
            this.verifying = false;
        }
    }

    async handleResend() {
        if (this.resending || !this.challenge) {
            return;
        }
        this.resending = true;
        this.otpError = null;
        this.otpInfo = null;
        try {
            const next = await resendOtp({ verificationKey: this.challenge.verificationKey });
            this.challenge = { ...next, verificationKey: next.verificationKey || this.challenge.verificationKey };
            this.otpInfo = this.L.codeResent;
        } catch (error) {
            this.otpError = errorMessage(error, this.lang);
        } finally {
            this.resending = false;
        }
    }

    handleBack() {
        this.challenge = null;
        this.otpError = null;
        this.otpInfo = null;
    }

    continueToApplication() {
        navigate(this.applicationPath, { token: this.success.accessToken, lang: this.lang });
    }

    focusFirstError() {
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        requestAnimationFrame(() => {
            const invalid = this.template.querySelector('.o-invalid input, .consent.invalid input');
            if (invalid) {
                invalid.focus();
            } else if (this.errors.productCode) {
                const options = this.template.querySelector('.product-options');
                if (options) {
                    options.scrollIntoView({ behavior: 'smooth', block: 'center' });
                }
            }
        });
    }
}