import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import getSummary from '@salesforce/apex/OptimaHomeController.getSummary';

const STAGE_TONE = {
    Registered: 'grey',
    'In Progress': 'grey2',
    Submitted: 'sky',
    'Under Review': 'navy3',
    'More Information Required': 'amber',
    'Pending Manager Approval': 'navy',
    Approved: 'green',
    Rejected: 'red'
};

const STATUS_CHIP = {
    Submitted: 'sky',
    'Under Review': 'navy',
    'More Information Required': 'amber',
    'Pending Manager Approval': 'navy',
    Approved: 'green',
    Rejected: 'red'
};

const money = (value) =>
    new Intl.NumberFormat('en-US', { style: 'currency', currency: 'USD', maximumFractionDigits: 0 }).format(value || 0);

const compactMoney = (value) =>
    new Intl.NumberFormat('en-US', { style: 'currency', currency: 'USD', notation: 'compact', maximumFractionDigits: 1 }).format(value || 0);

function waitingText(hours) {
    if (hours == null) return 'Not submitted';
    if (hours < 1) return 'Just now';
    if (hours < 24) return Math.round(hours) + 'h waiting';
    const days = Math.floor(hours / 24);
    return days + (days === 1 ? ' day' : ' days') + ' waiting';
}

export default class OptimaHomeDashboard extends NavigationMixin(LightningElement) {
    s;
    loading = true;
    errorMessage;

    connectedCallback() {
        this.load();
    }

    load = async () => {
        this.loading = !this.s;
        try {
            this.s = await getSummary();
            this.errorMessage = undefined;
        } catch (e) {
            this.errorMessage = e?.body?.message || e?.message || 'The dashboard could not be loaded.';
        } finally {
            this.loading = false;
        }
    };

    // ---------- greeting ----------

    get greeting() {
        const h = new Date().getHours();
        const part = h < 12 ? 'Good morning' : h < 18 ? 'Good afternoon' : 'Good evening';
        return this.s?.firstName ? part + ', ' + this.s.firstName : part;
    }

    get today() {
        return new Intl.DateTimeFormat('en-GB', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' }).format(new Date());
    }

    get headline() {
        const s = this.s;
        if (!s) return '';
        if (s.waiting > 0) {
            return s.waiting + (s.waiting === 1 ? ' application has' : ' applications have') + ' been waiting over ' + s.waitingHours + ' hours.';
        }
        if (s.inReview > 0) {
            return s.inReview + (s.inReview === 1 ? ' application is' : ' applications are') + ' in review. Nothing is overdue.';
        }
        return 'No applications waiting for review.';
    }

    // ---------- tiles ----------

    get tiles() {
        const s = this.s;
        return [
            {
                key: 'review',
                label: 'In review',
                value: s.inReview,
                note: compactMoney(s.inReviewAmount) + ' requested · ' + s.mine + ' mine',
                icon: 'utility:description',
                cls: 'tile tile-navy'
            },
            {
                key: 'waiting',
                label: 'Waiting > ' + s.waitingHours + 'h',
                value: s.waiting,
                note: s.waiting ? 'Needs attention today' : 'All on time',
                icon: 'utility:clock',
                cls: s.waiting ? 'tile tile-red' : 'tile tile-green'
            },
            {
                key: 'manager',
                label: 'Manager approval',
                value: s.pendingApproval,
                note: s.avgDecisionDays != null ? 'Avg ' + s.avgDecisionDays + ' days to decide' : 'Waiting for final approval',
                icon: 'utility:approval',
                cls: 'tile tile-sky'
            },
            {
                key: 'approved',
                label: 'Approved this month',
                value: s.approvedThisMonth,
                note: compactMoney(s.approvedAmountThisMonth) + ' · ' + s.rejectedThisMonth + ' rejected',
                icon: 'utility:success',
                cls: 'tile tile-green'
            }
        ];
    }

    // ---------- pipeline ----------

    get stageTotal() {
        return (this.s?.stages || []).reduce((sum, st) => sum + st.count, 0);
    }

    get pipeline() {
        const total = this.stageTotal || 1;
        return (this.s?.stages || []).map((st) => {
            const tone = STAGE_TONE[st.stage] || 'grey';
            return {
                ...st,
                key: st.stage,
                segStyle: 'flex-grow:' + st.count,
                segClass: 'seg-bar fill-' + tone,
                dotClass: 'dot fill-' + tone,
                hasCount: st.count > 0,
                pct: Math.round((st.count / total) * 100) + '%',
                title: st.stage + ': ' + st.count
            };
        });
    }

    get hasPipeline() {
        return this.stageTotal > 0;
    }

    // ---------- lists ----------

    rows(list) {
        return (list || []).map((a) => {
            const overdue = a.hoursWaiting != null && a.hoursWaiting > this.s.waitingHours;
            return {
                ...a,
                applicantName: a.applicant || 'Applicant',
                detail: [a.product, a.amount != null ? money(a.amount) : null].filter(Boolean).join(' · '),
                owner: a.mine ? 'You' : a.ownerName,
                wait: waitingText(a.hoursWaiting),
                waitClass: overdue ? 'wait wait-late' : 'wait',
                chipClass: 'chip chip-' + (STATUS_CHIP[a.status] || 'grey'),
                initials: (a.applicant || '?').split(' ').filter(Boolean).slice(0, 2).map((p) => p[0].toUpperCase()).join('')
            };
        });
    }

    get attentionRows() {
        return this.rows(this.s?.attention);
    }

    get latestRows() {
        return this.rows(this.s?.latest);
    }

    get hasAttention() {
        return this.attentionRows.length > 0;
    }

    get hasLatest() {
        return this.latestRows.length > 0;
    }

    // ---------- navigation ----------

    openRecord(event) {
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: event.currentTarget.dataset.id, objectApiName: 'ApplicationForm', actionName: 'view' }
        });
    }

    openList() {
        this[NavigationMixin.Navigate]({
            type: 'standard__objectPage',
            attributes: { objectApiName: 'ApplicationForm', actionName: 'list' },
            state: { filterName: 'Recent' }
        });
    }

    openLeads() {
        this[NavigationMixin.Navigate]({
            type: 'standard__objectPage',
            attributes: { objectApiName: 'Lead', actionName: 'list' },
            state: { filterName: 'Recent' }
        });
    }
}
