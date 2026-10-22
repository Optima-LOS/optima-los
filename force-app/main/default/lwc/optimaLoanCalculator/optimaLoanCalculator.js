import { LightningElement, wire } from 'lwc';
import getProducts from '@salesforce/apex/OptimaPortalController.getProducts';
import LABELS from './labels';
import { makeT, intlLocale, isSpanish } from 'c/optimaLosI18n';

const t = makeT(LABELS);
const L = isSpanish ? { ...LABELS.en, ...LABELS.es } : LABELS.en;
const plural = (key, n) => t(key + (n === 1 ? '_one' : '_other'), { n });

const CUSTOM = 'custom';
const DEFAULTS = { minAmount: 100, maxAmount: 100000, minTerm: 1, maxTerm: 360, rate: 18 };
const RATE = { min: 1, max: 60, step: 0.25 };

const money = (value, decimals = 2) =>
    new Intl.NumberFormat(intlLocale('en-US'), {
        style: 'currency',
        currency: 'USD',
        minimumFractionDigits: decimals,
        maximumFractionDigits: decimals
    }).format(value || 0);

const monthYear = (date) => new Intl.DateTimeFormat(intlLocale('en-GB'), { month: 'short', year: 'numeric' }).format(date);
const fullDate = (date) => new Intl.DateTimeFormat(intlLocale('en-GB'), { day: 'numeric', month: 'short', year: 'numeric' }).format(date);
const clamp = (v, min, max) => Math.min(max, Math.max(min, v));

/** First day of next month, as yyyy-mm-dd. */
function defaultStart() {
    const d = new Date();
    const next = new Date(d.getFullYear(), d.getMonth() + 1, 1);
    return `${next.getFullYear()}-${String(next.getMonth() + 1).padStart(2, '0')}-01`;
}

function addMonths(isoDate, months) {
    const [y, m, d] = isoDate.split('-').map(Number);
    const date = new Date(y, m - 1 + months, 1);
    const lastDay = new Date(date.getFullYear(), date.getMonth() + 1, 0).getDate();
    date.setDate(Math.min(d, lastDay));
    return date;
}

/**
 * Repayment schedule.
 * amortization: equal instalments, P·r·(1+r)^n / ((1+r)^n − 1)
 * principal:    equal principal each month, interest on the remaining balance (payments decrease)
 * extra:        additional amount paid every month, straight off the principal
 */
function buildSchedule({ amount, rate, months, type, extra = 0, start }) {
    const r = rate / 1200;
    const fixedPrincipal = amount / months;
    const emi = r === 0 ? amount / months : (amount * r * Math.pow(1 + r, months)) / (Math.pow(1 + r, months) - 1);
    const rows = [];
    let balance = amount;
    for (let n = 1; n <= months && balance > 0.005; n++) {
        const interest = balance * r;
        let principal = type === 'principal' ? fixedPrincipal : emi - interest;
        principal = Math.min(principal, balance);
        const extraPaid = Math.min(extra, balance - principal);
        balance -= principal + extraPaid;
        rows.push({
            n,
            date: addMonths(start, n - 1),
            payment: principal + interest + extraPaid,
            principal: principal + extraPaid,
            interest,
            balance: Math.max(0, balance)
        });
    }
    return rows;
}

export default class OptimaLoanCalculator extends LightningElement {
    products = [];
    productCode = CUSTOM;
    amount = 5000;
    term = 24;
    rate = DEFAULTS.rate;
    start = defaultStart();
    type = 'amortization';
    extra = 0;
    showExtra = false;
    showSchedule = false;
    scheduleView = 'year';

    @wire(getProducts)
    wiredProducts({ data }) {
        if (data) {
            this.products = data.filter((p) => p.productType === 'Loan');
            if (this.products.length && this.productCode === CUSTOM) {
                this.applyProduct(this.products[0].code);
            }
        }
    }

    get L() {
        return L;
    }

    // ---------- product ----------

    get productOptions() {
        return [
            ...this.products.map((p) => ({ label: (isSpanish && p.nameEs) || p.nameEn, value: p.code })),
            { label: L.customLoan, value: CUSTOM }
        ];
    }

    get product() {
        return this.products.find((p) => p.code === this.productCode);
    }

    get limits() {
        const p = this.product;
        return {
            minAmount: p?.minAmount || DEFAULTS.minAmount,
            maxAmount: p?.maxAmount || DEFAULTS.maxAmount,
            minTerm: p?.minTerm || DEFAULTS.minTerm,
            maxTerm: p?.maxTerm || DEFAULTS.maxTerm
        };
    }

    get productHint() {
        const p = this.product;
        if (!p) return L.customHint;
        const rate = p.interestRate != null ? ' · ' + t('perYearRate', { rate: p.interestRate }) : '';
        return money(this.limits.minAmount, 0) + ' – ' + money(this.limits.maxAmount, 0) + ' · '
            + t('monthsRange', { min: this.limits.minTerm, max: this.limits.maxTerm }) + rate;
    }

    handleProduct(event) {
        this.applyProduct(event.detail.value);
    }

    applyProduct(code) {
        this.productCode = code;
        const l = this.limits;
        const step = this.amountStep;
        this.amount = clamp(Math.round((l.minAmount + (l.maxAmount - l.minAmount) * 0.2) / step) * step, l.minAmount, l.maxAmount);
        this.term = clamp(24, l.minTerm, l.maxTerm);
        if (this.product?.interestRate != null) {
            this.rate = Number(this.product.interestRate);
        }
    }

    // ---------- inputs ----------

    get amountStep() {
        return this.limits.maxAmount - this.limits.minAmount > 10000 ? 100 : 50;
    }

    get rateMin() { return RATE.min; }
    get rateMax() { return RATE.max; }
    get rateStep() { return RATE.step; }

    fill(value, min, max) {
        const pct = max > min ? clamp(((Number(value) - min) / (max - min)) * 100, 0, 100) : 0;
        return `--fill: ${pct}%`;
    }

    get amountFill() { return this.fill(this.amount, this.limits.minAmount, this.limits.maxAmount); }
    get termFill() { return this.fill(this.term, this.limits.minTerm, this.limits.maxTerm); }
    get rateFill() { return this.fill(this.rate, RATE.min, RATE.max); }
    get amountMinLabel() { return money(this.limits.minAmount, 0); }
    get amountMaxLabel() { return money(this.limits.maxAmount, 0); }
    get termYears() {
        const y = Math.floor(this.term / 12);
        const m = this.term % 12;
        return [y ? plural('year', y) : '', m ? plural('month', m) : ''].filter(Boolean).join(' ');
    }

    get minTermLabel() { return t('nMonths', { n: this.limits.minTerm }); }
    get maxTermLabel() { return t('nMonths', { n: this.limits.maxTerm }); }

    handleNumber(event) {
        const field = event.target.dataset.field;
        const raw = event.target.value;
        if (raw === '' || Number.isNaN(Number(raw))) {
            return;
        }
        this[field] = Number(raw);
    }

    handleBlur(event) {
        const field = event.target.dataset.field;
        const l = this.limits;
        const ranges = {
            amount: [l.minAmount, l.maxAmount],
            term: [l.minTerm, l.maxTerm],
            rate: [RATE.min, RATE.max],
            extra: [0, l.maxAmount]
        };
        const [min, max] = ranges[field];
        let value = clamp(Number(this[field]) || 0, min, max);
        if (field === 'term') value = Math.round(value);
        this[field] = value;
        event.target.value = value;
    }

    handleStart(event) {
        this.start = event.target.value || defaultStart();
    }

    setType(event) {
        this.type = event.currentTarget.dataset.type;
    }

    get amortClass() {
        return this.type === 'amortization' ? 'seg seg-on' : 'seg';
    }

    get principalClass() {
        return this.type === 'principal' ? 'seg seg-on' : 'seg';
    }

    get amortPressed() {
        return this.type === 'amortization' ? 'true' : 'false';
    }

    get principalPressed() {
        return this.type === 'principal' ? 'true' : 'false';
    }

    get typeHelp() {
        return this.type === 'amortization'
            ? L.helpAmortization
            : L.helpPrincipal;
    }

    toggleExtra() {
        this.showExtra = !this.showExtra;
        if (!this.showExtra) {
            this.extra = 0;
        }
    }

    get extraExpanded() {
        return this.showExtra ? 'true' : 'false';
    }

    get extraChevron() {
        return this.showExtra ? 'utility:chevrondown' : 'utility:chevronright';
    }

    // ---------- results ----------

    get valid() {
        return this.amount > 0 && this.term > 0 && this.rate >= 0;
    }

    get schedule() {
        if (!this.valid) return [];
        return buildSchedule({
            amount: this.amount,
            rate: this.rate,
            months: Math.round(this.term),
            type: this.type,
            extra: this.showExtra ? this.extra : 0,
            start: this.start
        });
    }

    get baseline() {
        if (!this.valid || !(this.showExtra && this.extra > 0)) return null;
        return buildSchedule({ amount: this.amount, rate: this.rate, months: Math.round(this.term), type: this.type, start: this.start });
    }

    get totals() {
        const rows = this.schedule;
        const interest = rows.reduce((s, r) => s + r.interest, 0);
        const paid = rows.reduce((s, r) => s + r.payment, 0);
        return { interest, paid, count: rows.length };
    }

    get headline() {
        const rows = this.schedule;
        if (!rows.length) return { label: L.monthlyPayment, value: money(0) };
        if (this.type === 'principal') {
            return { label: L.firstPayment, value: money(rows[0].payment) };
        }
        const r = this.rate / 1200;
        const n = Math.round(this.term);
        const emi = r === 0 ? this.amount / n : (this.amount * r * Math.pow(1 + r, n)) / (Math.pow(1 + r, n) - 1);
        return { label: L.monthlyPayment, value: money(emi) };
    }

    get headlineNote() {
        const rows = this.schedule;
        if (!rows.length) return '';
        if (this.type === 'principal') {
            return t('fallsTo', { amount: money(rows[rows.length - 1].payment) });
        }
        return this.showExtra && this.extra > 0 ? t('plusExtra', { amount: money(this.extra) }) : t('forMonths', { n: this.term });
    }

    get resultRows() {
        const tot = this.totals;
        const rows = this.schedule;
        const list = [
            { key: 'principal', label: L.loanAmount, value: money(this.amount) },
            { key: 'interest', label: L.totalInterest, value: money(tot.interest) },
            { key: 'total', label: L.totalRepay, value: money(tot.paid), strong: true },
            { key: 'first', label: L.firstPayment, value: rows.length ? fullDate(rows[0].date) : '—' },
            { key: 'last', label: L.paidOff, value: rows.length ? monthYear(rows[rows.length - 1].date) : '—' }
        ];
        return list.map((r) => ({ ...r, cls: r.strong ? 'res-row res-strong' : 'res-row' }));
    }

    get savings() {
        const base = this.baseline;
        if (!base) return null;
        const baseInterest = base.reduce((s, r) => s + r.interest, 0);
        const saved = baseInterest - this.totals.interest;
        const months = base.length - this.schedule.length;
        return {
            interest: money(saved),
            months: plural('month', months)
        };
    }

    get split() {
        const tot = this.totals;
        const total = this.amount + tot.interest || 1;
        const principalPct = Math.round((this.amount / total) * 100);
        const circumference = 2 * Math.PI * 48;
        const principalLength = (circumference * this.amount) / total;
        return {
            principalPct: principalPct + '%',
            interestPct: 100 - principalPct + '%',
            dash: `${principalLength.toFixed(2)} ${circumference.toFixed(2)}`,
            total: money(this.amount + tot.interest, 0),
            ariaLabel: t('splitAria', { p: principalPct, i: 100 - principalPct, total: money(this.amount + tot.interest, 0) })
        };
    }

    // ---------- schedule ----------

    toggleSchedule() {
        this.showSchedule = !this.showSchedule;
    }

    get scheduleExpanded() {
        return this.showSchedule ? 'true' : 'false';
    }

    get scheduleLabel() {
        return this.showSchedule ? L.hideSchedule : L.viewSchedule;
    }

    get scheduleChevron() {
        return this.showSchedule ? 'utility:chevronup' : 'utility:chevrondown';
    }

    setScheduleView(event) {
        this.scheduleView = event.currentTarget.dataset.view;
    }

    get yearClass() {
        return this.scheduleView === 'year' ? 'seg seg-on' : 'seg';
    }

    get monthClass() {
        return this.scheduleView === 'month' ? 'seg seg-on' : 'seg';
    }

    get scheduleRows() {
        const rows = this.schedule;
        if (this.scheduleView === 'month') {
            return rows.map((r) => ({
                key: 'm' + r.n,
                period: r.n + ' · ' + monthYear(r.date),
                payment: money(r.payment),
                principal: money(r.principal),
                interest: money(r.interest),
                balance: money(r.balance)
            }));
        }
        const years = [];
        rows.forEach((r) => {
            const index = Math.floor((r.n - 1) / 12);
            if (!years[index]) {
                years[index] = { key: 'y' + index, from: r.date, to: r.date, payment: 0, principal: 0, interest: 0, balance: 0 };
            }
            const y = years[index];
            y.to = r.date;
            y.payment += r.payment;
            y.principal += r.principal;
            y.interest += r.interest;
            y.balance = r.balance;
        });
        return years.map((y, i) => ({
            key: y.key,
            period: t('yearPeriod', { n: i + 1, from: monthYear(y.from), to: monthYear(y.to) }),
            payment: money(y.payment),
            principal: money(y.principal),
            interest: money(y.interest),
            balance: money(y.balance)
        }));
    }
}