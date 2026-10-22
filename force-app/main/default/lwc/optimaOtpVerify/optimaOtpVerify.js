import { LightningElement, api } from 'lwc';
import { LABELS, format, getLang, subscribe } from 'c/optimaI18n';

/**
 * Email one-time-code entry with per-digit inputs, paste support, expiry + resend countdowns.
 * Fires `verify` ({ code }), `resend` and `back`; the parent owns the Apex calls.
 */
export default class OptimaOtpVerify extends LightningElement {
    /** 'registration' | 'resume' | 'existing' - only changes the subtitle wording */
    @api context = 'registration';
    @api verifying = false;
    @api resending = false;
    @api infoText;

    lang = 'en';
    values = [];
    expiresLeft = 0;
    cooldownLeft = 0;
    resendsRemaining = 0;
    _challenge;
    _errorText;

    @api
    get challenge() {
        return this._challenge;
    }

    set challenge(value) {
        this._challenge = value;
        if (value) {
            const length = value.codeLength || 6;
            this.values = new Array(length).fill('');
            this.expiresLeft = value.expiresInSeconds || 0;
            this.cooldownLeft = value.resendCooldownSeconds || 0;
            this.resendsRemaining = value.resendsRemaining === undefined || value.resendsRemaining === null ? 1 : value.resendsRemaining;
            this.focusIndex(0);
        }
    }

    @api
    get errorText() {
        return this._errorText;
    }

    set errorText(value) {
        this._errorText = value;
        if (value && this.values.length) {
            // wrong or expired code: clear the boxes so the next attempt starts fresh
            this.values = this.values.map(() => '');
            this.focusIndex(0);
        }
    }

    connectedCallback() {
        this.lang = getLang();
        this.unsubscribe = subscribe((lang) => {
            this.lang = lang;
        });
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.timer = setInterval(() => {
            if (this.expiresLeft > 0) {
                this.expiresLeft -= 1;
            }
            if (this.cooldownLeft > 0) {
                this.cooldownLeft -= 1;
            }
        }, 1000);
    }

    disconnectedCallback() {
        if (this.unsubscribe) {
            this.unsubscribe();
        }
        clearInterval(this.timer);
    }

    get L() {
        return LABELS[this.lang];
    }

    get subtitle() {
        const values = {
            length: this.values.length || 6,
            email: (this._challenge && this._challenge.maskedEmail) || ''
        };
        const subtitles = { resume: this.L.otpResumeSubtitle, existing: this.L.otpExistingSubtitle };
        return format(subtitles[this.context] || this.L.otpSubtitle, values);
    }

    get digits() {
        return this.values.map((value, index) => ({
            key: `d${index}`,
            index,
            value,
            ariaLabel: format(this.L.otpDigit, { n: index + 1 }),
            autocomplete: index === 0 ? 'one-time-code' : 'off',
            cssClass: `digit${value ? ' filled' : ''}${this._errorText ? ' invalid' : ''}`
        }));
    }

    get code() {
        return this.values.join('');
    }

    get isComplete() {
        return this.values.length > 0 && this.values.every((value) => value !== '');
    }

    get verifyDisabled() {
        return this.verifying || !this.isComplete || this.expiresLeft <= 0;
    }

    get expiryText() {
        return this.expiresLeft > 0 ? format(this.L.codeExpiresIn, { time: this.clock(this.expiresLeft) }) : this.L.codeExpiredHint;
    }

    get expiryClass() {
        return this.expiresLeft > 0 ? 'expiry' : 'expiry expired';
    }

    get canResend() {
        return this.cooldownLeft <= 0 && this.resendsRemaining > 0;
    }

    get showResendTimer() {
        return this.cooldownLeft > 0 && this.resendsRemaining > 0;
    }

    get resendText() {
        return format(this.L.resendIn, { time: this.clock(this.cooldownLeft) });
    }

    clock(seconds) {
        const minutes = Math.floor(seconds / 60);
        const rest = String(seconds % 60).padStart(2, '0');
        return `${minutes}:${rest}`;
    }

    focusIndex(index) {
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        requestAnimationFrame(() => {
            const inputs = this.template.querySelectorAll('input.digit');
            if (inputs[index]) {
                inputs[index].focus();
                inputs[index].select();
            }
        });
    }

    setDigit(index, value) {
        const next = [...this.values];
        next[index] = value;
        this.values = next;
    }

    handleDigitInput(event) {
        const index = Number(event.target.dataset.index);
        const digits = (event.target.value || '').replace(/\D/g, '');
        if (digits.length > 1) {
            this.fillFrom(index, digits);
            return;
        }
        event.target.value = digits;
        this.setDigit(index, digits);
        if (digits && index < this.values.length - 1) {
            this.focusIndex(index + 1);
        }
        this.autoSubmit();
    }

    handleKeyDown(event) {
        const index = Number(event.target.dataset.index);
        if (event.key === 'Backspace' && !this.values[index] && index > 0) {
            event.preventDefault();
            this.setDigit(index - 1, '');
            this.focusIndex(index - 1);
        } else if (event.key === 'ArrowLeft' && index > 0) {
            this.focusIndex(index - 1);
        } else if (event.key === 'ArrowRight' && index < this.values.length - 1) {
            this.focusIndex(index + 1);
        }
    }

    handlePaste(event) {
        const text = (event.clipboardData || window.clipboardData).getData('text') || '';
        const digits = text.replace(/\D/g, '');
        if (digits) {
            event.preventDefault();
            this.fillFrom(Number(event.target.dataset.index), digits);
        }
    }

    handleFocus(event) {
        event.target.select();
    }

    fillFrom(start, digits) {
        const next = [...this.values];
        let position = start;
        for (const digit of digits) {
            if (position >= next.length) {
                break;
            }
            next[position] = digit;
            position += 1;
        }
        this.values = next;
        this.focusIndex(Math.min(position, next.length - 1));
        this.autoSubmit();
    }

    autoSubmit() {
        if (this.isComplete && !this.verifying && this.expiresLeft > 0) {
            this.dispatchEvent(new CustomEvent('verify', { detail: { code: this.code } }));
        }
    }

    handleSubmit(event) {
        event.preventDefault();
        if (!this.verifyDisabled) {
            this.dispatchEvent(new CustomEvent('verify', { detail: { code: this.code } }));
        }
    }

    handleResend() {
        this.dispatchEvent(new CustomEvent('resend'));
    }

    handleBack() {
        this.dispatchEvent(new CustomEvent('back'));
    }
}