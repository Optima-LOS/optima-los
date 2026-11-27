import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import getAccount from '@salesforce/apex/OptimaAccountRecordController.getAccount';
import createFollowUpTask from '@salesforce/apex/OptimaAccountRecordController.createFollowUpTask';
import OptimaRecordEditModal from 'c/optimaRecordEditModal';
import { makeT, valueLabel, intlLocale, isSpanish } from 'c/optimaLosI18n';
import LABELS from './labels';

const t = makeT(LABELS);
const L = isSpanish ? { ...LABELS.en, ...LABELS.es } : LABELS.en;
// Spanish labels for values the shared map does not cover (segments, opportunity stages, languages).
const LOCAL_ES = {
    Customer: 'Cliente',
    Prospect: 'Prospecto',
    'Application Submitted': 'Solicitud enviada',
    'Under Review': 'En revisión',
    'Awaiting Approval': 'En espera de aprobación',
    'Closed Won': 'Cerrada ganada',
    'Closed Lost': 'Cerrada perdida',
    es: 'Español',
    en: 'Inglés'
};
const label = (v) => (isSpanish && LOCAL_ES[v] != null ? LOCAL_ES[v] : valueLabel(v));

const PERSON_SECTIONS = [
    {
        title: t('secContact'),
        description: t('secContactDesc'),
        fields: ['FirstName', 'LastName', 'PersonEmail', 'PersonMobilePhone', 'Phone', 'Preferred_Language__c']
    },
    {
        title: t('secPersonal'),
        description: t('secPersonalDesc'),
        fields: ['PersonBirthdate', 'PersonTitle']
    },
    {
        title: t('secBusiness'),
        description: t('secBusinessDesc'),
        fields: ['Business_Name__c', 'Employment_Type__c', 'Monthly_Income__c', 'Years_In_Business__c']
    },
    {
        title: t('secAddress'),
        description: t('secMailingDesc'),
        fields: [{ name: 'PersonMailingStreet', span: 2 }, 'PersonMailingCity', 'PersonMailingState', 'PersonMailingPostalCode', 'PersonMailingCountry']
    }
];

const BUSINESS_SECTIONS = [
    { title: t('secBusiness'), description: t('secCompanyDesc'), fields: ['Name', 'Phone', 'Website', 'Industry'] },
    {
        title: t('secAddress'),
        description: t('secBillingDesc'),
        fields: [{ name: 'BillingStreet', span: 2 }, 'BillingCity', 'BillingState', 'BillingPostalCode', 'BillingCountry']
    }
];

const STATUS_TONE = {
    Approved: 'green',
    Rejected: 'red',
    'More Information Required': 'amber',
    'Pending Manager Approval': 'navy',
    'Under Review': 'sky',
    Submitted: 'sky'
};

const money = (value) =>
    new Intl.NumberFormat(intlLocale('en-US'), { style: 'currency', currency: 'USD', maximumFractionDigits: 0 }).format(value || 0);

const day = (value) =>
    value ? new Intl.DateTimeFormat(intlLocale('en-GB'), { day: 'numeric', month: 'short', year: 'numeric' }).format(new Date(value)) : null;

// Customer 360 amounts keep the cents, like the core system.
const exact = (value) =>
    new Intl.NumberFormat(intlLocale('en-US'), { style: 'currency', currency: 'USD', minimumFractionDigits: 2 }).format(value || 0);

// Date-only values (yyyy-mm-dd) are read as local dates, so they do not shift a day west of UTC.
const dateOnly = (value) => (value ? day(value + 'T12:00:00') : null);

const TABS = [
    { key: '360', label: t('tab360'), icon: 'utility:hierarchy' },
    { key: 'profile', label: t('tabProfile'), icon: 'utility:user' }
];

const SERVICE_TONE = { Completado: 'green', 'En curso': 'sky', Activo: 'navy' };

const ALERT_ICON = { danger: 'utility:error', warning: 'utility:warning', info: 'utility:info' };

const TIMELINE_ICON = {
    customer: 'utility:favorite',
    loan: 'utility:currency',
    paid: 'utility:check',
    deposit: 'utility:product_consumed',
    service: 'utility:education',
    application: 'utility:description',
    approved: 'utility:check',
    rejected: 'utility:close'
};

// Payment load: installments as a share of monthly sales. Product_Policy caps capacity at 50%.
const LOAD_WATCH = 30;
const LOAD_LIMIT = 50;

export default class OptimaAccountRecord extends NavigationMixin(LightningElement) {
    @api recordId;

    c;
    loading = true;
    errorMessage;
    activeTab;
    creatingTask = false;
    followUpId;

    get L() {
        return L;
    }

    connectedCallback() {
        this.load();
    }

    load = async () => {
        this.loading = !this.c;
        try {
            this.c = await getAccount({ recordId: this.recordId });
            this.errorMessage = undefined;
            if (!this.activeTab) {
                this.activeTab = this.c.hasCore ? '360' : 'profile';
            }
        } catch (e) {
            this.errorMessage = e?.body?.message || e?.message || t('genericError');
        } finally {
            this.loading = false;
        }
    };

    // ---------- header ----------

    get initials() {
        return (this.c?.name || '?').split(' ').filter(Boolean).slice(0, 2).map((p) => p[0].toUpperCase()).join('');
    }

    get kicker() {
        return this.c.isPerson ? t('kickerPerson') : t('kickerBusiness');
    }

    get segmentLabel() {
        return label(this.c.segment);
    }

    get segmentBadge() {
        return this.c.segment === 'Customer' ? 'badge badge-success' : 'badge badge-navy';
    }

    get subtitle() {
        const parts = [];
        if (this.c.businessName) parts.push(this.c.businessName);
        if (this.c.city) parts.push(this.c.city);
        if (this.c.customerSince) parts.push(t('customerSince', { date: day(this.c.customerSince) }));
        else if (this.c.createdDate) parts.push(t('prospectSince', { date: day(this.c.createdDate) }));
        if (this.c.ownerName) parts.push(t('advisor', { name: this.c.ownerName }));
        return parts.join(' · ');
    }

    get hasDocuments() {
        return (this.c.documents || []).length > 0;
    }

    // ---------- tabs ----------

    get tabs() {
        return TABS.map((t) => ({
            ...t,
            selected: String(t.key === this.activeTab),
            cls: t.key === this.activeTab ? 'tab tab-on' : 'tab'
        }));
    }

    get show360() {
        return this.activeTab === '360';
    }

    get showProfile() {
        return this.activeTab === 'profile';
    }

    selectTab(event) {
        this.activeTab = event.currentTarget.dataset.key;
    }

    // ---------- Customer 360 ----------

    get rel() {
        const c = this.c;
        return {
            total: exact(c.totalRelationship),
            loans: exact(c.loanBalance),
            installments: exact(c.monthlyInstallments),
            savings: exact(c.savingsBalance),
            deposits: exact(c.timeDeposits)
        };
    }

    get nbaTitle() {
        if (this.c.nextBestAction) return this.c.nextBestAction;
        return this.c.worstDaysPastDue > 30 ? t('noneInArrears') : t('noOffer');
    }

    get nbaClass() {
        if (this.c.nextBestAction) return 'surface nba nba-offer';
        return this.c.worstDaysPastDue > 30 ? 'surface nba nba-arrears' : 'surface nba';
    }

    get nbaIcon() {
        if (this.c.nextBestAction) return 'utility:offline_cached';
        return this.c.worstDaysPastDue > 30 ? 'utility:warning' : 'utility:info';
    }

    get installmentsText() {
        return t('aMonth', { amount: this.rel.installments });
    }

    get paymentLoadOfSales() {
        return t('ofSales', { pct: this.paymentLoadText });
    }

    get hasPaymentLoad() {
        return this.c.paymentLoad != null;
    }

    get paymentLoadText() {
        return this.c.paymentLoad + '%';
    }

    get paymentLoadClass() {
        const load = this.c.paymentLoad;
        return load > LOAD_LIMIT ? 'load load-red' : load > LOAD_WATCH ? 'load load-amber' : 'load';
    }

    get mix() {
        const c = this.c;
        const total = c.totalRelationship || 0;
        return [
            { key: 'loans', label: t('loans'), value: c.loanBalance, tone: 'navy' },
            { key: 'savings', label: t('savings'), value: c.savingsBalance, tone: 'sky' },
            { key: 'dpf', label: t('timeDeposits'), value: c.timeDeposits, tone: 'green' }
        ].map((m) => {
            const pct = total ? Math.round(((m.value || 0) / total) * 100) : 0;
            return {
                ...m,
                pct: pct + '%',
                amount: exact(m.value),
                title: m.label + ': ' + exact(m.value),
                cls: 'mix-seg mix-' + m.tone,
                dot: 'mix-dot mix-' + m.tone,
                style: 'width:' + (total ? ((m.value || 0) / total) * 100 : 0) + '%'
            };
        });
    }

    get hasAlerts() {
        return (this.c.alerts || []).length > 0;
    }

    get alertRows() {
        return (this.c.alerts || []).map((a) => ({
            ...a,
            cls: 'alert alert-' + a.tone,
            icon: ALERT_ICON[a.tone] || ALERT_ICON.info
        }));
    }

    get timelineRows() {
        return (this.c.timeline || []).map((e) => ({
            ...e,
            when: dateOnly(e.eventDate),
            icon: TIMELINE_ICON[e.kind] || 'utility:record',
            cls: 'tl-item tl-' + e.kind + (e.upcoming ? ' tl-upcoming' : '')
        }));
    }

    async createFollowUp() {
        this.creatingTask = true;
        try {
            this.followUpId = await createFollowUpTask({
                recordId: this.recordId,
                action: this.c.nextBestAction,
                reason: this.c.nextBestActionReason
            });
            this.toast('success', t('taskCreatedToast'), t('taskCreatedMsg', { action: this.c.nextBestAction }));
        } catch (e) {
            this.toast('error', t('taskNotCreated'), e?.body?.message || e?.message || t('genericError'));
        } finally {
            this.creatingTask = false;
        }
    }

    get hasLoans() {
        return (this.c.loans || []).length > 0;
    }

    get loanCount() {
        const open = (this.c.loans || []).filter((l) => l.status !== 'Closed').length;
        return t('loanCount', { open, total: (this.c.loans || []).length });
    }

    get loanRows() {
        return (this.c.loans || []).map((l) => {
            const closed = l.status === 'Closed';
            const late = l.daysPastDue > 0;
            const paid = l.paymentsMade || 0;
            const pct = l.term ? Math.min(100, Math.round((paid / l.term) * 100)) : 0;
            return {
                ...l,
                title: l.name,
                chip: closed ? t('paidOff') : late ? t('daysPastDue', { days: l.daysPastDue }) : t('upToDate'),
                chipClass: 'chip chip-' + (closed ? 'grey' : l.daysPastDue > 30 ? 'red' : late ? 'amber' : 'green'),
                outstandingText: exact(l.outstanding),
                principalText: exact(l.principal),
                installmentText: closed ? '—' : exact(l.installment),
                dateLabel: closed ? t('paidOff') : late ? t('overdueSince') : t('nextPayment'),
                dateText: dateOnly(closed ? l.closingDate : l.nextPayment) || '—',
                hasProgress: !!l.term,
                progressText: [t('paymentsProgress', { paid, term: l.term }), l.interestRate != null ? t('aYear', { rate: l.interestRate }) : null]
                    .filter(Boolean).join(' · '),
                barClass: 'bar ' + (late ? (l.daysPastDue > 30 ? 'bar-red' : 'bar-amber') : 'bar-green'),
                barStyle: 'width:' + pct + '%'
            };
        });
    }

    get hasDeposits() {
        return (this.c.deposits || []).length > 0;
    }

    get depositCount() {
        return t('accounts', { count: (this.c.deposits || []).length });
    }

    get depositRows() {
        return (this.c.deposits || []).map((d) => {
            const dpf = d.type === 'Time Deposit';
            return {
                ...d,
                title: d.name,
                icon: dpf ? 'utility:lock' : 'utility:product_consumed',
                balanceText: exact(d.balance),
                detail: [
                    dpf ? t('timeDeposit') : t('savings'),
                    d.interestRate != null ? t('aYear', { rate: d.interestRate }) : null,
                    dpf && d.maturityDate ? t('matures', { date: dateOnly(d.maturityDate) }) : d.openingDate ? t('opened', { date: dateOnly(d.openingDate) }) : null
                ].filter(Boolean).join(' · ')
            };
        });
    }

    get hasServices() {
        return (this.c.services || []).length > 0;
    }

    get serviceRows() {
        return (this.c.services || []).map((s) => ({
            ...s,
            detail: s.completedDate ? t('completed', { date: dateOnly(s.completedDate) }) : null,
            chipClass: 'chip chip-' + (SERVICE_TONE[s.status] || 'grey')
        }));
    }

    get relationshipFacts() {
        const c = this.c;
        return [
            { key: 'since', label: t('customerSinceLabel'), value: day(c.customerSince) || '—' },
            { key: 'segment', label: t('commercialSegment'), value: c.coreSegment || '—' },
            { key: 'branch', label: t('branch'), value: c.branch || '—' },
            { key: 'source', label: t('dataSource'), value: 'Core Bancario (simulado)' }
        ];
    }

    // ---------- numbers ----------

    get totalApproved() {
        return money(this.c.totalApproved);
    }

    get openPipeline() {
        return money(this.c.openPipeline);
    }

    // ---------- profile ----------

    get profileTitle() {
        return this.c.isPerson ? t('profile') : t('account');
    }

    get facts() {
        const c = this.c;
        const rows = [
            { key: 'email', label: t('email'), value: c.email || '—', href: c.email ? 'mailto:' + c.email : null },
            { key: 'mobile', label: t('mobile'), value: c.mobile || c.phone || '—', href: c.mobile || c.phone ? 'tel:' + String(c.mobile || c.phone).replace(/[^+0-9]/g, '') : null },
            { key: 'birth', label: t('dateOfBirth'), value: day(c.birthdate) || '—' },
            { key: 'occupation', label: t('economicActivity'), value: c.occupation || '—' },
            { key: 'address', label: t('address'), value: c.address || '—', wide: true },
            { key: 'language', label: t('language'), value: label(c.language) || '—' },
            { key: 'owner', label: t('advisorLabel'), value: c.ownerName || '—', id: c.ownerId, object: 'User' }
        ];
        const shown = c.isPerson ? rows : rows.filter((f) => ['mobile', 'address', 'owner'].includes(f.key));
        return shown.map((f) => ({ ...f, cls: f.wide ? 'fact-wide' : '' }));
    }

    get businessFacts() {
        const c = this.c;
        return [
            { key: 'name', label: t('business'), value: c.businessName || '—', wide: true },
            { key: 'type', label: t('customerSegment'), value: valueLabel(c.employmentType) || '—' },
            { key: 'years', label: t('yearsInBusiness'), value: c.yearsInBusiness != null ? String(c.yearsInBusiness) : '—' },
            { key: 'income', label: t('monthlyIncome'), value: c.monthlyIncome != null ? money(c.monthlyIncome) : '—' }
        ].map((f) => ({ ...f, cls: f.wide ? 'fact-wide' : '' }));
    }

    // ---------- applications and opportunities ----------

    get hasApplications() {
        return (this.c.applications || []).length > 0;
    }

    get applicationTotal() {
        return t('total', { count: this.c.applicationCount });
    }

    get applicationRows() {
        return (this.c.applications || []).map((a) => ({
            ...a,
            productName: a.product || t('application'),
            statusLabel: valueLabel(a.status),
            detail: [
                a.status === 'Approved' && a.approvedAmount != null ? t('approvedAmount', { amount: money(a.approvedAmount) }) : a.amount != null ? money(a.amount) : null,
                a.termMonths ? t('months', { n: a.termMonths }) : null,
                a.submittedDate ? t('submitted', { date: day(a.submittedDate) }) : t('started', { date: day(a.createdDate) })
            ].filter(Boolean).join(' · '),
            chipClass: 'chip chip-' + (STATUS_TONE[a.status] || 'grey')
        }));
    }

    get opportunityCount() {
        return (this.c.opportunities || []).length;
    }

    get opportunityTotal() {
        return t('total', { count: this.opportunityCount });
    }

    get hasOpportunities() {
        return this.opportunityCount > 0;
    }

    get opportunityRows() {
        return (this.c.opportunities || []).map((o) => ({
            ...o,
            detail: [o.amount != null ? money(o.amount) : null, o.closeDate ? t(o.isClosed ? 'closed' : 'close', { date: day(o.closeDate) }) : null, o.ownerName]
                .filter(Boolean).join(' · '),
            stageLabel: label(o.stage),
            chipClass: 'chip chip-' + (o.isWon ? 'green' : o.isClosed ? 'red' : 'sky')
        }));
    }

    // ---------- navigation and edit ----------

    openRecord(event) {
        const { id, object } = event.currentTarget.dataset;
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: id, objectApiName: object, actionName: 'view' }
        });
    }

    async openEdit() {
        const result = await OptimaRecordEditModal.open({
            size: 'medium',
            label: t('editLabel', { name: this.c.name }),
            kicker: this.c.isPerson ? t('editCustomer') : t('editAccount'),
            heading: this.c.name,
            subheading: this.c.email || this.c.businessName,
            icon: this.c.isPerson ? 'utility:user' : 'utility:company',
            objectApiName: 'Account',
            recordId: this.recordId,
            sections: this.c.isPerson ? PERSON_SECTIONS : BUSINESS_SECTIONS
        });
        if (result === 'saved') {
            this.toast('success', t('saved'), t('savedMsg', { name: this.c.name }));
            await this.load();
            try {
                await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
            } catch (e) {
                // The standard tabs refresh on their next load.
            }
        }
    }

    toast(variant, title, message) {
        this.dispatchEvent(new ShowToastEvent({ variant, title, message }));
    }
}