import { LightningElement, api } from 'lwc';
import { LABELS, getLang, setLang, subscribe } from 'c/optimaI18n';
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
    menuOpen = false;
    logoUrl = LOGO;

    connectedCallback() {
        this.lang = getLang();
        this.unsubscribe = subscribe((lang) => {
            this.lang = lang;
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