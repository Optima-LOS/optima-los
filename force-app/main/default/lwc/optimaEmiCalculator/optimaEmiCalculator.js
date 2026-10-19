import { LightningElement, api, wire } from 'lwc';
import getProducts from '@salesforce/apex/OptimaPortalController.getProducts';
import { LABELS, format, getLang, subscribe } from 'c/optimaI18n';
import { formatCurrency, localizeProduct, siteUrl } from 'c/optimaShared';

// Limits used when no product is selected ("custom" loan).
const CUSTOM = { minAmount: 100, maxAmount: 50000, minTerm: 3, maxTerm: 120 };
const RATE = { min: 1, max: 40, step: 0.25 };

function clamp(value, min, max) {
    return Math.min(Math.max(value, min), max);
}

/** Standard EMI: P·r·(1+r)^n / ((1+r)^n − 1), r = monthly rate. */
export function calculateEmi(principal, annualRate, months) {
    if (!principal || !months) {
        return 0;
    }
    const r = annualRate / 12 / 100;
    if (r === 0) {
        return principal / months;
    }
    const factor = Math.pow(1 + r, months);
    return (principal * r * factor) / (factor - 1);
}

/** Yearly roll-up of the amortization schedule. */
export function yearlySchedule(principal, annualRate, months) {
    const r = annualRate / 12 / 100;
    const emi = calculateEmi(principal, annualRate, months);
    const rows = [];
    let balance = principal;
    for (let m = 1; m <= months; m++) {
        const interest = balance * r;
        const principalPart = Math.min(emi - interest, balance);
        balance = Math.max(balance - principalPart, 0);
        const yearIndex = Math.ceil(m / 12) - 1;
        if (!rows[yearIndex]) {
            rows[yearIndex] = { year: yearIndex + 1, principal: 0, interest: 0, balance: 0 };
        }
        rows[yearIndex].principal += principalPart;
        rows[yearIndex].interest += interest;
        rows[yearIndex].balance = balance;
    }
    return rows;
}

export default class OptimaEmiCalculator extends LightningElement {
    /** Lock the calculator to one loan product (DeveloperName of Optima_Product__mdt). */
    @api productCode;
    @api registerPath = '/registration';
    @api defaultAmount = 5000;
    @api defaultRate = 18;
    @api defaultTerm = 24;
    @api hideHeading = false;
    @api hideProductPicker = false;
    /** Hides the Apply button (e.g. product page opened from the application form). */
    @api hideApply = false;

    lang = 'en';
    loanProducts = [];
    selectedCode = '';
    amount;
    rate;
    term;
    showSchedule = false;

    connectedCallback() {
        this.lang = getLang();
        this.unsubscribe = subscribe((lang) => {
            this.lang = lang;
        });
        this.selectedCode = this.productCode || '';
        this.rate = clamp(Number(this.defaultRate) || 18, RATE.min, RATE.max);
        this.resetToLimits();
    }

    disconnectedCallback() {
        if (this.unsubscribe) {
            this.unsubscribe();
        }
    }

    @wire(getProducts)
    wiredProducts({ data }) {
        if (data) {
            this.loanProducts = data.filter((product) => product.productType === 'Loan');
            this.resetToLimits();
        }
    }

    get L() {
        return LABELS[this.lang];
    }

    get product() {
        return this.loanProducts.find((product) => product.code === this.selectedCode);
    }

    get limits() {
        const product = this.product;
        if (!product) {
            return CUSTOM;
        }
        return {
            minAmount: Number(product.minAmount) || CUSTOM.minAmount,
            maxAmount: Number(product.maxAmount) || CUSTOM.maxAmount,
            minTerm: Number(product.minTerm) || CUSTOM.minTerm,
            maxTerm: Number(product.maxTerm) || CUSTOM.maxTerm
        };
    }

    resetToLimits() {
        const { minAmount, maxAmount, minTerm, maxTerm } = this.limits;
        const amount = this.amount === undefined ? Number(this.defaultAmount) || minAmount : this.amount;
        const term = this.term === undefined ? Number(this.defaultTerm) || minTerm : this.term;
        this.amount = clamp(amount, minAmount, maxAmount);
        this.term = clamp(term, minTerm, maxTerm);
    }

    // ---- view state ----

    get showHeading() {
        return !this.hideHeading;
    }

    get showPicker() {
        return !this.hideProductPicker && !this.productCode && this.loanProducts.length > 0;
    }

    get productOptions() {
        const custom = { value: '', label: this.L.calcCustom, selected: this.selectedCode === '' };
        return [
            custom,
            ...this.loanProducts.map((product) => {
                const view = localizeProduct(product, this.lang);
                return { value: product.code, label: view.name, selected: product.code === this.selectedCode };
            })
        ];
    }

    get amountStep() {
        return this.limits.maxAmount - this.limits.minAmount > 10000 ? 100 : 50;
    }

    get rateMin() {
        return RATE.min;
    }

    get rateMax() {
        return RATE.max;
    }

    get rateStep() {
        return RATE.step;
    }

    fill(value, min, max) {
        const pct = max > min ? ((value - min) / (max - min)) * 100 : 0;
        return `--fill: ${pct}%`;
    }

    get amountFill() {
        return this.fill(this.amount, this.limits.minAmount, this.limits.maxAmount);
    }

    get rateFill() {
        return this.fill(this.rate, RATE.min, RATE.max);
    }

    get termFill() {
        return this.fill(this.term, this.limits.minTerm, this.limits.maxTerm);
    }

    get minAmountLabel() {
        return formatCurrency(this.limits.minAmount, this.lang);
    }

    get maxAmountLabel() {
        return formatCurrency(this.limits.maxAmount, this.lang);
    }

    get minTermLabel() {
        return format(this.L.calcMonthsShort, { n: this.limits.minTerm });
    }

    get maxTermLabel() {
        return format(this.L.calcMonthsShort, { n: this.limits.maxTerm });
    }

    get rateMinLabel() {
        return `${RATE.min}%`;
    }

    get rateMaxLabel() {
        return `${RATE.max}%`;
    }

    // ---- results ----

    get emi() {
        return calculateEmi(this.amount, this.rate, this.term);
    }

    get totalPayable() {
        return this.emi * this.term;
    }

    get totalInterest() {
        return Math.max(this.totalPayable - this.amount, 0);
    }

    get emiLabel() {
        return formatCurrency(this.emi, this.lang, 2);
    }

    get principalLabel() {
        return formatCurrency(this.amount, this.lang, 2);
    }

    get interestLabel() {
        return formatCurrency(this.totalInterest, this.lang, 2);
    }

    get totalLabel() {
        return formatCurrency(this.totalPayable, this.lang, 2);
    }

    get interestShare() {
        return this.totalPayable > 0 ? (this.totalInterest / this.totalPayable) * 100 : 0;
    }

    /** Donut uses a circle with circumference 100 so dash values are percentages. */
    get interestDash() {
        const share = this.interestShare;
        return `${share} ${100 - share}`;
    }

    get principalPct() {
        return `${Math.round(100 - this.interestShare)}%`;
    }

    get interestPct() {
        return `${Math.round(this.interestShare)}%`;
    }

    get summaryText() {
        return format(this.L.calcSummary, { amount: formatCurrency(this.amount, this.lang), n: this.term, rate: this.rate });
    }

    get scheduleRows() {
        return yearlySchedule(this.amount, this.rate, this.term).map((row) => ({
            key: `y${row.year}`,
            year: row.year,
            principal: formatCurrency(row.principal, this.lang, 2),
            interest: formatCurrency(row.interest, this.lang, 2),
            balance: formatCurrency(row.balance, this.lang, 2)
        }));
    }

    get scheduleToggleLabel() {
        return this.showSchedule ? this.L.calcHideSchedule : this.L.calcShowSchedule;
    }

    get scheduleExpanded() {
        return this.showSchedule ? 'true' : 'false';
    }

    get showApply() {
        return !this.hideApply;
    }

    get applyUrl() {
        return siteUrl(this.registerPath, { product: this.selectedCode || undefined });
    }

    // ---- handlers ----

    handleProduct(event) {
        this.selectedCode = event.target.value;
        this.resetToLimits();
    }

    handleSlider(event) {
        const field = event.target.dataset.field;
        this[field] = Number(event.target.value);
    }

    /** Typed values are clamped on commit (change), so partial input isn't fought mid-typing. */
    handleNumber(event) {
        const field = event.target.dataset.field;
        const { minAmount, maxAmount, minTerm, maxTerm } = this.limits;
        const bounds = {
            amount: [minAmount, maxAmount],
            rate: [RATE.min, RATE.max],
            term: [minTerm, maxTerm]
        }[field];
        let value = Number(event.target.value);
        if (Number.isNaN(value)) {
            value = this[field];
        }
        if (field === 'term') {
            value = Math.round(value);
        }
        this[field] = clamp(value, bounds[0], bounds[1]);
        event.target.value = this[field];
    }

    toggleSchedule() {
        this.showSchedule = !this.showSchedule;
    }
}