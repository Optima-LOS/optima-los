import { LightningElement, api, wire } from 'lwc';
import getProducts from '@salesforce/apex/OptimaPortalController.getProducts';
import { LABELS, getLang, subscribe } from 'c/optimaI18n';
import { errorMessage, heroAsset, localizeProduct, siteUrl } from 'c/optimaShared';

export default class OptimaHome extends LightningElement {
    @api registerPath = '/registration';
    @api productDetailPath = '/product';
    @api resumePath = '/resumeapplication';
    @api heroImage = 'img/c_negocios_trabajo.jpg';
    @api calculatorRate = '18';

    lang = 'en';
    filter = 'all';
    rawProducts = [];
    loading = true;
    error;

    connectedCallback() {
        this.lang = getLang();
        this.unsubscribe = subscribe((lang) => {
            this.lang = lang;
        });
        this.hashHandler = () => this.scrollIfHash();
        window.addEventListener('hashchange', this.hashHandler);
    }

    disconnectedCallback() {
        if (this.unsubscribe) {
            this.unsubscribe();
        }
        window.removeEventListener('hashchange', this.hashHandler);
    }

    @wire(getProducts)
    wiredProducts({ data, error }) {
        if (data) {
            this.rawProducts = data;
            this.error = undefined;
            this.loading = false;
            // products render async; honour /#products deep links once they exist
            // eslint-disable-next-line @lwc/lwc/no-async-operation
            setTimeout(() => this.scrollIfHash(), 50);
        } else if (error) {
            this.error = error;
            this.loading = false;
        }
    }

    get L() {
        return LABELS[this.lang];
    }

    get registerUrl() {
        return siteUrl(this.registerPath);
    }

    get resumeUrl() {
        return siteUrl(this.resumePath);
    }

    get heroPhotoStyle() {
        return `background-image: url('${heroAsset(this.heroImage)}');`;
    }

    get errorText() {
        return this.error ? errorMessage(this.error, this.lang) : null;
    }

    get filters() {
        return [
            { value: 'all', label: this.L.filterAll },
            { value: 'Savings', label: this.L.filterSavings },
            { value: 'Loan', label: this.L.filterLoans }
        ].map((item) => ({
            ...item,
            selected: item.value === this.filter ? 'true' : 'false',
            cssClass: item.value === this.filter ? 'filter active' : 'filter'
        }));
    }

    get visibleProducts() {
        return this.rawProducts
            .filter((product) => this.filter === 'all' || product.productType === this.filter)
            .map((product) => {
                const view = localizeProduct(product, this.lang);
                return {
                    ...view,
                    typeClass: view.isLoan ? 'type-badge loan' : 'type-badge savings',
                    detailUrl: siteUrl(this.productDetailPath, { product: product.code }),
                    applyUrl: siteUrl(this.registerPath, { product: product.code })
                };
            });
    }

    handleFilter(event) {
        this.filter = event.currentTarget.dataset.value;
    }

    scrollToProducts() {
        const section = this.template.querySelector('[data-id="products"]');
        if (section) {
            section.scrollIntoView({ behavior: 'smooth', block: 'start' });
        }
    }

    scrollToCalculator() {
        const section = this.template.querySelector('[data-id="calculator"]');
        if (section) {
            section.scrollIntoView({ behavior: 'smooth', block: 'start' });
        }
    }

    scrollIfHash() {
        if (window.location.hash === '#products') {
            this.scrollToProducts();
        } else if (window.location.hash === '#calculator') {
            this.scrollToCalculator();
        }
    }
}