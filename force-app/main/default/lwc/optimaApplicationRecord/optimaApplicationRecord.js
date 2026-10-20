import { LightningElement, api, wire } from 'lwc';
import { NavigationMixin, CurrentPageReference } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import getApplication from '@salesforce/apex/OptimaApplicationRecordController.getApplication';
import changeStatus from '@salesforce/apex/OptimaApplicationRecordController.changeStatus';
import reviewDocument from '@salesforce/apex/OptimaApplicationRecordController.reviewDocument';

// Path stages in order. The last stage shows Approved or Rejected once the application is closed.
const STEPS = ['Registered', 'In Progress', 'Submitted', 'Under Review', 'Pending Manager Approval', 'Approved'];
const LABELS = { 'Pending Manager Approval': 'Manager Approval' };
const CLOSED = ['Approved', 'Rejected'];
// Stages the applicant drives from the website; reviewers don't set them.
const APPLICANT_STAGES = ['Registered', 'In Progress'];
const WAITING_STATUSES = ['Submitted', 'Under Review', 'Pending Manager Approval'];
const WAITING_WARN_DAYS = 3;

// The path button says what will actually happen next.
const NEXT_LABELS = {
    Submitted: 'Mark as Submitted',
    'Under Review': 'Start Review',
    'Pending Manager Approval': 'Approve for Manager Review',
    Approved: 'Approve Loan'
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
        title: 'Approve for Manager Review',
        help: 'Loan Officer decision. The Loan Manager is notified in Slack.',
        noteLabel: 'Loan Officer comments',
        noteRequired: false,
        confirmLabel: 'Approve for Review',
        confirmClass: 'btn btn-primary'
    },
    Approved: {
        title: 'Final Approval',
        help: 'Records the approved amount and converts the Lead to a customer Account. No funds are transferred.',
        noteLabel: 'Loan Manager comments',
        noteRequired: false,
        showAmount: true,
        confirmLabel: 'Approve Loan',
        confirmClass: 'btn btn-success'
    },
    Rejected: {
        title: 'Reject Application',
        help: 'Closes the application and disqualifies the Lead.',
        noteLabel: 'Rejection reason',
        noteRequired: true,
        confirmLabel: 'Reject',
        confirmClass: 'btn btn-danger'
    },
    'More Information Required': {
        title: 'Request More Information',
        help: 'The application stays open while the applicant updates it.',
        noteLabel: 'Documents or corrections needed',
        noteRequired: true,
        confirmLabel: 'Send Request',
        confirmClass: 'btn btn-warning'
    }
};

const HISTORY_ICONS = {
    'Approved for Manager Review': ['utility:forward', 'tl-icon tl-navy'],
    'Final Approval': ['utility:check', 'tl-icon tl-green'],
    Rejected: ['utility:close', 'tl-icon tl-red'],
    'More Information Requested': ['utility:question_mark', 'tl-icon tl-amber']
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
    docModal;
    reviewOpen = false;
    docReason = '';
    saving = false;
    editFields = EDIT_FIELDS;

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
                title: this.app.name + ' is ' + this.app.status,
                message: 'That action from Slack no longer applies, so nothing was opened.'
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
        return this.primaryApplicant?.name || this.app.applicantName || 'No applicant linked';
    }

    get borrowerContact() {
        const a = this.primaryApplicant;
        return a ? [a.email, a.mobile].filter(Boolean).join(' · ') : '';
    }

    get borrowerType() {
        return this.primaryApplicant?.applicantType || 'Primary';
    }

    get productText() {
        return dash(this.app.productName);
    }

    get termText() {
        return this.app.termMonths ? this.app.termMonths + ' months' : 'Term not set';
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
        const label = days <= 0 ? 'Submitted today' : 'Waiting ' + days + (days === 1 ? ' day' : ' days');
        return { label, cls: days >= WAITING_WARN_DAYS ? 'waiting waiting-late' : 'waiting' };
    }

    get banner() {
        const a = this.app;
        if (a.status === 'Rejected') {
            return { cls: 'note note-danger', icon: 'utility:error', title: 'Rejected.', text: a.rejectionReason || 'No reason recorded.' };
        }
        if (a.status === 'More Information Required') {
            return { cls: 'note note-warning', icon: 'utility:warning', title: 'Waiting for the applicant.', text: a.informationRequested || '' };
        }
        if (a.status === 'Approved') {
            return { cls: 'note note-success', icon: 'utility:success', title: 'Approved.', text: 'Recording the amount does not transfer funds.' };
        }
        // The Loan Manager sees the Officer's decision without scrolling.
        if (a.status === 'Pending Manager Approval' && a.officer) {
            const when = a.officer.reviewedDate ? new Date(a.officer.reviewedDate).toLocaleDateString() : '';
            const comments = a.officer.comments ? '"' + a.officer.comments + '"' : 'No comments.';
            return {
                cls: 'note note-info',
                icon: 'utility:forward',
                title: 'Loan Officer ' + (a.officer.reviewer || '') + ' approved on ' + when + ':',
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
            let label = LABELS[value] || value;
            let itemClass = 'ps-stage';
            if (isCurrent && status === 'Rejected') {
                label = 'Rejected';
                itemClass += ' ps-stage-lost';
            } else if (isCurrent && status === 'Approved') {
                itemClass += ' ps-stage-won';
            } else if (isCurrent && status === 'More Information Required') {
                label = 'More Info Required';
                itemClass += ' ps-stage-warning';
            } else if (isCurrent) {
                itemClass += ' ps-stage-current';
            } else if (complete) {
                itemClass += ' ps-stage-complete';
            } else {
                itemClass += ' ps-stage-incomplete';
            }
            if (this.selectedStatus === value && !isCurrent) itemClass += ' ps-stage-selected';
            let title = 'Select ' + (LABELS[value] || value);
            if (isCurrent) title = 'Current status: ' + status;
            else if (APPLICANT_STAGES.includes(value)) title = 'Set by the applicant on the website';
            else if (!allowed) title = value === 'Approved' ? 'Loan Manager decision' : 'Loan Officer decision';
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
        if (this.closed) return 'Closed';
        if (this.selectedStatus) return 'Mark as Current Status';
        return NEXT_LABELS[this.nextStatus] || 'Mark Status as Complete';
    }

    get pathActionDisabled() {
        return this.closed || this.saving || !this.pathTarget || !this.stageAllowed(this.pathTarget);
    }

    get pathActionTitle() {
        const target = this.pathTarget;
        if (target && !this.stageAllowed(target)) {
            if (APPLICANT_STAGES.includes(target) || target === 'Submitted' && !this.canAct) return 'Waiting for the applicant';
            return target === 'Approved' ? 'Needs a Loan Manager' : 'Needs a Loan Officer';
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
        if (!this.canAct) return 'View only. Status changes need the Loan Officer or Loan Manager permission.';
        if (this.app.status === 'Pending Manager Approval' && !this.app.canManager) return 'Waiting for a Loan Manager decision.';
        if ((this.app.status === 'Submitted' || this.app.status === 'Under Review') && !this.app.canOfficer) {
            return 'Waiting for a Loan Officer decision.';
        }
        if (APPLICANT_STAGES.includes(this.app.status)) return 'The applicant is still completing this application.';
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
        } else {
            this.applyStatus();
        }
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
            this.toast(result.success ? 'success' : 'error', result.success ? 'Status updated' : 'Status not changed', result.message);
            if (result.success) {
                this.statusModal = undefined;
                this.selectedStatus = undefined;
                await this.afterChange();
            }
        } catch (e) {
            this.toast('error', 'Status not changed', this.reduceError(e));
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
            { key: 'uploaded', label: 'Required Documents Uploaded', value: uploaded + ' / ' + req.length, ok: req.length > 0 && uploaded === req.length },
            {
                key: 'verified',
                label: 'Documents Verified',
                value: rejected ? verified + ' / ' + req.length + ' · ' + rejected + ' rejected' : verified + ' / ' + req.length,
                ok: req.length > 0 && verified === req.length,
                bad: rejected > 0
            },
            { key: 'email', label: 'Email Verified', value: this.app.emailVerified ? 'Yes' : 'No', ok: this.app.emailVerified },
            {
                key: 'consent',
                label: 'Privacy Consent & Declaration',
                value: this.app.privacyConsent && this.app.declarationAccepted ? 'Given' : 'Missing',
                ok: this.app.privacyConsent && this.app.declarationAccepted
            },
            { key: 'profile', label: 'Applicant Profile Complete', value: this.app.borrowerProfileComplete ? 'Yes' : 'No', ok: this.app.borrowerProfileComplete }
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
            ? { label: 'Ready for Decision', cls: 'doc-chip chip-green' }
            : { label: open + (open === 1 ? ' Item to Check' : ' Items to Check'), cls: 'doc-chip chip-amber' };
    }

    // ---------- borrower snapshot ----------

    get hasIncome() {
        return this.app.borrowerIncome !== null && this.app.borrowerIncome !== undefined;
    }

    get hasApprovedAmount() {
        return this.app.approvedAmount !== null && this.app.approvedAmount !== undefined;
    }

    get approvedHint() {
        return this.hasApprovedAmount ? 'Final approval' : 'Not decided';
    }

    get employmentText() {
        return dash(this.app.borrowerEmploymentType);
    }

    get employerText() {
        return dash(this.app.borrowerEmployer || this.app.borrowerOccupation);
    }

    get yearsText() {
        return dash(this.app.borrowerYearsInBusiness);
    }

    get coApplicantText() {
        const count = Math.max(0, (this.app.applicants || []).length - 1);
        return count === 0 ? 'None' : String(count);
    }

    // ---------- documents ----------

    get hasDocuments() {
        return this.app.documents && this.app.documents.length > 0;
    }

    get docProgressText() {
        const req = this.requiredDocs;
        const verified = req.filter((d) => d.status === 'Verified').length;
        return verified + ' / ' + req.length + ' verified';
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
            let detail = status;
            if (d.fileName) detail = status + ' · ' + d.fileName;
            if (status === 'Rejected' && d.reviewerComments) detail = 'Rejected · ' + d.reviewerComments;
            const hasFile = !!d.contentDocumentId;
            const canVerify = this.canReviewDocs && hasFile && status !== 'Verified';
            const canReject = this.canReviewDocs && hasFile && status !== 'Rejected';
            return {
                ...d,
                status,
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
            this.toast(result.success ? 'success' : 'error', result.success ? 'Document updated' : 'Document not updated', result.message);
            if (result.success) await this.afterChange();
            return result.success;
        } catch (e) {
            this.toast('error', 'Document not updated', this.reduceError(e));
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
            return { ...h, icon, iconClass };
        });
    }

    get officerComments() {
        return this.app.officer?.comments || 'No comments';
    }

    get managerComments() {
        return this.app.manager?.comments || 'No comments';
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
            typeLabel: a.applicantType || 'Applicant',
            contact: [a.email, a.mobile].filter(Boolean).join(' · ')
        }));
    }

    // Opens the applicant record in a new browser tab.
    openApplicant(event) {
        this[NavigationMixin.GenerateUrl]({
            type: 'standard__recordPage',
            attributes: { recordId: event.currentTarget.dataset.id, objectApiName: 'Applicant', actionName: 'view' }
        }).then((url) => window.open(url, '_blank'));
    }

    // ---------- edit ----------

    openEdit() {
        this.editOpen = true;
    }

    closeEdit() {
        this.editOpen = false;
    }

    async handleEditSuccess() {
        this.editOpen = false;
        this.toast('success', 'Saved', this.app.name + ' was updated.');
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
        return e?.message || 'Something went wrong.';
    }
}