import { LightningElement, api, wire } from 'lwc';
import getProducts from '@salesforce/apex/OptimaPortalController.getProducts';
import startExistingCustomer from '@salesforce/apex/OptimaPortalController.startExistingCustomer';
import verifyExistingCustomer from '@salesforce/apex/OptimaPortalController.verifyExistingCustomer';
import resendOtp from '@salesforce/apex/OptimaPortalController.resendOtp';
import { LABELS, getLang, subscribe } from 'c/optimaI18n';
import {
    DUI_NUMBER_PATTERN,
    EMAIL_PATTERN,
    asset,
    errorMessage,
    formatDuiNumber,
    getParam,
    localizeProduct,
    navigate,
    otpErrorMessage,
    resolvePath,
    siteRootUrl,
    siteUrl
} from 'c/optimaShared';

/**
 * Existing customers applying again: email + DUI + product. After the emailed code is verified,
 * a new application is created with the customer's details prefilled and the application form opens.
 */
export default class OptimaExistingCustomer extends LightningElement {
    @api registerPath = '/registration';
    @api applicationPath = '/applicationform';
    @api visualImage = 'img/f_cre_persona.jpg';

    lang = 'en';
    products = [];
    email = '';
    idNumber = '';
    productCode = '';
    errors = {};
    serverError;
    sending = false;
    challenge;
    verifying = false;
    resending = false;
    opening = false;
    otpError;
    otpInfo;

    connectedCallback() {
        this.lang = getLang();
        this.unsubscribe = subscribe((lang) => {
            this.lang = lang;
        });
        // Only the product comes in the address (from the registration page); never personal data.
        this.productCode = getParam('product') || '';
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
            if (this.productCode && !data.some((product) => product.code === this.productCode)) {
                this.productCode = '';
            }
        } else if (error) {
            this.serverError = errorMessage(error, this.lang);
        }
    }

    get L() {
        return LABELS[this.lang];
    }

    get registerUrl() {
        return siteUrl(this.registerPath);
    }

    get visualStyle() {
        return `background-image: linear-gradient(180deg, rgba(10,0,69,0) 40%, rgba(10,0,69,0.85) 100%), url('${asset(this.visualImage)}');`;
    }

    get productOptions() {
        return this.products.map((product) => ({
            code: product.code,
            name: localizeProduct(product, this.lang).name,
            selected: product.code === this.productCode
        }));
    }

    get noProductSelected() {
        return !this.productCode;
    }

    get productClass() {
        return this.errors.productCode ? 'o-field o-invalid' : 'o-field';
    }

    get emailClass() {
        return this.errors.email ? 'o-field o-invalid' : 'o-field';
    }

    get idNumberClass() {
        return this.errors.idNumber ? 'o-field o-invalid' : 'o-field';
    }

    handleInput(event) {
        const field = event.target.dataset.field;
        if (field === 'idNumber') {
            event.target.value = formatDuiNumber(event.target.value);
        }
        this[field] = event.target.value;
        if (this.errors[field]) {
            const next = { ...this.errors };
            delete next[field];
            this.errors = next;
        }
        this.serverError = null;
    }

    validate() {
        const errors = {};
        if (!this.productCode) {
            errors.productCode = this.L.selectProductFirst;
        }
        if (!this.email.trim()) {
            errors.email = this.L.errRequired;
        } else if (!EMAIL_PATTERN.test(this.email.trim())) {
            errors.email = this.L.errEmail;
        }
        if (!this.idNumber.trim()) {
            errors.idNumber = this.L.errRequired;
        } else if (!DUI_NUMBER_PATTERN.test(this.idNumber.trim())) {
            errors.idNumber = this.L.errDui;
        }
        this.errors = errors;
        return !Object.keys(errors).length;
    }

    async handleSubmit(event) {
        event.preventDefault();
        if (this.sending || !this.validate()) {
            return;
        }
        this.sending = true;
        try {
            const challenge = await startExistingCustomer({
                email: this.email.trim().toLowerCase(),
                idNumber: this.idNumber.trim(),
                productCode: this.productCode,
                language: this.lang,
                siteUrl: siteRootUrl(),
                applicationPath: resolvePath(this.applicationPath)
            });
            if (challenge.otpRequired) {
                this.otpError = null;
                this.otpInfo = null;
                this.challenge = challenge;
            } else {
                // OTP switched off in Optima_Portal_Setting__mdt: the application already exists
                this.openApplication(challenge.registration.accessToken);
            }
        } catch (error) {
            this.serverError = errorMessage(error, this.lang);
        } finally {
            this.sending = false;
        }
    }

    async handleVerify(event) {
        if (this.verifying || !this.challenge) {
            return;
        }
        this.verifying = true;
        this.otpError = null;
        this.otpInfo = null;
        try {
            const result = await verifyExistingCustomer({ verificationKey: this.challenge.verificationKey, code: event.detail.code });
            if (result.success) {
                this.openApplication(result.accessToken);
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

    openApplication(token) {
        this.opening = true;
        navigate(this.applicationPath, { token, lang: this.lang });
    }
}