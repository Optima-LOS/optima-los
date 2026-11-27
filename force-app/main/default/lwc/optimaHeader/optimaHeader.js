import { LightningElement, api } from 'lwc';
import {
    LABELS,
    getLang,
    setLang,
    subscribe,
    getSpanishVoice,
    setSpanishVoice,
    subscribeSpanishVoice,
    ES_VOICE_STANDARD,
    ES_VOICE_LATAM
} from 'c/optimaI18n';
import { LOGO, siteUrl } from 'c/optimaShared';

export default class OptimaHeader extends LightningElement {
    @api homePath = '/';
    @api productsPath = '/#products';
    @api calculatorPath = '/#calculator';
    @api resumePath = '/resumeapplication';
    @api registerPath = '/registration';
    @api existingCustomerPath = '/existingcustomer';
    @api hideApplyButton = false;

    lang = 'en';
    esVoice = ES_VOICE_STANDARD;
    menuOpen = false;
    logoUrl = LOGO;

    connectedCallback() {
        this.lang = getLang();
        this.esVoice = getSpanishVoice();
        this.unsubscribe = subscribe((lang) => {
            this.lang = lang;
        });
        this.unsubscribeVoice = subscribeSpanishVoice((voice) => {
            this.esVoice = voice;
        });
    }

    disconnectedCallback() {
        if (this.unsubscribe) {
            this.unsubscribe();
        }
        if (this.unsubscribeVoice) {
            this.unsubscribeVoice();
        }
        this.closeVariants();
    }

    // ---- Spanish variant (read-aloud voice), chosen from the arrow next to EN | ES ----

    variantsOpen = false;

    /** "ES-419" in the switch when the Latin American voice is chosen, else "ES". */
    get esCode() {
        return this.esVoice === ES_VOICE_LATAM ? 'ES-419' : 'ES';
    }

    get variantsExpanded() {
        return this.variantsOpen ? 'true' : 'false';
    }

    get voiceOptions() {
        return [
            { value: ES_VOICE_STANDARD, code: 'ES', label: this.L.esVoiceStandard },
            { value: ES_VOICE_LATAM, code: 'ES-419', label: this.L.esVoiceLatam }
        ].map((opt) => {
            const selected = this.esVoice === opt.value;
            return { ...opt, selected, ariaSelected: selected ? 'true' : 'false', className: selected ? 'variant selected' : 'variant' };
        });
    }

    toggleVariants() {
        if (this.variantsOpen) {
            this.closeVariants();
            return;
        }
        this.variantsOpen = true;
        // Close on a click anywhere else or on Escape (clicks inside the switch stop at stopClick).
        this.onOutside = () => this.closeVariants();
        this.onKey = (event) => {
            if (event.key === 'Escape') {
                this.closeVariants();
            }
        };
        window.addEventListener('click', this.onOutside);
        window.addEventListener('keydown', this.onKey);
    }

    closeVariants() {
        this.variantsOpen = false;
        if (this.onOutside) {
            window.removeEventListener('click', this.onOutside);
            window.removeEventListener('keydown', this.onKey);
            this.onOutside = null;
        }
    }

    stopClick(event) {
        event.stopPropagation();
    }

    /** Choosing a Spanish variant also switches the site to Spanish. */
    pickVariant(event) {
        this.esVoice = event.currentTarget.dataset.value;
        setSpanishVoice(this.esVoice);
        if (this.lang !== 'es') {
            setLang('es');
        }
        this.closeVariants();
    }

    get L() {
        return LABELS[this.lang];
    }

    get homeUrl() {
        return siteUrl(this.homePath);
    }

    get productsUrl() {
        return siteUrl(this.productsPath);
    }

    get calculatorUrl() {
        return siteUrl(this.calculatorPath);
    }

    get resumeUrl() {
        return siteUrl(this.resumePath);
    }

    get registerUrl() {
        return siteUrl(this.registerPath);
    }

    get existingCustomerUrl() {
        return siteUrl(this.existingCustomerPath);
    }

    get showApplyButton() {
        return !this.hideApplyButton;
    }

    get enClass() {
        return this.lang === 'en' ? 'lang-opt active' : 'lang-opt';
    }

    get esClass() {
        return this.lang === 'es' ? 'lang-opt active' : 'lang-opt';
    }

    get menuExpanded() {
        return this.menuOpen ? 'true' : 'false';
    }

    toggleLanguage() {
        setLang(this.lang === 'en' ? 'es' : 'en');
    }

    toggleMenu() {
        this.menuOpen = !this.menuOpen;
    }
}