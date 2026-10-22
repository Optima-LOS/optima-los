import { LightningElement, api, wire } from 'lwc';
import getProduct from '@salesforce/apex/OptimaPortalController.getProduct';
import { LABELS, getLang, subscribe } from 'c/optimaI18n';
import { getParam, localizeProduct, siteUrl } from 'c/optimaShared';

export default class OptimaProductDetail extends LightningElement {
    /** Optional fixed product (DeveloperName of Optima_Product__mdt); otherwise read from ?product= */
    @api productCode;
    @api homePath = '/#products';
    @api registerPath = '/registration';
    @api calculatorRate = '18';

    lang = 'en';
    code;
    product;
    loading = true;
    notFound = false;
    hideApply = false;

    connectedCallback() {
        this.lang = getLang();
        this.unsubscribe = subscribe((lang) => {
            this.lang = lang;
        });
        this.code = this.productCode || getParam('product');
        // Opened from the application form's "View product details" link (from=application):
        // the customer is already applying, so the Apply buttons are hidden.
        this.hideApply = getParam('from') === 'application';
        if (!this.code) {
            this.loading = false;
            this.notFound = true;
        }
    }

    disconnectedCallback() {
        if (this.unsubscribe) {
            this.unsubscribe();
        }
    }

    @wire(getProduct, { productCode: '$code' })
    wiredProduct({ data, error }) {
        if (data) {
            this.product = data;
            this.loading = false;
            this.notFound = false;
        } else if (error) {
            this.loading = false;
            this.notFound = true;
        }
    }

    get L() {
        return LABELS[this.lang];
    }

    get view() {
        return localizeProduct(this.product, this.lang);
    }

    get showApply() {
        return !this.hideApply;
    }

    get typeChipClass() {
        return this.view && this.view.isLoan ? 'o-chip chip-loan' : 'o-chip o-chip-green';
    }

    get homeUrl() {
        return siteUrl(this.homePath);
    }

    get hasRate() {
        return this.product?.interestRate !== null && this.product?.interestRate !== undefined;
    }

    // The product's own rate drives the calculator; the builder setting is only a fallback.
    get effectiveRate() {
        return this.hasRate ? String(this.product.interestRate) : this.calculatorRate;
    }

    get rateCaption() {
        return this.lang === 'es' ? 'Tasa de interés' : 'Interest rate';
    }

    get rateLabel() {
        // Stored rate is the starting rate; the final rate depends on the applicant's credit profile.
        return this.lang === 'es'
            ? 'Desde ' + this.product.interestRate + '% anual'
            : 'From ' + this.product.interestRate + '% per year';
    }

    get applyUrl() {
        return siteUrl(this.registerPath, { product: this.code });
    }
}