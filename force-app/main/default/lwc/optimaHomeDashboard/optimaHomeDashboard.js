import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getSummary from '@salesforce/apex/OptimaHomeController.getSummary';
import searchApplications from '@salesforce/apex/OptimaHomeController.searchApplications';
import assignToMe from '@salesforce/apex/OptimaHomeController.assignToMe';
import completeTask from '@salesforce/apex/OptimaHomeController.completeTask';
import LABELS from './labels';
import { makeT, valueLabel, intlLocale, isSpanish } from 'c/optimaLosI18n';

const t = makeT(LABELS);
const L = isSpanish ? { ...LABELS.en, ...LABELS.es } : LABELS.en;
const plural = (key, n) => t(key + (n === 1 ? '_one' : '_other'), { n });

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
    { key: 'mine', label: L.tabMine, empty: L.emptyMine },
    { key: 'team', label: L.tabTeam, empty: L.emptyTeam },
    { key: 'waitingOnApplicant', label: L.tabWaiting, empty: L.emptyWaiting }
];

const money = (value) =>
    new Intl.NumberFormat(intlLocale('en-US'), { style: 'currency', currency: 'USD', maximumFractionDigits: 0 }).format(value || 0);

const compactMoney = (value) =>
    new Intl.NumberFormat(intlLocale('en-US'), { style: 'currency', currency: 'USD', notation: 'compact', maximumFractionDigits: 1 }).format(value || 0);

const dayFormat = new Intl.DateTimeFormat(intlLocale('en-GB'), { day: 'numeric', month: 'short' });

function age(hours) {
    if (hours == null) return '—';
    if (hours < 1) return L.ageNow;
    if (hours < 24) return t('ageHours', { n: Math.round(hours) });
    const days = Math.floor(hours / 24);
    return t('ageDays', { n: days });
}

/** Spanish next-step text, mirroring OptimaHomeController.nextAction (which stays English for Slack / Agentforce). */
function nextActionLabel(w) {
    if (!isSpanish || !w.nextAction) return w.nextAction;
    if (w.status === 'Submitted') return L.naStart;
    if (w.status === 'More Information Required') return L.naWaiting;
    if (w.status === 'Pending Manager Approval') return L.naManager;
    if (w.docsToVerify > 0) return plural('naVerify', w.docsToVerify);
    if (w.docsRejected > 0) return plural('naReplace', w.docsRejected);
    if (w.docsMissing > 0) return plural('naMissing', w.docsMissing);
    return L.naSend;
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
            this.errorMessage = e?.body?.message || e?.message || L.loadError;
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

    get L() {
        return L;
    }

    get mainClass() {
        return this.section === 'all' ? 'main main-split' : 'main';
    }

    // ---------- greeting ----------

    get greeting() {
        const h = new Date().getHours();
        const part = h < 12 ? L.goodMorning : h < 18 ? L.goodAfternoon : L.goodEvening;
        return this.s?.firstName ? t('greetingName', { part, name: this.s.firstName }) : part;
    }

    get today() {
        return new Intl.DateTimeFormat(intlLocale('en-GB'), { weekday: 'long', day: 'numeric', month: 'long' }).format(new Date());
    }

    get headline() {
        const s = this.s;
        const parts = [];
        if (s.myQueue) parts.push(plural('headlineQueue', s.myQueue));
        if (s.docsToVerify) parts.push(plural('headlineDocs', s.docsToVerify));
        if (s.myOverdue) parts.push(t('headlineOverdue', { n: s.myOverdue }));
        if (!parts.length) return L.queueClear;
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
                applicantName: a.applicant || L.applicant,
                statusLabel: valueLabel(a.status),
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

    get noMatchText() {
        return t('noMatch', { term: this.searchTerm });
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
                label: L.tileQueue,
                value: s.myQueue,
                note: t('tileQueueNote', { n: s.waitingOnApplicant.length }),
                icon: 'utility:inbox',
                cls: 'tile tile-navy'
            },
            {
                key: 'docs',
                label: L.tileDocs,
                value: s.docsToVerify,
                note: s.docsToVerify ? L.tileDocsNote : L.tileDocsNone,
                icon: 'utility:file',
                cls: s.docsToVerify ? 'tile tile-sky' : 'tile tile-green'
            },
            {
                key: 'overdue',
                label: t('tileOverdue', { h: s.waitingHours }),
                value: s.myOverdue,
                note: s.myOverdue ? L.tileOverdueNote : L.tileOverdueNone,
                icon: 'utility:clock',
                cls: s.myOverdue ? 'tile tile-red' : 'tile tile-green'
            },
            {
                key: 'decisions',
                label: L.tileDecisions,
                value: s.myDecisionsWeek,
                note: s.avgDecisionDays != null ? t('tileDecisionsAvg', { days: s.avgDecisionDays }) : L.tileDecisionsNote,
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
                applicantName: w.applicant || L.applicant,
                detail: [w.name, w.product, w.amount != null ? money(w.amount) : null, w.termMonths ? t('months', { n: w.termMonths }) : null]
                    .filter(Boolean)
                    .join(' · '),
                chipClass: 'chip chip-' + (STATUS_CHIP[w.status] || 'grey'),
                hasDocs: w.docsTotal > 0,
                docText: t('docsVerified', { v: w.docsVerified, t: w.docsTotal }),
                docStyle: 'width:' + pct + '%',
                docFillClass: pct === 100 ? 'doc-fill doc-done' : 'doc-fill',
                age: age(w.hoursWaiting),
                ageTitle: w.submittedDate ? t('submittedOn', { date: dayFormat.format(new Date(w.submittedDate)) }) : L.notSubmitted,
                ageClass: overdue ? 'age age-late' : 'age',
                actionClass: 'action action-' + (w.nextTone || 'navy'),
                nextActionLabel: nextActionLabel(w),
                owner: w.mine ? L.you : w.ownerName,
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
            this.toast('success', L.assignedTitle, L.assignedMsg);
            await this.load();
        } catch (e) {
            this.toast('error', L.notAssigned, e?.body?.message || L.somethingWrong);
        } finally {
            this.busyId = undefined;
        }
    }

    // ---------- tasks ----------

    get taskRows() {
        const today = new Date();
        today.setHours(0, 0, 0, 0);
        return (this.s.tasks || []).map((task) => {
            let when = L.noDate;
            let whenClass = 'when';
            if (task.dueDate) {
                const [y, m, d] = task.dueDate.split('-').map(Number);
                const due = new Date(y, m - 1, d);
                const diff = Math.round((due - today) / 86400000);
                if (diff < 0) {
                    when = t('overdueDate', { date: dayFormat.format(due) });
                    whenClass = 'when when-late';
                } else if (diff === 0) {
                    when = L.today;
                    whenClass = 'when when-today';
                } else {
                    when = diff === 1 ? L.tomorrow : dayFormat.format(due);
                }
            }
            // 'Task' is the controller's fallback for a blank subject (shared with Slack, so it stays English there).
            const subject = isSpanish && task.subject === 'Task' ? L.task : task.subject;
            return { ...task, subject, when, whenClass, high: task.priority === 'High', busy: this.busyId === task.id };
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
            this.toast('success', L.taskCompleted, '');
            await this.load();
        } catch (e) {
            this.toast('error', L.notCompleted, e?.body?.message || L.somethingWrong);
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
                stageLabel: valueLabel(st.stage),
                title: valueLabel(st.stage) + ': ' + st.count
            };
        });
    }

    get totalText() {
        return t('total', { n: this.stageTotal });
    }

    get hasPipeline() {
        return this.stageTotal > 0;
    }

    get teamStats() {
        const s = this.s;
        return [
            { key: 'review', label: L.statInReview, value: s.teamInReview + ' · ' + compactMoney(s.teamInReviewAmount) },
            { key: 'approved', label: L.statApproved, value: s.approvedThisMonth + ' · ' + compactMoney(s.approvedAmountThisMonth) },
            { key: 'avg', label: L.statAvg, value: s.avgDecisionDays != null ? t('days', { n: s.avgDecisionDays }) : '—' }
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