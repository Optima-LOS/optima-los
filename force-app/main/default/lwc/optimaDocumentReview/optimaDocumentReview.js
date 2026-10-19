import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getApplicant from '@salesforce/apex/OptimaApplicantRecordController.getApplicant';
import revealIdentity from '@salesforce/apex/OptimaApplicantRecordController.revealIdentity';
import reviewDocument from '@salesforce/apex/OptimaApplicationRecordController.reviewDocument';
import changeStatus from '@salesforce/apex/OptimaApplicationRecordController.changeStatus';

const IMAGE_TYPES = ['JPG', 'JPEG', 'PNG', 'GIF', 'BMP', 'WEBP'];
const dash = (v) => (v === null || v === undefined || v === '' ? '—' : v);

// What an unticked check means when a document is rejected.
const MISMATCH = {
    name: 'Name does not match',
    dob: 'Date of birth does not match',
    idnum: 'ID number does not match',
    income: 'Income does not match',
    address: 'Address does not match',
    business: 'Business name does not match',
    clear: 'Not clear, incomplete or expired'
};

// Problems not covered by the checks.
const OTHER_PROBLEMS = [
    { key: 'wrong', label: 'Wrong Document Uploaded' },
    { key: 'blurry', label: 'Blurry, Cropped or Unreadable' },
    { key: 'other', label: 'Other' }
];

const SHEETS = {
    info: {
        title: 'Request More Information',
        help: 'Saves your document decisions, sets the application to More Information Required and sends this message to the applicant.',
        label: 'Message to the Applicant',
        confirmLabel: 'Save and Request Information',
        confirmClass: 'btn btn-warning',
        status: 'More Information Required'
    },
    reject: {
        title: 'Reject Application',
        help: 'Saves your document decisions and closes the application. This cannot be undone.',
        label: 'Reason for Rejecting the Application',
        confirmLabel: 'Save and Reject Application',
        confirmClass: 'btn btn-danger',
        status: 'Rejected'
    }
};

/**
 * Verification workspace: view each uploaded document at full size, compare it with the applicant,
 * verify or reject it, then save; the stage owner can also request more information or reject the application.
 * Salesforce enforces the same rules (role, file present, reason required, closed lock).
 */
export default class OptimaDocumentReview extends LightningElement {
    @api app;
    @api recordId;
    // True when the current user owns the current review stage (may request info or reject).
    @api canDecide = false;

    applicant;
    applicantError;
    identity;
    // docId -> { checks: { key: bool }, decision: 'Verified' | 'Rejected' | undefined, problems: [], other }
    state = {};
    failedPreviews = {};
    selectedId;
    zoom = 'fit';
    rotation = 0;
    imageWidth;
    sheetKey;
    sheetText = '';
    saving = false;

    connectedCallback() {
        const docs = this.app?.documents || [];
        const first = docs.find((d) => d.contentDocumentId) || docs[0];
        this.selectedId = first ? first.id : undefined;
        if (this.app?.primaryApplicantId) {
            getApplicant({ recordId: this.app.primaryApplicantId })
                .then((result) => {
                    this.applicant = result;
                })
                .catch((e) => {
                    this.applicantError = e?.body?.message || 'Applicant details are not available.';
                });
        } else {
            this.applicantError = 'No primary applicant is linked to this application.';
        }
    }

    // ---------- applicant panel ----------

    get applicantName() {
        return this.applicant?.name || this.app?.applicantName || 'Applicant';
    }

    get applicantType() {
        return (this.applicant?.applicantType || 'Primary') + ' applicant';
    }

    get initials() {
        return this.applicantName.split(' ').filter(Boolean).slice(0, 2).map((p) => p[0].toUpperCase()).join('');
    }

    get field() {
        const a = this.applicant || {};
        return {
            nationality: dash(a.nationality),
            employmentType: dash(a.employmentType),
            employer: dash(a.employer || a.occupation),
            email: dash(a.email),
            mobile: dash(a.mobile)
        };
    }

    money(value) {
        if (value === null || value === undefined) return '—';
        return new Intl.NumberFormat(undefined, { style: 'currency', currency: this.app?.currencyCode || 'USD' }).format(value);
    }

    get dobText() {
        const a = this.applicant;
        if (!a?.dateOfBirth) return '—';
        const date = new Date(a.dateOfBirth + 'T00:00:00').toLocaleDateString(undefined, { year: 'numeric', month: 'short', day: 'numeric' });
        return a.age !== null && a.age !== undefined ? date + ' · ' + a.age + ' years' : date;
    }

    get addressText() {
        const a = this.applicant || {};
        return dash([a.addressLine, a.municipality, a.department].filter(Boolean).join(', '));
    }

    get incomeText() {
        return this.money(this.applicant?.monthlyIncome);
    }

    get requestedText() {
        const term = this.app?.termMonths ? ' · ' + this.app.termMonths + ' months' : '';
        return this.money(this.app?.requestedAmount) + term;
    }

    get duiText() {
        return dash(this.identity ? this.identity.dui : this.applicant?.duiMasked);
    }

    get nitText() {
        return dash(this.identity ? this.identity.nit : this.applicant?.nitMasked);
    }

    get canReveal() {
        return !!(this.applicant?.duiMasked || this.applicant?.nitMasked);
    }

    get revealLabel() {
        return this.identity ? 'Hide' : 'Show';
    }

    async toggleReveal() {
        if (this.identity) {
            this.identity = undefined;
            return;
        }
        try {
            this.identity = await revealIdentity({ recordId: this.app.primaryApplicantId });
        } catch (e) {
            this.toast('error', 'Not available', e?.body?.message || 'You do not have access to identity numbers.');
        }
    }

    // ---------- checks per document type ----------

    // Checks come from the product document's verification rules; keyword defaults cover documents without rules.
    checksFor(doc) {
        if (doc?.checks?.length) {
            return doc.checks.map((c) => ({
                key: c.key,
                label: c.label,
                expected: c.expected || '',
                mismatchReason: c.mismatchReason,
                required: c.required !== false
            }));
        }
        return this.defaultChecks(doc?.name).map((c) => ({ ...c, required: true }));
    }

    defaultChecks(name) {
        const n = (name || '').toLowerCase();
        const a = this.applicant || {};
        const nameCheck = { key: 'name', label: 'Name Matches', expected: this.applicantName };
        const clear = { key: 'clear', label: 'Clear, Complete and Not Expired', expected: '' };
        if (/\bid\b|dui|identity|passport/.test(n)) {
            return [
                nameCheck,
                { key: 'dob', label: 'Date of Birth Matches', expected: this.dobText },
                { key: 'idnum', label: 'ID Number Matches', expected: this.duiText },
                clear
            ];
        }
        if (/income|salary|pay/.test(n)) {
            return [nameCheck, { key: 'income', label: 'Income Matches', expected: this.incomeText }, clear];
        }
        if (/address|utility/.test(n)) {
            return [nameCheck, { key: 'address', label: 'Address Matches', expected: this.addressText }, clear];
        }
        if (/business|company|trade/.test(n)) {
            return [{ key: 'business', label: 'Business Name Matches', expected: dash(a.employer) }, clear];
        }
        return [nameCheck, clear];
    }

    // Reason = every unticked check (shown red) + other problems + free text.
    reasonText(doc, s) {
        if (!s) return '';
        const parts = this.checksFor(doc)
            .filter((c) => !(s.checks || {})[c.key])
            .map((c) => c.mismatchReason || MISMATCH[c.key] || c.label + ' fails');
        OTHER_PROBLEMS.forEach((p) => {
            if (p.key !== 'other' && (s.problems || []).includes(p.key)) parts.push(p.label);
        });
        if ((s.problems || []).includes('other') && (s.other || '').trim()) parts.push(s.other.trim());
        return parts.join('; ');
    }

    reasonFor(docId, s) {
        const doc = (this.app?.documents || []).find((x) => x.id === docId);
        const otherMissing = (s.problems || []).includes('other') && !(s.other || '').trim();
        return otherMissing ? '' : this.reasonText(doc, s);
    }

    // ---------- documents view model ----------

    stateOf(docId) {
        return this.state[docId] || { checks: {}, decision: undefined, problems: [], other: '' };
    }

    get docs() {
        return (this.app?.documents || []).map((d) => {
            const s = this.stateOf(d.id);
            const hasFile = !!d.contentDocumentId;
            const decision = s.decision;
            const rejecting = decision === 'Rejected';
            const checks = this.checksFor(d).map((c) => {
                const checked = !!s.checks[c.key];
                const bad = rejecting && !checked;
                return { ...c, checked, bad, cls: 'dv-check' + (bad ? ' dv-check-bad' : checked ? ' dv-check-ok' : '') };
            });
            const allChecked = checks.every((c) => c.checked || !c.required);
            const effective = decision || d.status || 'Pending';
            const fileType = (d.fileType || '').toUpperCase();
            const isImage = hasFile && IMAGE_TYPES.includes(fileType) && !!d.latestVersionId;
            const isPdf = hasFile && fileType === 'PDF' && !!d.latestVersionId;

            let statusClass = 'dv-status dv-status-grey';
            let tabIcon = hasFile ? 'utility:file' : 'utility:clock';
            let tabTone = 'dv-tab-grey';
            if (effective === 'Verified') {
                statusClass = 'dv-status dv-status-green';
                tabIcon = 'utility:check';
                tabTone = 'dv-tab-green';
            } else if (effective === 'Rejected') {
                statusClass = 'dv-status dv-status-red';
                tabIcon = 'utility:close';
                tabTone = 'dv-tab-red';
            } else if (effective === 'Uploaded') {
                statusClass = 'dv-status dv-status-sky';
                tabTone = 'dv-tab-sky';
            } else if (d.required) {
                tabIcon = 'utility:warning';
                tabTone = 'dv-tab-amber';
            }

            const reason = this.reasonText(d, s);
            return {
                ...d,
                hasFile,
                isImage,
                isPdf,
                optional: !d.required,
                checks,
                changed: !!decision,
                rejecting,
                reasonOptions: OTHER_PROBLEMS.map((p) => {
                    const on = (s.problems || []).includes(p.key);
                    return { ...p, pressed: on ? 'true' : 'false', cls: 'reason-chip' + (on ? ' reason-chip-on' : '') };
                }),
                otherSelected: (s.problems || []).includes('other'),
                other: s.other || '',
                reasonPreviewText: reason || 'Untick what does not match, or pick a problem below.',
                statusLabel: decision ? effective + ' (not saved)' : effective,
                statusClass,
                tabIcon,
                tabTone,
                fileText: hasFile ? (d.fileName || 'Uploaded file') + (fileType ? ' · ' + fileType : '') : 'Not uploaded',
                previewFailed: !!this.failedPreviews[d.id],
                imageUrl: isImage ? '/sfc/servlet.shepherd/version/download/' + d.latestVersionId : null,
                pdfUrl: isPdf ? '/sfc/servlet.shepherd/version/renditionDownload?rendition=ORIGINAL_Pdf&versionId=' + d.latestVersionId : null,
                openUrl: hasFile ? '/lightning/r/ContentDocument/' + d.contentDocumentId + '/view' : null,
                verifyDisabled: this.saving || !allChecked,
                verifyTitle: allChecked ? 'Mark as Verified' : 'Tick Every Required Check First',
                verifyClass: decision === 'Verified' ? 'btn btn-sm btn-success btn-with-icon' : 'btn btn-sm btn-ghost btn-with-icon btn-verify',
                rejectClass: rejecting ? 'btn btn-sm btn-danger btn-with-icon' : 'btn btn-sm btn-ghost btn-with-icon btn-reject'
            };
        });
    }

    get current() {
        return this.docs.find((d) => d.id === this.selectedId) || {};
    }

    get checksTitle() {
        return this.current.rejecting ? 'Untick What Does Not Match' : 'Compare with the Applicant';
    }

    get tabs() {
        return this.docs.map((d) => ({
            id: d.id,
            label: d.name,
            icon: d.tabIcon,
            cls: 'dv-tab ' + d.tabTone + (d.id === this.selectedId ? ' dv-tab-active' : ''),
            current: d.id === this.selectedId ? 'page' : null
        }));
    }

    get tabIndex() {
        return this.docs.findIndex((d) => d.id === this.selectedId);
    }

    get isFirst() {
        return this.tabIndex <= 0;
    }

    get isLast() {
        return this.tabIndex >= this.docs.length - 1;
    }

    selectTab(event) {
        this.select(event.currentTarget.dataset.id);
    }

    select(id) {
        this.selectedId = id;
        this.zoom = 'fit';
        this.rotation = 0;
        this.imageWidth = undefined;
    }

    prevTab() {
        if (!this.isFirst) this.select(this.docs[this.tabIndex - 1].id);
    }

    nextTab() {
        if (!this.isLast) this.select(this.docs[this.tabIndex + 1].id);
    }

    // ---------- viewer ----------

    setZoom(event) {
        this.zoom = event.currentTarget.dataset.zoom;
    }

    rotate() {
        this.rotation = (this.rotation + 90) % 360;
    }

    zoomClass(value) {
        return 'zoom-btn' + (this.zoom === value ? ' zoom-active' : '');
    }

    get zoomFitClass() { return this.zoomClass('fit'); }
    get zoom100Class() { return this.zoomClass('100'); }
    get zoom150Class() { return this.zoomClass('150'); }

    get stageClass() {
        return 'dv-stage' + (this.zoom === 'fit' ? ' dv-stage-fit' : ' dv-stage-scroll');
    }

    get imageClass() {
        return this.zoom === 'fit' ? 'img img-fit' : 'img img-natural';
    }

    // Zoom sets the real width (not a CSS scale) so the stage can scroll to every part of the image.
    get imageStyle() {
        const rotate = 'transform: rotate(' + this.rotation + 'deg);';
        if (this.zoom === 'fit' || !this.imageWidth) {
            return rotate;
        }
        const scale = this.zoom === '150' ? 1.5 : 1;
        return 'width: ' + Math.round(this.imageWidth * scale) + 'px; ' + rotate;
    }

    handleImageLoad(event) {
        this.imageWidth = event.target.naturalWidth;
    }

    handlePreviewError(event) {
        this.failedPreviews = { ...this.failedPreviews, [event.target.dataset.id]: true };
    }

    // ---------- decisions ----------

    get verifiedCount() {
        return this.docs.filter((d) => d.hasFile && (this.stateOf(d.id).decision || d.status) === 'Verified').length;
    }

    get uploadedCount() {
        return this.docs.filter((d) => d.hasFile).length;
    }

    get progressText() {
        return this.verifiedCount + ' of ' + this.uploadedCount + ' verified';
    }

    updateState(docId, patch) {
        this.state = { ...this.state, [docId]: { ...this.stateOf(docId), ...patch } };
    }

    handleCheck(event) {
        const { doc, check } = event.target.dataset;
        const current = this.stateOf(doc);
        const patch = { checks: { ...current.checks, [check]: event.target.checked } };
        // Unticking a check withdraws a pending verification.
        if (!event.target.checked && current.decision === 'Verified') patch.decision = undefined;
        this.updateState(doc, patch);
    }

    markVerified(event) {
        this.updateState(event.currentTarget.dataset.id, { decision: 'Verified', problems: [], other: '' });
    }

    markRejected(event) {
        this.updateState(event.currentTarget.dataset.id, { decision: 'Rejected' });
    }

    clearDecision(event) {
        this.updateState(event.currentTarget.dataset.id, { decision: undefined, problems: [], other: '' });
    }

    toggleReason(event) {
        const { doc, reason } = event.currentTarget.dataset;
        const current = this.stateOf(doc).problems || [];
        const problems = current.includes(reason) ? current.filter((r) => r !== reason) : [...current, reason];
        this.updateState(doc, { problems });
    }

    handleOther(event) {
        this.updateState(event.target.dataset.id, { other: event.target.value });
    }

    // ---------- request info / reject application ----------

    get sheet() {
        return this.sheetKey ? SHEETS[this.sheetKey] : null;
    }

    // Dynamic request: rejected documents (with reasons) plus required documents not uploaded.
    buildInfoText() {
        const lines = [];
        (this.app?.documents || []).forEach((d) => {
            const s = this.state[d.id];
            if (s?.decision === 'Rejected') {
                const why = this.reasonText(d, s);
                lines.push('• ' + d.name + (why ? ': ' + why : '') + ' (please upload again)');
            } else if (!s?.decision && d.status === 'Rejected') {
                lines.push('• ' + d.name + (d.reviewerComments ? ': ' + d.reviewerComments : '') + ' (please upload again)');
            } else if (d.required && !d.contentDocumentId) {
                lines.push('• ' + d.name + ' (not uploaded yet)');
            }
        });
        return lines.length ? 'Please provide the following so we can continue reviewing your application:\n' + lines.join('\n') : '';
    }

    openInfoSheet() {
        this.sheetText = this.buildInfoText();
        this.sheetKey = 'info';
    }

    openRejectSheet() {
        this.sheetText = '';
        this.sheetKey = 'reject';
    }

    closeSheet() {
        this.sheetKey = undefined;
    }

    handleSheetText(event) {
        this.sheetText = event.target.value;
    }

    confirmSheet() {
        const field = this.template.querySelector('.sheet-text');
        if (field && !field.reportValidity()) return;
        this.save();
    }

    // ---------- save ----------

    get pendingDecisions() {
        return Object.entries(this.state).filter(([, s]) => s.decision);
    }

    get saveLabel() {
        return this.saving ? 'Saving…' : 'Save';
    }

    get saveDisabled() {
        return this.saving || this.pendingDecisions.length === 0;
    }

    get footHint() {
        if (this.pendingDecisions.some(([id, s]) => s.decision === 'Rejected' && !this.reasonFor(id, s))) {
            return 'Each rejected document needs a reason.';
        }
        const n = this.pendingDecisions.length;
        return n ? n + (n === 1 ? ' change' : ' changes') + ' not saved yet' : 'No changes yet';
    }

    validate() {
        const missing = this.pendingDecisions.find(([id, s]) => s.decision === 'Rejected' && !this.reasonFor(id, s));
        if (missing) {
            this.sheetKey = undefined;
            this.select(missing[0]);
            this.toast('error', 'Reason needed', 'Untick what does not match or pick a problem for every rejected document.');
            return false;
        }
        return true;
    }

    async save() {
        if (!this.validate()) return;
        const sheet = this.sheet;
        this.saving = true;
        const failures = [];
        let saved = 0;
        try {
            // Starting verification moves a Submitted application into review.
            if (this.app?.status === 'Submitted' && this.app?.canOfficer) {
                const started = await changeStatus({ recordId: this.recordId, newStatus: 'Under Review', note: null, amount: null });
                if (!started.success) failures.push(started.message);
            }
            for (const [docId, s] of this.pendingDecisions) {
                const doc = (this.app.documents || []).find((d) => d.id === docId);
                const comment = s.decision === 'Rejected'
                    ? this.reasonText(doc, s)
                    : 'Checked: ' + this.checksFor(doc).filter((c) => !!this.stateOf(doc?.id).checks[c.key]).map((c) => c.label.toLowerCase()).join(', ');
                // eslint-disable-next-line no-await-in-loop
                const result = await reviewDocument({ documentId: docId, decision: s.decision, comment });
                if (result.success) saved++;
                else failures.push(result.message);
            }

            let stepMessage = '';
            if (sheet && failures.length === 0) {
                const result = await changeStatus({ recordId: this.recordId, newStatus: sheet.status, note: this.sheetText, amount: null });
                if (result.success) stepMessage = ' ' + result.message;
                else failures.push(result.message);
            }

            if (failures.length) {
                this.toast('error', 'Some changes were not saved', failures.join(' '));
            } else {
                const docsMessage = saved ? saved + (saved === 1 ? ' document updated.' : ' documents updated.') : '';
                this.toast('success', 'Saved', (docsMessage + stepMessage).trim() || 'Saved.');
            }
            this.dispatchEvent(new CustomEvent('saved'));
        } catch (e) {
            this.toast('error', 'Not saved', e?.body?.message || e?.message || 'Something went wrong.');
        } finally {
            this.saving = false;
        }
    }

    close() {
        this.dispatchEvent(new CustomEvent('close'));
    }

    toast(variant, title, message) {
        this.dispatchEvent(new ShowToastEvent({ variant, title, message }));
    }
}