import { LightningElement, api } from 'lwc';
import startResume from '@salesforce/apex/OptimaPortalController.startResume';
import verifyResume from '@salesforce/apex/OptimaPortalController.verifyResume';
import resendOtp from '@salesforce/apex/OptimaPortalController.resendOtp';
import { LABELS, format, getLang, subscribe } from 'c/optimaI18n';
import { EMAIL_PATTERN, asset, errorMessage, getParam, maskEmail, navigate, otpErrorMessage, resolvePath, siteRootUrl, siteUrl } from 'c/optimaShared';

export default class OptimaResumeApplication extends LightningElement {
    @api registerPath = '/registration';
    @api applicationPath = '/applicationform';
    @api visualImage = 'img/f_cre_persona.jpg';

    lang = 'en';
    email = '';
    applicationNumber = '';
    errors = {};
    serverError;
    sending = false;
    sent = false;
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
        const fromUrl = getParam('app');
        if (fromUrl) {
            this.applicationNumber = fromUrl;
        }
    }

    disconnectedCallback() {
        if (this.unsubscribe) {
            this.unsubscribe();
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

    get emailClass() {
        return this.errors.email ? 'o-field o-invalid' : 'o-field';
    }

    get numberClass() {
        return this.errors.applicationNumber ? 'o-field o-invalid' : 'o-field';
    }

    get sentMessage() {
        return format(this.L.resumeSuccessText, { email: maskEmail(this.email.trim()) });
    }

    handleInput(event) {
        const field = event.target.dataset.field;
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
        if (!this.email.trim()) {
            errors.email = this.L.errRequired;
        } else if (!EMAIL_PATTERN.test(this.email.trim())) {
            errors.email = this.L.errEmail;
        }
        if (!this.applicationNumber.trim()) {
            errors.applicationNumber = this.L.errRequired;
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
            const challenge = await startResume({
                email: this.email.trim().toLowerCase(),
                applicationNumber: this.applicationNumber.trim().toUpperCase(),
                language: this.lang,
                siteUrl: siteRootUrl(),
                applicationPath: resolvePath(this.applicationPath)
            });
            if (challenge.otpRequired) {
                this.otpError = null;
                this.otpInfo = null;
                this.challenge = challenge;
            } else {
                // OTP switched off in Optima_Portal_Setting__mdt: the secure link was emailed instead
                this.sent = true;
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
            const result = await verifyResume({ verificationKey: this.challenge.verificationKey, code: event.detail.code });
            if (result.success) {
                this.opening = true;
                navigate(this.applicationPath, { token: result.accessToken, lang: this.lang });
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

    reset() {
        this.sent = false;
        this.challenge = null;
        this.applicationNumber = '';
    }
}