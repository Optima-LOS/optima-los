import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getSummary from '@salesforce/apex/OptimaHomeController.getSummary';
import searchApplications from '@salesforce/apex/OptimaHomeController.searchApplications';
import assignToMe from '@salesforce/apex/OptimaHomeController.assignToMe';
import completeTask from '@salesforce/apex/OptimaHomeController.completeTask';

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

const TABS = [
    { key: 'mine', label: 'My queue', empty: 'Your queue is clear. Pick something up from Team.' },
    { key: 'team', label: 'Team', empty: 'No other applications in review.' },
    { key: 'waitingOnApplicant', label: 'Waiting on applicant', empty: 'Nobody owes us information right now.' }
];

const money = (value) =>
    new Intl.NumberFormat('en-US', { style: 'currency', currency: 'USD', maximumFractionDigits: 0 }).format(value || 0);

const compactMoney = (value) =>
    new Intl.NumberFormat('en-US', { style: 'currency', currency: 'USD', notation: 'compact', maximumFractionDigits: 1 }).format(value || 0);

const dayFormat = new Intl.DateTimeFormat('en-GB', { day: 'numeric', month: 'short' });

function age(hours) {
    if (hours == null) return '—';
    if (hours < 1) return 'now';
    if (hours < 24) return Math.round(hours) + 'h';
    const days = Math.floor(hours / 24);
    return days + 'd';
}

function initials(name) {
    return (name || '?').split(' ').filter(Boolean).slice(0, 2).map((p) => p[0].toUpperCase()).join('');
}

export default class OptimaHomeDashboard extends NavigationMixin(LightningElement) {
    /** 'main' = greeting, tiles and work list; 'side' = tasks and team pipeline; 'all' = both. */
    @api section = 'all';

    s;
    loading = true;
    errorMessage;
    tab = 'mine';
    busyId;

    searchTerm = '';
    searchResults;
    searching = false;
    searchTimer;

    connectedCallback() {
        this.load();
    }

    disconnectedCallback() {
        clearTimeout(this.searchTimer);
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

    get showMain() {
        return this.section !== 'side';
    }

    get showSide() {
        return this.section !== 'main';
    }

    get mainClass() {
        return this.section === 'all' ? 'main main-split' : 'main';
    }

    // ---------- greeting ----------

    get greeting() {
        const h = new Date().getHours();
        const part = h < 12 ? 'Good morning' : h < 18 ? 'Good afternoon' : 'Good evening';
        return this.s?.firstName ? part + ', ' + this.s.firstName : part;
    }

    get today() {
        return new Intl.DateTimeFormat('en-GB', { weekday: 'long', day: 'numeric', month: 'long' }).format(new Date());
    }

    get headline() {
        const s = this.s;
        const parts = [];
        if (s.myQueue) parts.push(s.myQueue + (s.myQueue === 1 ? ' application' : ' applications') + ' in your queue');
        if (s.docsToVerify) parts.push(s.docsToVerify + (s.docsToVerify === 1 ? ' document' : ' documents') + ' to verify');
        if (s.myOverdue) parts.push(s.myOverdue + ' overdue');
        if (!parts.length) return 'Your queue is clear.';
        return parts.join(' · ') + '.';
    }

    // ---------- search ----------

    handleSearch(event) {
        this.searchTerm = event.target.value;
        clearTimeout(this.searchTimer);
        if (this.searchTerm.trim().length < 2) {
            this.searchResults = undefined;
            return;
        }
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.searchTimer = setTimeout(() => this.runSearch(), 300);
    }

    async runSearch() {
        this.searching = true;
        try {
            const rows = await searchApplications({ term: this.searchTerm });
            this.searchResults = rows.map((a) => ({
                ...a,
                applicantName: a.applicant || 'Applicant',
                detail: [a.name, a.product, a.amount != null ? money(a.amount) : null].filter(Boolean).join(' · '),
                chipClass: 'chip chip-' + (STATUS_CHIP[a.status] || 'grey')
            }));
        } catch (e) {
            this.searchResults = [];
        } finally {
            this.searching = false;
        }
    }

    handleSearchKey(event) {
        if (event.key === 'Escape') {
            this.clearSearch();
        }
    }

    clearSearch() {
        this.searchTerm = '';
        this.searchResults = undefined;
    }

    get showResults() {
        return this.searchResults !== undefined;
    }

    get hasResults() {
        return this.searchResults && this.searchResults.length > 0;
    }

    // ---------- tiles ----------

    get tiles() {
        const s = this.s;
        return [
            {
                key: 'queue',
                label: 'My queue',
                value: s.myQueue,
                note: s.waitingOnApplicant.length + ' waiting on applicants',
                icon: 'utility:inbox',
                cls: 'tile tile-navy'
            },
            {
                key: 'docs',
                label: 'Documents to verify',
                value: s.docsToVerify,
                note: s.docsToVerify ? 'Uploaded, not reviewed yet' : 'Nothing to verify',
                icon: 'utility:file',
                cls: s.docsToVerify ? 'tile tile-sky' : 'tile tile-green'
            },
            {
                key: 'overdue',
                label: 'Overdue · ' + s.waitingHours + 'h+',
                value: s.myOverdue,
                note: s.myOverdue ? 'In your queue, act today' : 'All on time',
                icon: 'utility:clock',
                cls: s.myOverdue ? 'tile tile-red' : 'tile tile-green'
            },
            {
                key: 'decisions',
                label: 'My decisions · this week',
                value: s.myDecisionsWeek,
                note: s.avgDecisionDays != null ? 'Team average ' + s.avgDecisionDays + ' days' : 'Sent on, approved or rejected',
                icon: 'utility:approval',
                cls: 'tile tile-green'
            }
        ];
    }

    // ---------- work list ----------

    get tabs() {
        return TABS.map((t) => {
            const count = (this.s[t.key] || []).length;
            return {
                ...t,
                count,
                cls: t.key === this.tab ? 'tab tab-on' : 'tab',
                selected: t.key === this.tab ? 'true' : 'false'
            };
        });
    }

    selectTab(event) {
        this.tab = event.currentTarget.dataset.key;
    }

    get isTeamTab() {
        return this.tab === 'team';
    }

    get emptyText() {
        return TABS.find((t) => t.key === this.tab).empty;
    }

    get workRows() {
        const limit = this.s.waitingHours;
        return (this.s[this.tab] || []).map((w) => {
            const overdue = w.hoursWaiting != null && w.hoursWaiting > limit;
            const pct = w.docsTotal ? Math.round((w.docsVerified / w.docsTotal) * 100) : 0;
            return {
                ...w,
                initials: initials(w.applicant),
                applicantName: w.applicant || 'Applicant',
                detail: [w.name, w.product, w.amount != null ? money(w.amount) : null, w.termMonths ? w.termMonths + ' mo' : null]
                    .filter(Boolean)
                    .join(' · '),
                chipClass: 'chip chip-' + (STATUS_CHIP[w.status] || 'grey'),
                hasDocs: w.docsTotal > 0,
                docText: w.docsVerified + '/' + w.docsTotal + ' verified',
                docStyle: 'width:' + pct + '%',
                docFillClass: pct === 100 ? 'doc-fill doc-done' : 'doc-fill',
                age: age(w.hoursWaiting),
                ageTitle: w.submittedDate ? 'Submitted ' + dayFormat.format(new Date(w.submittedDate)) : 'Not submitted',
                ageClass: overdue ? 'age age-late' : 'age',
                actionClass: 'action action-' + (w.nextTone || 'navy'),
                owner: w.mine ? 'You' : w.ownerName,
                busy: this.busyId === w.id
            };
        });
    }

    get hasWork() {
        return this.workRows.length > 0;
    }

    async takeOver(event) {
        event.stopPropagation();
        const id = event.currentTarget.dataset.id;
        this.busyId = id;
        try {
            await assignToMe({ applicationId: id });
            this.toast('success', 'Assigned to you', 'The application is now in your queue.');
            await this.load();
        } catch (e) {
            this.toast('error', 'Not assigned', e?.body?.message || 'Something went wrong.');
        } finally {
            this.busyId = undefined;
        }
    }

    // ---------- tasks ----------

    get taskRows() {
        const today = new Date();
        today.setHours(0, 0, 0, 0);
        return (this.s.tasks || []).map((t) => {
            let when = 'No date';
            let whenClass = 'when';
            if (t.dueDate) {
                const [y, m, d] = t.dueDate.split('-').map(Number);
                const due = new Date(y, m - 1, d);
                const diff = Math.round((due - today) / 86400000);
                if (diff < 0) {
                    when = 'Overdue · ' + dayFormat.format(due);
                    whenClass = 'when when-late';
                } else if (diff === 0) {
                    when = 'Today';
                    whenClass = 'when when-today';
                } else {
                    when = diff === 1 ? 'Tomorrow' : dayFormat.format(due);
                }
            }
            return { ...t, when, whenClass, high: t.priority === 'High', busy: this.busyId === t.id };
        });
    }

    get hasTasks() {
        return this.taskRows.length > 0;
    }

    async finishTask(event) {
        const id = event.currentTarget.dataset.id;
        this.busyId = id;
        try {
            await completeTask({ taskId: id });
            this.toast('success', 'Task completed', '');
            await this.load();
        } catch (e) {
            this.toast('error', 'Not completed', e?.body?.message || 'Something went wrong.');
        } finally {
            this.busyId = undefined;
        }
    }

    // ---------- pipeline ----------

    get stageTotal() {
        return (this.s?.stages || []).reduce((sum, st) => sum + st.count, 0);
    }

    get pipeline() {
        return (this.s?.stages || []).map((st) => {
            const tone = STAGE_TONE[st.stage] || 'grey';
            return {
                ...st,
                key: st.stage,
                segStyle: 'flex-grow:' + st.count,
                segClass: 'seg-bar fill-' + tone,
                dotClass: 'dot fill-' + tone,
                hasCount: st.count > 0,
                title: st.stage + ': ' + st.count
            };
        });
    }

    get hasPipeline() {
        return this.stageTotal > 0;
    }

    get teamStats() {
        const s = this.s;
        return [
            { key: 'review', label: 'In review', value: s.teamInReview + ' · ' + compactMoney(s.teamInReviewAmount) },
            { key: 'approved', label: 'Approved this month', value: s.approvedThisMonth + ' · ' + compactMoney(s.approvedAmountThisMonth) },
            { key: 'avg', label: 'Avg. time to decision', value: s.avgDecisionDays != null ? s.avgDecisionDays + ' days' : '—' }
        ];
    }

    // ---------- navigation ----------

    openRecord(event) {
        const { id, object } = event.currentTarget.dataset;
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: id, objectApiName: object || 'ApplicationForm', actionName: 'view' }
        });
    }

    openList(event) {
        const object = event.currentTarget.dataset.object;
        this[NavigationMixin.Navigate]({
            type: 'standard__objectPage',
            attributes: { objectApiName: object, actionName: 'list' },
            state: { filterName: 'Recent' }
        });
    }

    toast(variant, title, message) {
        this.dispatchEvent(new ShowToastEvent({ variant, title, message }));
    }
}
