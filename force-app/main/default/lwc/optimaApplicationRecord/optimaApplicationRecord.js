import { LightningElement, api, wire } from 'lwc';
import { NavigationMixin, CurrentPageReference } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import getApplication from '@salesforce/apex/OptimaApplicationRecordController.getApplication';
import changeStatus from '@salesforce/apex/OptimaApplicationRecordController.changeStatus';
import reviewDocument from '@salesforce/apex/OptimaApplicationRecordController.reviewDocument';
import fetchCreditGrade from '@salesforce/apex/OptimaApplicationRecordController.fetchCreditGrade';
import draftComment from '@salesforce/apex/OptimaReviewDraftService.draftComment';
import OptimaOwnerModal from 'c/optimaOwnerModal';
import { makeT, isSpanish, valueLabel, intlLocale } from 'c/optimaLosI18n';
import LABELS, { VALUE_ES } from './labels';

const t = makeT(LABELS);
const L = isSpanish ? { ...LABELS.en, ...LABELS.es } : LABELS.en;
// Spanish users get their own locale; English keeps the browser default exactly as before.
const DATE_LOCALE = isSpanish ? intlLocale() : undefined;
const localValue = (v) => (isSpanish && VALUE_ES[v] != null ? VALUE_ES[v] : valueLabel(v));
// A rejected document is "Rechazado" (masculine); the other document statuses come from the shared labels.
const docStatusLabel = (v) => (v === 'Rejected' ? localValue(v) : valueLabel(v));

// Path stages in order. The last stage shows Approved or Rejected once the application is closed.
const STEPS = ['Registered', 'In Progress', 'Submitted', 'Under Review', 'Pending Manager Approval', 'Approved'];
const STEP_LABELS = { 'Pending Manager Approval': t('stepManagerApproval') };
const CLOSED = ['Approved', 'Rejected'];
// Stages the applicant drives from the website; reviewers don't set them.
const APPLICANT_STAGES = ['Registered', 'In Progress'];
const WAITING_STATUSES = ['Submitted', 'Under Review', 'Pending Manager Approval'];
const WAITING_WARN_DAYS = 3;
// Fetch Credit Grade is available only at this status.
const CREDIT_GRADE_STATUS = 'Under Review';
const GRADE_TONES = { A: 'success', B: 'info', C: 'warning', D: 'danger' };
// Bureau bands, best to worst.
const CATEGORY_TONES = { A1: 'success', A2: 'info', A3: 'warning', B1: 'danger' };

// The path button says what will actually happen next.
const NEXT_LABELS = {
    Submitted: t('nextSubmitted'),
    'Under Review': t('nextUnderReview'),
    'Pending Manager Approval': t('nextManager'),
    Approved: t('nextApproved')
};

// Slack button actions -> the status dialog they open.
const SLACK_ACTIONS = {
    requestInfo: 'More Information Required',
    sendToManager: 'Pending Manager Approval',
    approve: 'Approved',
    reject: 'Rejected'
};

const STATUS_DIALOG = {
    'Pending Manager Approval': {
        title: t('dlgManagerTitle'),
        help: t('dlgManagerHelp'),
        noteLabel: t('dlgManagerNote'),
        noteRequired: false,
        aiDraft: true,
        confirmLabel: t('dlgManagerConfirm'),
        confirmClass: 'btn btn-primary'
    },
    Approved: {
        title: t('dlgApproveTitle'),
        help: t('dlgApproveHelp'),
        noteLabel: t('dlgApproveNote'),
        noteRequired: false,
        aiDraft: true,
        showAmount: true,
        confirmLabel: t('dlgApproveConfirm'),
        confirmClass: 'btn btn-success'
    },
    Rejected: {
        title: t('dlgRejectTitle'),
        help: t('dlgRejectHelp'),
        noteLabel: t('dlgRejectNote'),
        noteRequired: true,
        aiDraft: true,
        confirmLabel: t('dlgRejectConfirm'),
        confirmClass: 'btn btn-danger'
    },
    'More Information Required': {
        title: t('dlgInfoTitle'),
        help: t('dlgInfoHelp'),
        noteLabel: t('dlgInfoNote'),
        noteRequired: true,
        aiDraft: true,
        confirmLabel: t('dlgInfoConfirm'),
        confirmClass: 'btn btn-warning'
    }
};

const HISTORY_ICONS = {
    'Approved for Manager Review': ['utility:forward', 'tl-icon tl-navy'],
    'Final Approval': ['utility:check', 'tl-icon tl-green'],
    Rejected: ['utility:close', 'tl-icon tl-red'],
    'More Information Requested': ['utility:question_mark', 'tl-icon tl-amber'],
    'Owner Changed': ['utility:change_owner', 'tl-icon tl-navy']
};

const EDIT_FIELDS = [
    'Product_Name__c', 'Product_Type__c', 'Requested_Amount__c', 'Term_Months__c', 'Initial_Deposit__c',
    'Channel__c', 'Preferred_Language__c', 'Current_Step__c', 'Primary_Applicant__c', 'Lead__c', 'Loan_Purpose__c'
];

const dash = (v) => (v === null || v === undefined || v === '' ? '—' : v);

export default class OptimaApplicationRecord extends NavigationMixin(LightningElement) {
    @api recordId;

    app;
    loading = true;
    errorMessage;
    editOpen = false;
    selectedStatus;
    statusModal;
    targetStatus;
    statusNote = '';
    statusAmount;
    // AI-drafted comment for Submit for Manager Review and Final Approval.
    drafting = false;
    draftInfo = '';
    lastDraft = '';
    draftSeq = 0;
    docModal;
    reviewOpen = false;
    docReason = '';
    saving = false;
    editFields = EDIT_FIELDS;

    get L() {
        return L;
    }


    connectedCallback() {
        this.load();
    }

    // Slack buttons open the page with ?c__action=requestInfo|approve|reject|sendToManager.
    requestedAction;
    handledAction;

    @wire(CurrentPageReference)
    wiredPage(ref) {
        this.requestedAction = ref?.state?.c__action;
        this.runRequestedAction();
    }

    async load() {
        this.loading = !this.app;
        try {
            this.app = await getApplication({ recordId: this.recordId });
            this.errorMessage = undefined;
        } catch (e) {
            this.errorMessage = this.reduceError(e);
        } finally {
            this.loading = false;
        }
        this.runRequestedAction();
    }

    /** Opens the decision dialog asked for by a Slack button, once, if it still applies. */
    runRequestedAction() {
        const action = this.requestedAction;
        if (!action || !this.app) return;
        const key = this.recordId + ':' + action;
        if (this.handledAction === key) return;
        this.handledAction = key;
        const target = SLACK_ACTIONS[action];
        if (!target) return;
        const allowed = {
            'More Information Required': ['Submitted', 'Under Review', 'Pending Manager Approval'],
            'Pending Manager Approval': ['Submitted', 'Under Review'],
            Approved: ['Pending Manager Approval'],
            Rejected: ['Submitted', 'Under Review', 'Pending Manager Approval']
        }[target];
        if (allowed && allowed.includes(this.app.status)) {
            this.openStatus(target);
        } else {
            this.dispatchEvent(new ShowToastEvent({
                variant: 'info',
                title: t('slackNoLongerTitle', { name: this.app.name, status: valueLabel(this.app.status) }),
                message: t('slackNoLonger')
            }));
        }
    }

    // ---------- header ----------

    get initials() {
        const name = this.app?.applicantName;
        if (!name || name === '-') return 'AF';
        return name.split(' ').filter(Boolean).slice(0, 2).map((p) => p[0].toUpperCase()).join('');
    }

    get primaryApplicant() {
        const list = this.app.applicants || [];
        return list.find((a) => a.id === this.app.primaryApplicantId) || list[0];
    }

    get borrowerName() {
        return this.primaryApplicant?.name || this.app.applicantName || t('noApplicantLinked');
    }

    get borrowerContact() {
        const a = this.primaryApplicant;
        return a ? [a.email, a.mobile].filter(Boolean).join(' · ') : '';
    }

    get borrowerType() {
        const type = this.primaryApplicant?.applicantType;
        return type ? localValue(type) : t('primary');
    }

    get productText() {
        return dash(this.app.productName);
    }

    get termText() {
        return this.app.termMonths ? t('termMonths', { n: this.app.termMonths }) : t('termNotSet');
    }

    get statusLabel() {
        return valueLabel(this.app.status);
    }

    get statusBadgeClass() {
        const s = this.app.status;
        let tone = 'badge-info';
        if (s === 'Approved') tone = 'badge-success';
        else if (s === 'Rejected') tone = 'badge-danger';
        else if (s === 'More Information Required') tone = 'badge-warning';
        else if (APPLICANT_STAGES.includes(s)) tone = 'badge-neutral';
        return 'badge ' + tone;
    }

    // How long the application has been waiting on a reviewer.
    get waiting() {
        if (!this.app.submittedDate || !WAITING_STATUSES.includes(this.app.status)) return null;
        const days = Math.floor((Date.now() - new Date(this.app.submittedDate).getTime()) / 86400000);
        const label = days <= 0 ? t('submittedToday') : days === 1 ? t('waitingOneDay') : t('waitingDays', { n: days });
        return { label, cls: days >= WAITING_WARN_DAYS ? 'waiting waiting-late' : 'waiting' };
    }

    get banner() {
        const a = this.app;
        if (a.status === 'Rejected') {
            return { cls: 'note note-danger', icon: 'utility:error', title: t('bannerRejected'), text: a.rejectionReason || t('bannerNoReason') };
        }
        if (a.status === 'More Information Required') {
            return { cls: 'note note-warning', icon: 'utility:warning', title: t('bannerWaitingApplicant'), text: a.informationRequested || '' };
        }
        if (a.status === 'Approved') {
            return { cls: 'note note-success', icon: 'utility:success', title: t('bannerApproved'), text: t('bannerApprovedText') };
        }
        // The Loan Manager sees the Officer's decision without scrolling.
        if (a.status === 'Pending Manager Approval' && a.officer) {
            const when = a.officer.reviewedDate ? new Date(a.officer.reviewedDate).toLocaleDateString(DATE_LOCALE) : '';
            const comments = a.officer.comments ? '"' + a.officer.comments + '"' : t('noCommentsDot');
            return {
                cls: 'note note-info',
                icon: 'utility:forward',
                title: t('bannerOfficerApproved', { name: a.officer.reviewer || '', date: when }),
                text: comments
            };
        }
        return null;
    }

    // ---------- role-aware path ----------

    get closed() {
        return CLOSED.includes(this.app?.status);
    }

    get canAct() {
        return this.app.canOfficer || this.app.canManager;
    }

    stageAllowed(value) {
        if (APPLICANT_STAGES.includes(value)) return false;
        if (value === 'Pending Manager Approval') return this.app.canOfficer;
        if (value === 'Approved') return this.app.canManager;
        return this.canAct;
    }

    get currentIndex() {
        const s = this.app.status;
        if (s === 'More Information Required') return STEPS.indexOf('Under Review');
        if (s === 'Rejected') return STEPS.length - 1;
        return STEPS.indexOf(s);
    }

    get steps() {
        const status = this.app.status;
        const current = this.currentIndex;
        return STEPS.map((value, i) => {
            const isCurrent = i === current;
            const complete = i < current || (isCurrent && status === 'Approved');
            const allowed = this.stageAllowed(value);
            let label = STEP_LABELS[value] || valueLabel(value);
            let itemClass = 'ps-stage';
            if (isCurrent && status === 'Rejected') {
                label = valueLabel('Rejected');
                itemClass += ' ps-stage-lost';
            } else if (isCurrent && status === 'Approved') {
                itemClass += ' ps-stage-won';
            } else if (isCurrent && status === 'More Information Required') {
                label = t('stepMoreInfo');
                itemClass += ' ps-stage-warning';
            } else if (isCurrent) {
                itemClass += ' ps-stage-current';
            } else if (complete) {
                itemClass += ' ps-stage-complete';
            } else {
                itemClass += ' ps-stage-incomplete';
            }
            if (this.selectedStatus === value && !isCurrent) itemClass += ' ps-stage-selected';
            let title = t('stepSelect', { label: STEP_LABELS[value] || valueLabel(value) });
            if (isCurrent) title = t('stepCurrent', { status: valueLabel(status) });
            else if (APPLICANT_STAGES.includes(value)) title = t('stepApplicant');
            else if (!allowed) title = value === 'Approved' ? t('stepManagerDecision') : t('stepOfficerDecision');
            return {
                value,
                label,
                itemClass,
                complete: complete && !isCurrent,
                disabled: isCurrent || this.closed || this.saving || !allowed,
                ariaCurrent: isCurrent ? 'step' : null,
                title
            };
        });
    }

    get nextStatus() {
        const i = this.currentIndex;
        return i >= 0 && i < STEPS.length - 1 ? STEPS[i + 1] : null;
    }

    get pathTarget() {
        return this.selectedStatus || this.nextStatus;
    }

    get pathActionLabel() {
        if (this.closed) return t('pathClosed');
        if (this.selectedStatus) return t('pathMarkCurrent');
        return NEXT_LABELS[this.nextStatus] || t('pathMarkComplete');
    }

    get pathActionDisabled() {
        return this.closed || this.saving || !this.pathTarget || !this.stageAllowed(this.pathTarget);
    }

    get pathActionTitle() {
        const target = this.pathTarget;
        if (target && !this.stageAllowed(target)) {
            if (APPLICANT_STAGES.includes(target) || target === 'Submitted' && !this.canAct) return t('pathWaitingApplicant');
            return target === 'Approved' ? t('pathNeedsManager') : t('pathNeedsOfficer');
        }
        return '';
    }

    // Reject / request info are allowed for whoever owns the current review stage.
    get stageOwnerCanAct() {
        const s = this.app.status;
        if (s === 'Submitted' || s === 'Under Review') return this.app.canOfficer;
        if (s === 'Pending Manager Approval') return this.app.canManager;
        return false;
    }

    get menuDisabled() {
        return this.closed || this.saving || !this.stageOwnerCanAct;
    }

    get moreInfoDisabled() {
        return this.app.status === 'More Information Required';
    }

    get roleHint() {
        if (this.closed) return null;
        if (!this.canAct) return t('hintViewOnly');
        if (this.app.status === 'Pending Manager Approval' && !this.app.canManager) return t('hintWaitingManager');
        if ((this.app.status === 'Submitted' || this.app.status === 'Under Review') && !this.app.canOfficer) {
            return t('hintWaitingOfficer');
        }
        if (APPLICANT_STAGES.includes(this.app.status)) return t('hintApplicantCompleting');
        return null;
    }

    handleStageClick(event) {
        const value = event.currentTarget.dataset.status;
        const isCurrent = STEPS.indexOf(value) === this.currentIndex;
        this.selectedStatus = isCurrent || this.selectedStatus === value ? undefined : value;
    }

    handlePathAction() {
        if (this.pathTarget) this.openStatus(this.pathTarget);
    }

    handleMenu(event) {
        this.openStatus(event.detail.value);
    }

    openStatus(status) {
        this.targetStatus = status;
        this.statusNote = '';
        this.statusAmount = status === 'Approved' ? this.app.requestedAmount : undefined;
        const dialog = STATUS_DIALOG[status];
        if (dialog) {
            this.statusModal = { ...dialog };
            this.lastDraft = '';
            this.draftInfo = '';
            if (dialog.aiDraft) this.loadDraft();
        } else {
            this.applyStatus();
        }
    }

    /** Fills the comment with a draft, unless the reviewer has already typed their own text. */
    async loadDraft() {
        const seq = ++this.draftSeq;
        this.drafting = true;
        try {
            const result = await draftComment({
                applicationId: this.recordId,
                status: this.targetStatus,
                approvedAmount: this.statusAmount === '' || this.statusAmount === undefined ? null : Number(this.statusAmount)
            });
            if (seq !== this.draftSeq || !this.statusModal) return;
            const untouched = !this.statusNote || this.statusNote === this.lastDraft;
            if (untouched && result && result.text) {
                this.statusNote = result.text;
                this.lastDraft = result.text;
            }
            const toApplicant = this.targetStatus === 'More Information Required';
            this.draftInfo = toApplicant && !(result && result.text)
                ? t('draftNothingOutstanding')
                : result && result.aiGenerated
                ? (toApplicant ? t('draftAiApplicant') : t('draftAiInternal'))
                : (toApplicant ? t('draftBuiltApplicant') : t('draftBuiltInternal'));
        } catch (e) {
            if (seq === this.draftSeq) this.draftInfo = t('draftUnavailable');
        } finally {
            if (seq === this.draftSeq) this.drafting = false;
        }
    }

    regenerateDraft() {
        // Regenerate replaces the text only while it is still the last draft.
        if (this.statusNote && this.statusNote !== this.lastDraft) {
            this.statusNote = '';
        }
        this.loadDraft();
    }

    handleNote(event) {
        this.statusNote = event.target.value;
    }

    handleAmount(event) {
        this.statusAmount = event.target.value;
    }

    closeStatus() {
        this.statusModal = undefined;
    }

    confirmStatus() {
        const inputs = [...this.template.querySelectorAll('.modal-body lightning-textarea, .modal-body lightning-input')];
        if (inputs.reduce((ok, input) => input.reportValidity() && ok, true)) this.applyStatus();
    }

    async applyStatus() {
        this.saving = true;
        try {
            const result = await changeStatus({
                recordId: this.recordId,
                newStatus: this.targetStatus,
                note: this.statusNote,
                amount: this.statusAmount === '' || this.statusAmount === undefined ? null : Number(this.statusAmount)
            });
            this.toast(result.success ? 'success' : 'error', result.success ? t('toastStatusUpdated') : t('toastStatusNotChanged'), result.message);
            if (result.success) {
                this.statusModal = undefined;
                this.selectedStatus = undefined;
                await this.afterChange();
            }
        } catch (e) {
            this.toast('error', t('toastStatusNotChanged'), this.reduceError(e));
        } finally {
            this.saving = false;
        }
    }

    // ---------- review readiness ----------

    get requiredDocs() {
        return (this.app.documents || []).filter((d) => d.required);
    }

    get readinessItems() {
        const req = this.requiredDocs;
        const uploaded = req.filter((d) => d.status === 'Uploaded' || d.status === 'Verified').length;
        const verified = req.filter((d) => d.status === 'Verified').length;
        const rejected = req.filter((d) => d.status === 'Rejected').length;
        const items = [
            { key: 'uploaded', label: t('readyUploaded'), value: uploaded + ' / ' + req.length, ok: req.length > 0 && uploaded === req.length },
            {
                key: 'verified',
                label: t('readyVerified'),
                value: rejected ? verified + ' / ' + req.length + ' · ' + t('readyRejected', { n: rejected }) : verified + ' / ' + req.length,
                ok: req.length > 0 && verified === req.length,
                bad: rejected > 0
            },
            { key: 'email', label: t('readyEmail'), value: this.app.emailVerified ? t('yes') : t('no'), ok: this.app.emailVerified },
            {
                key: 'consent',
                label: t('readyConsent'),
                value: this.app.privacyConsent && this.app.declarationAccepted ? t('given') : t('missing'),
                ok: this.app.privacyConsent && this.app.declarationAccepted
            },
            { key: 'profile', label: t('readyProfile'), value: this.app.borrowerProfileComplete ? t('yes') : t('no'), ok: this.app.borrowerProfileComplete }
        ];
        return items.map((item) => {
            let icon = 'utility:warning';
            let iconClass = 'check-icon tile-amber';
            if (item.ok) {
                icon = 'utility:check';
                iconClass = 'check-icon tile-green';
            } else if (item.bad) {
                icon = 'utility:close';
                iconClass = 'check-icon tile-red';
            }
            return { ...item, icon, iconClass };
        });
    }

    get readinessSummary() {
        const open = this.readinessItems.filter((i) => !i.ok).length;
        return open === 0
            ? { label: t('readyForDecision'), cls: 'doc-chip chip-green' }
            : { label: open === 1 ? t('oneItemToCheck') : t('itemsToCheck', { n: open }), cls: 'doc-chip chip-amber' };
    }

    // ---------- borrower snapshot ----------

    get hasIncome() {
        return this.app.borrowerIncome !== null && this.app.borrowerIncome !== undefined;
    }

    get hasApprovedAmount() {
        return this.app.approvedAmount !== null && this.app.approvedAmount !== undefined;
    }

    get approvedHint() {
        return this.hasApprovedAmount ? t('finalApproval') : t('notDecided');
    }

    // ---------- credit grade ----------

    get hasCreditGrade() {
        return !!this.app.creditGrade;
    }

    get creditGradeBadge() {
        return t('gradeBadge', { grade: this.app.creditGrade });
    }

    get creditOutcomeLabel() {
        return localValue(this.app.creditOutcome);
    }

    get creditGradeBadgeClass() {
        return 'badge badge-' + (GRADE_TONES[this.app.creditGrade] || 'neutral');
    }

    get creditCategoryValue() {
        return dash(this.app.creditCategory);
    }

    get creditCategoryTextClass() {
        return 'grade grade-' + (CATEGORY_TONES[this.app.creditCategory] || 'neutral');
    }

    get creditGradeHint() {
        if (!this.hasCreditGrade) return t('gradeNotFetched');
        const capacity = this.app.repaymentCapacity;
        return t('gradeBadge', { grade: this.app.creditGrade })
            + (capacity !== null && capacity !== undefined ? t('gradeCapacity', { n: capacity }) : '');
    }

    get creditGradeTitle() {
        if (!this.hasCreditGrade) return '';
        const when = this.app.creditFetchedDate ? new Date(this.app.creditFetchedDate).toLocaleString(DATE_LOCALE) : '';
        return t('gradeFetched') + (this.app.creditFetchedBy ? t('gradeFetchedBy', { name: this.app.creditFetchedBy }) : '')
            + (when ? t('gradeFetchedOn', { when }) : '');
    }

    get fetchGradeDisabled() {
        return this.saving || this.app.status !== CREDIT_GRADE_STATUS;
    }

    get fetchGradeTitle() {
        return this.app.status === CREDIT_GRADE_STATUS
            ? t('fetchGradeTitle')
            : t('fetchGradeOnlyWhen', { status: valueLabel(CREDIT_GRADE_STATUS) });
    }

    get fetchGradeLabel() {
        return this.hasCreditGrade ? t('refetchGrade') : t('fetchGrade');
    }

    async handleFetchCreditGrade() {
        this.saving = true;
        try {
            const result = await fetchCreditGrade({ recordId: this.recordId });
            this.toast(result.success ? 'success' : 'error', result.success ? t('toastGradeFetched') : t('toastGradeNotFetched'), result.message);
            if (result.success) await this.afterChange();
        } catch (e) {
            this.toast('error', t('toastGradeNotFetched'), this.reduceError(e));
        } finally {
            this.saving = false;
        }
    }

    get employmentText() {
        return dash(valueLabel(this.app.borrowerEmploymentType));
    }

    get employerText() {
        return dash(this.app.borrowerEmployer || this.app.borrowerOccupation);
    }

    get yearsText() {
        return dash(this.app.borrowerYearsInBusiness);
    }

    get coApplicantText() {
        const count = Math.max(0, (this.app.applicants || []).length - 1);
        return count === 0 ? t('none') : String(count);
    }

    // ---------- documents ----------

    get hasDocuments() {
        return this.app.documents && this.app.documents.length > 0;
    }

    get docProgressText() {
        const req = this.requiredDocs;
        const verified = req.filter((d) => d.status === 'Verified').length;
        return t('docsVerified', { verified, total: req.length });
    }

    get verifiedPercent() {
        const req = this.requiredDocs;
        if (!req.length) return 0;
        return Math.round((req.filter((d) => d.status === 'Verified').length / req.length) * 100);
    }

    get barStyle() {
        return 'width:' + this.verifiedPercent + '%';
    }

    get canReviewDocs() {
        return this.canAct && !this.closed;
    }

    get documentItems() {
        return (this.app.documents || []).map((d) => {
            const status = d.status || 'Pending';
            let icon = 'utility:clock';
            let iconClass = 'doc-icon-tile tile-grey';
            let chipClass = 'doc-chip chip-grey';
            if (status === 'Uploaded') {
                icon = 'utility:upload';
                iconClass = 'doc-icon-tile tile-sky';
                chipClass = 'doc-chip chip-info';
            } else if (status === 'Verified') {
                icon = 'utility:success';
                iconClass = 'doc-icon-tile tile-green';
                chipClass = 'doc-chip chip-green';
            } else if (status === 'Rejected') {
                icon = 'utility:error';
                iconClass = 'doc-icon-tile tile-red';
                chipClass = 'doc-chip chip-red';
            } else if (d.required) {
                icon = 'utility:warning';
                iconClass = 'doc-icon-tile tile-amber';
                chipClass = 'doc-chip chip-amber';
            }
            const statusText = docStatusLabel(status);
            let detail = statusText;
            if (d.fileName) detail = statusText + ' · ' + d.fileName;
            if (status === 'Rejected' && d.reviewerComments) detail = statusText + ' · ' + d.reviewerComments;
            const hasFile = !!d.contentDocumentId;
            const canVerify = this.canReviewDocs && hasFile && status !== 'Verified';
            const canReject = this.canReviewDocs && hasFile && status !== 'Rejected';
            return {
                ...d,
                status,
                statusLabel: statusText,
                icon,
                iconClass,
                chipClass,
                detail,
                optional: !d.required,
                canVerify,
                canReject,
                showChip: !canVerify && !canReject
            };
        });
    }

    get canOpenReview() {
        return this.canReviewDocs && (this.app.documents || []).some((d) => d.contentDocumentId);
    }

    openReview() {
        this.reviewOpen = true;
    }

    closeReview() {
        this.reviewOpen = false;
    }

    async handleReviewSaved() {
        this.reviewOpen = false;
        await this.afterChange();
    }

    previewFile(event) {
        this[NavigationMixin.Navigate]({
            type: 'standard__namedPage',
            attributes: { pageName: 'filePreview' },
            state: { selectedRecordId: event.currentTarget.dataset.id }
        });
    }

    async verifyDocument(event) {
        await this.applyDocumentDecision(event.currentTarget.dataset.id, 'Verified', null);
    }

    openRejectDocument(event) {
        this.docReason = '';
        this.docModal = { id: event.currentTarget.dataset.id, name: event.currentTarget.dataset.name };
    }

    handleDocReason(event) {
        this.docReason = event.target.value;
    }

    closeDocModal() {
        this.docModal = undefined;
    }

    async confirmRejectDocument() {
        const input = this.template.querySelector('.modal-body lightning-textarea');
        if (input && !input.reportValidity()) return;
        const ok = await this.applyDocumentDecision(this.docModal.id, 'Rejected', this.docReason);
        if (ok) this.docModal = undefined;
    }

    async applyDocumentDecision(documentId, decision, comment) {
        this.saving = true;
        try {
            const result = await reviewDocument({ documentId, decision, comment });
            this.toast(result.success ? 'success' : 'error', result.success ? t('toastDocUpdated') : t('toastDocNotUpdated'), result.message);
            if (result.success) await this.afterChange();
            return result.success;
        } catch (e) {
            this.toast('error', t('toastDocNotUpdated'), this.reduceError(e));
            return false;
        } finally {
            this.saving = false;
        }
    }

    // ---------- review + applicants ----------

    get hasHistory() {
        return this.app.history && this.app.history.length > 0;
    }

    get historyItems() {
        return (this.app.history || []).map((h) => {
            const [icon, iconClass] = HISTORY_ICONS[h.action] || ['utility:record', 'tl-icon tl-navy'];
            return { ...h, actionLabel: valueLabel(h.action), icon, iconClass };
        });
    }

    get officerComments() {
        return this.app.officer?.comments || t('noComments');
    }

    get managerComments() {
        return this.app.manager?.comments || t('noComments');
    }

    get hasApplicants() {
        return this.app.applicants && this.app.applicants.length > 0;
    }

    get applicantCount() {
        return this.hasApplicants ? String(this.app.applicants.length) : '';
    }

    get applicantItems() {
        return (this.app.applicants || []).map((a) => ({
            ...a,
            initials: (a.name || '?').split(' ').filter(Boolean).slice(0, 2).map((p) => p[0].toUpperCase()).join(''),
            typeLabel: a.applicantType ? localValue(a.applicantType) : t('applicant'),
            contact: [a.email, a.mobile].filter(Boolean).join(' · ')
        }));
    }

    // Opens the applicant record in a new browser tab.
    // ---------- opportunity ----------

    get opportunityChip() {
        return 'badge ' + (this.app.opportunityWon ? 'badge-success' : this.app.opportunityClosed ? 'badge-danger' : 'badge-info');
    }

    get opportunityStageLabel() {
        return localValue(this.app.opportunityStage);
    }

    get opportunityDetail() {
        const amount = this.app.opportunityAmount;
        return [
            amount == null ? null : new Intl.NumberFormat(intlLocale('en-US'), { style: 'currency', currency: 'USD', maximumFractionDigits: 0 }).format(amount),
            this.app.opportunityClosed ? (this.app.opportunityWon ? t('oppWon') : t('oppLost')) : t('oppOpen')
        ].filter(Boolean).join(' · ');
    }

    openRecord(event) {
        const { id, object } = event.currentTarget.dataset;
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: id, objectApiName: object, actionName: 'view' }
        });
    }

    openApplicant(event) {
        this[NavigationMixin.GenerateUrl]({
            type: 'standard__recordPage',
            attributes: { recordId: event.currentTarget.dataset.id, objectApiName: 'Applicant', actionName: 'view' }
        }).then((url) => window.open(url, '_blank'));
    }

    // ---------- edit ----------

    // An approved application is read-only.
    get docModalTitle() {
        return t('rejectDocTitle', { name: this.docModal?.name || '' });
    }

    get editTitle() {
        return t('editTitle', { name: this.app?.name || '' });
    }

    get canEdit() {
        return this.app?.status !== 'Approved';
    }

    get showEditModal() {
        return this.editOpen && this.canEdit;
    }

    openEdit() {
        if (this.canEdit) this.editOpen = true;
    }

    closeEdit() {
        this.editOpen = false;
    }

    // ---------- change owner ----------

    get canChangeOwner() {
        return this.canAct && !this.closed;
    }

    get ownerLabel() {
        return this.app.ownerName || '—';
    }

    /** Change owner pop-up (page-level LightningModal, so it always fits the screen). */
    async openOwner() {
        const result = await OptimaOwnerModal.open({
            size: 'small',
            label: t('changeOwnerOf', { name: this.app.name }),
            recordId: this.recordId,
            applicationName: this.app.name,
            currentOwnerId: this.app.ownerId
        });
        if (result?.saved) {
            this.toast('success', t('toastOwnerChanged'), result.message);
            await this.afterChange();
        }
    }

    async handleEditSuccess() {
        this.editOpen = false;
        this.toast('success', t('toastSaved'), t('toastWasUpdated', { name: this.app.name }));
        await this.afterChange();
    }

    handleRefresh() {
        this.afterChange();
    }

    async afterChange() {
        await this.load();
        try {
            await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
        } catch (e) {
            // The standard tabs refresh on their next load.
        }
    }

    // ---------- helpers ----------

    toast(variant, title, message) {
        this.dispatchEvent(new ShowToastEvent({ variant, title, message }));
    }

    reduceError(e) {
        if (e?.body?.message) return e.body.message;
        if (Array.isArray(e?.body)) return e.body.map((b) => b.message).join(', ');
        return e?.message || t('somethingWrong');
    }
}