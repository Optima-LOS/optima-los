import { LightningElement, api } from 'lwc';
import { LABELS, getLang, subscribe } from 'c/optimaI18n';
import { LOGO, asset, siteUrl } from 'c/optimaShared';

export default class OptimaFooter extends LightningElement {
    @api homePath = '/';
    @api productsPath = '/#products';
    @api resumePath = '/resumeapplication';
    @api registerPath = '/registration';

    lang = 'en';
    logoUrl = LOGO;
    ssfUrl = asset('img/ssf.png');
    igdUrl = asset('img/igd.png');
    year = new Date().getFullYear();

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

    get resumeUrl() {
        return siteUrl(this.resumePath);
    }

    get registerUrl() {
        return siteUrl(this.registerPath);
    }
}