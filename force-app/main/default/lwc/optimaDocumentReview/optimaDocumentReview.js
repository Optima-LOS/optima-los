import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getApplicant from '@salesforce/apex/OptimaApplicantRecordController.getApplicant';
import revealIdentity from '@salesforce/apex/OptimaApplicantRecordController.revealIdentity';
import reviewDocument from '@salesforce/apex/OptimaApplicationRecordController.reviewDocument';
import changeStatus from '@salesforce/apex/OptimaApplicationRecordController.changeStatus';
import setRequired from '@salesforce/apex/OptimaDocumentRequirementService.setRequired';
import draftInformationRequest from '@salesforce/apex/OptimaReviewDraftService.draftInformationRequest';
import draftRejectionReason from '@salesforce/apex/OptimaReviewDraftService.draftRejectionReason';
import { makeT, isSpanish, valueLabel, intlLocale } from 'c/optimaLosI18n';
import LABELS, { RULE_ES } from './labels';

const t = makeT(LABELS);
const L = isSpanish ? { ...LABELS.en, ...LABELS.es } : LABELS.en;
// Spanish users get their own locale; English keeps the browser default exactly as before.
const LOCALE = isSpanish ? intlLocale() : undefined;
// A rejected document is "Rechazado" (masculine); the other document statuses come from the shared labels.
const docStatusLabel = (v) => (isSpanish && v === 'Rejected' ? 'Rechazado' : valueLabel(v));
// Rule text from the org, shown in Spanish when a translation is known.
const ruleText = (text) => (isSpanish && text && RULE_ES[text] ? RULE_ES[text] : text);
const ROLE_ES = {
    'Primary Applicant': 'Solicitante principal',
    Primary: 'Solicitante principal',
    'Co-Applicant': 'Cosolicitante',
    'Co-applicant': 'Cosolicitante',
    Owner: 'Titular',
    Guarantor: 'Fiador'
};

const IMAGE_TYPES = ['JPG', 'JPEG', 'PNG', 'GIF', 'BMP', 'WEBP'];
const dash = (v) => (v === null || v === undefined || v === '' ? '—' : v);

// What an unticked check means when a document is rejected.
const MISMATCH = {
    name: t('mismatchName'),
    dob: t('mismatchDob'),
    idnum: t('mismatchIdnum'),
    income: t('mismatchIncome'),
    address: t('mismatchAddress'),
    business: t('mismatchBusiness'),
    clear: t('mismatchClear')
};

// Problems not covered by the checks.
const OTHER_PROBLEMS = [
    { key: 'wrong', label: t('problemWrong') },
    { key: 'blurry', label: t('problemBlurry') },
    { key: 'other', label: t('problemOther') }
];

const SHEETS = {
    info: {
        title: t('sheetInfoTitle'),
        help: t('sheetInfoHelp'),
        label: t('sheetInfoLabel'),
        confirmLabel: t('sheetInfoConfirm'),
        confirmClass: 'btn btn-warning',
        status: 'More Information Required'
    },
    reject: {
        title: t('sheetRejectTitle'),
        help: t('sheetRejectHelp'),
        label: t('sheetRejectLabel'),
        confirmLabel: t('sheetRejectConfirm'),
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
    // docId -> { checks: { key: bool }, decision: 'Verified' | 'Rejected' | undefined, problems: [], other,
    //           required: true | false | undefined (an optional document made required for this application) }
    state = {};
    failedPreviews = {};
    selectedId;
    zoom = 'fit';
    rotation = 0;
    imageWidth;
    sheetKey;
    sheetText = '';
    sheetDrafting = false;
    sheetDraftInfo = '';
    sheetDraft = '';
    sheetSeq = 0;
    saving = false;

    get L() {
        return L;
    }

    connectedCallback() {
        const docs = this.app?.documents || [];
        // Open on the first uploaded document still awaiting a decision, so a reviewer resumes where they left off.
        const decided = (d) => d.status === 'Verified' || d.status === 'Rejected';
        const first =
            docs.find((d) => d.contentDocumentId && !decided(d)) ||
            docs.find((d) => d.contentDocumentId) ||
            docs[0];
        this.selectedId = first ? first.id : undefined;
        if (this.app?.primaryApplicantId) {
            getApplicant({ recordId: this.app.primaryApplicantId })
                .then((result) => {
                    this.applicant = result;
                })
                .catch((e) => {
                    this.applicantError = e?.body?.message || t('applicantNotAvailable');
                });
        } else {
            this.applicantError = t('noPrimaryApplicant');
        }
    }

    // ---------- applicant panel ----------

    get applicantName() {
        return this.applicant?.name || this.app?.applicantName || t('applicantFallback');
    }

    get applicantType() {
        const type = this.applicant?.applicantType;
        if (isSpanish && ROLE_ES[type]) return ROLE_ES[type];
        return t('applicantType', { type: type ? valueLabel(type) : t('primary') });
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
        return new Intl.NumberFormat(LOCALE, { style: 'currency', currency: this.app?.currencyCode || 'USD' }).format(value);
    }

    get dobText() {
        const a = this.applicant;
        if (!a?.dateOfBirth) return '—';
        const date = new Date(a.dateOfBirth + 'T00:00:00').toLocaleDateString(LOCALE, { year: 'numeric', month: 'short', day: 'numeric' });
        return a.age !== null && a.age !== undefined ? t('years', { date, n: a.age }) : date;
    }

    get addressText() {
        const a = this.applicant || {};
        return dash([a.addressLine, a.municipality, a.department].filter(Boolean).join(', '));
    }

    get incomeText() {
        return this.money(this.applicant?.monthlyIncome);
    }

    get requestedText() {
        const term = this.app?.termMonths ? t('months', { n: this.app.termMonths }) : '';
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
        return this.identity ? t('hide') : t('show');
    }

    async toggleReveal() {
        if (this.identity) {
            this.identity = undefined;
            return;
        }
        try {
            this.identity = await revealIdentity({ recordId: this.app.primaryApplicantId });
        } catch (e) {
            this.toast('error', t('notAvailable'), e?.body?.message || t('noIdentityAccess'));
        }
    }

    // ---------- checks per document type ----------

    // Checks come from the product document's verification rules; keyword defaults cover documents without rules.
    checksFor(doc) {
        if (doc?.checks?.length) {
            return doc.checks.map((c) => ({
                key: c.key,
                label: ruleText(c.label),
                expected: c.expected || '',
                mismatchReason: ruleText(c.mismatchReason),
                required: c.required !== false
            }));
        }
        return this.defaultChecks(doc?.name).map((c) => ({ ...c, required: true }));
    }

    defaultChecks(name) {
        const n = (name || '').toLowerCase();
        const a = this.applicant || {};
        const nameCheck = { key: 'name', label: t('checkName'), expected: this.applicantName };
        const clear = { key: 'clear', label: t('checkClear'), expected: '' };
        if (/\bid\b|dui|identity|passport/.test(n)) {
            return [
                nameCheck,
                { key: 'dob', label: t('checkDob'), expected: this.dobText },
                { key: 'idnum', label: t('checkIdNum'), expected: this.duiText },
                clear
            ];
        }
        if (/income|salary|pay/.test(n)) {
            return [nameCheck, { key: 'income', label: t('checkIncome'), expected: this.incomeText }, clear];
        }
        if (/address|utility/.test(n)) {
            return [nameCheck, { key: 'address', label: t('checkAddress'), expected: this.addressText }, clear];
        }
        if (/business|company|trade/.test(n)) {
            return [{ key: 'business', label: t('checkBusiness'), expected: dash(a.employer) }, clear];
        }
        return [nameCheck, clear];
    }

    // Reason = every unticked check (shown red) + other problems + free text.
    reasonText(doc, s) {
        if (!s) return '';
        const parts = this.checksFor(doc)
            .filter((c) => !(s.checks || {})[c.key])
            .map((c) => c.mismatchReason || MISMATCH[c.key] || t('checkFails', { label: c.label }));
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

    // A document already saved as Verified opens with every check ticked; anything else starts unticked.
    stateOf(docId) {
        if (this.state[docId]) return this.state[docId];
        const doc = (this.app?.documents || []).find((x) => x.id === docId);
        const checks = {};
        if (doc?.status === 'Verified') {
            this.checksFor(doc).forEach((c) => { checks[c.key] = true; });
        }
        return { checks, decision: undefined, problems: [], other: '', required: undefined };
    }

    // Whether the document is required for this application, including a change not saved yet.
    isRequired(doc) {
        const r = this.stateOf(doc.id).required;
        return r === undefined ? !!doc.required : r;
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
            const allChecked = checks.every((c) => c.checked || c.required === false);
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
            } else if (this.isRequired(d)) {
                tabIcon = 'utility:warning';
                tabTone = 'dv-tab-amber';
            }

            const reason = this.reasonText(d, s);
            return {
                ...d,
                hasFile,
                isImage,
                isPdf,
                optional: !this.isRequired(d),
                // Optional documents can be made required for this application only.
                canRequire: !d.required && !hasFile,
                requiredChecked: this.isRequired(d),
                requireToggleClass: 'require-toggle' + (this.isRequired(d) ? ' require-toggle-on' : ''),
                checks,
                changed: !!decision,
                rejecting,
                reasonOptions: OTHER_PROBLEMS.map((p) => {
                    const on = (s.problems || []).includes(p.key);
                    return { ...p, pressed: on ? 'true' : 'false', cls: 'reason-chip' + (on ? ' reason-chip-on' : '') };
                }),
                otherSelected: (s.problems || []).includes('other'),
                other: s.other || '',
                reasonPreviewText: reason || t('reasonPreviewEmpty'),
                statusLabel: decision ? docStatusLabel(effective) + t('notSaved') : docStatusLabel(effective),
                statusClass,
                tabIcon,
                tabTone,
                fileText: hasFile ? (d.fileName || t('uploadedFile')) + (fileType ? ' · ' + fileType : '') : t('notUploaded'),
                previewFailed: !!this.failedPreviews[d.id],
                imageUrl: isImage ? '/sfc/servlet.shepherd/version/download/' + d.latestVersionId : null,
                pdfUrl: isPdf ? '/sfc/servlet.shepherd/version/renditionDownload?rendition=ORIGINAL_Pdf&versionId=' + d.latestVersionId : null,
                openUrl: hasFile ? '/lightning/r/ContentDocument/' + d.contentDocumentId + '/view' : null,
                // Ticking every check verifies the document; "Reject this document" is the only other choice.
                verifyHint: rejecting ? ''
                    : decision === 'Verified' ? t('hintAllPass')
                        : d.status === 'Verified'
                            ? (allChecked ? t('hintAlreadyVerified') : t('hintAlreadyVerifiedChange'))
                            : t('hintTickAll'),
                verifyHintClass: 'verify-hint' + (decision === 'Verified' || (d.status === 'Verified' && allChecked) ? ' verify-hint-ok' : ''),
                rejectToggleClass: 'reject-toggle' + (rejecting ? ' reject-toggle-on' : '')
            };
        });
    }

    get current() {
        return this.docs.find((d) => d.id === this.selectedId) || {};
    }

    get checksTitle() {
        return this.current.rejecting ? t('checksReject') : t('checksCompare');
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
        return t('progress', { verified: this.verifiedCount, uploaded: this.uploadedCount });
    }

    updateState(docId, patch) {
        this.state = { ...this.state, [docId]: { ...this.stateOf(docId), ...patch } };
    }

    // True when every required check on the document is ticked.
    allTicked(docId, checks) {
        const doc = (this.app?.documents || []).find((x) => x.id === docId);
        return this.checksFor(doc).every((c) => !!checks[c.key] || c.required === false);
    }

    // The decision the checks imply: Verified when all are ticked, unless the document is already saved as Verified.
    decisionFromChecks(docId, checks) {
        const doc = (this.app?.documents || []).find((x) => x.id === docId);
        return this.allTicked(docId, checks) && doc?.status !== 'Verified' ? 'Verified' : undefined;
    }

    // Ticking the last check verifies the document; unticking one withdraws it. A rejection stays until it is unticked.
    handleCheck(event) {
        const { doc, check } = event.target.dataset;
        const current = this.stateOf(doc);
        const checks = { ...current.checks, [check]: event.target.checked };
        const patch = { checks };
        if (current.decision !== 'Rejected') {
            patch.decision = this.decisionFromChecks(doc, checks);
        }
        this.updateState(doc, patch);
    }

    toggleReject(event) {
        const docId = event.target.dataset.id;
        if (event.target.checked) {
            this.updateState(docId, { decision: 'Rejected' });
        } else {
            const checks = this.stateOf(docId).checks;
            this.updateState(docId, {
                decision: this.decisionFromChecks(docId, checks),
                problems: [],
                other: ''
            });
        }
    }

    toggleRequired(event) {
        const docId = event.target.dataset.id;
        const doc = (this.app?.documents || []).find((x) => x.id === docId);
        const wanted = event.target.checked;
        // Back to the saved setting means no change to save.
        this.updateState(docId, { required: wanted === !!doc?.required ? undefined : wanted });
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

    // What the applicant must send: rejected documents (with reasons) plus required documents not uploaded.
    infoItems() {
        const items = [];
        (this.app?.documents || []).forEach((d) => {
            const s = this.state[d.id];
            if (s?.decision === 'Rejected') {
                const why = this.reasonText(d, s);
                items.push(d.name + (why ? ': ' + why : '') + ' (please upload again)');
            } else if (!s?.decision && d.status === 'Rejected') {
                items.push(d.name + (d.reviewerComments ? ': ' + d.reviewerComments : '') + ' (please upload again)');
            } else if (this.isRequired(d) && !d.contentDocumentId) {
                // An optional document the reviewer now asks for is an extra request, not something the applicant missed.
                items.push(d.name + (d.required ? ' (not uploaded yet)' : ' (additional document we need for this application)'));
            }
        });
        return items;
    }

    buildInfoText(items) {
        return items.length ? 'Please provide the following so we can continue reviewing your application:\n• ' + items.join('\n• ') : '';
    }

    openInfoSheet() {
        const items = this.infoItems();
        this.sheetText = this.buildInfoText(items);
        this.sheetDraft = this.sheetText;
        this.sheetDraftInfo = '';
        this.sheetKey = 'info';
        if (items.length) this.draftInfoMessage(items);
    }

    // Replaces the plain list with an AI-written message, unless the reviewer has already edited the text.
    async draftInfoMessage(items) {
        const seq = ++this.sheetSeq;
        this.sheetDrafting = true;
        try {
            const result = await draftInformationRequest({ applicationId: this.recordId, items });
            if (seq !== this.sheetSeq || this.sheetKey !== 'info') return;
            if (result?.text && this.sheetText === this.sheetDraft) {
                this.sheetText = result.text;
                this.sheetDraft = result.text;
            }
            this.sheetDraftInfo = result?.aiGenerated ? t('draftAiApplicant') : t('draftBuiltDecisions');
        } catch (e) {
            if (seq === this.sheetSeq) this.sheetDraftInfo = t('draftBuiltDecisions');
        } finally {
            if (seq === this.sheetSeq) this.sheetDrafting = false;
        }
    }

    regenerateInfoMessage() {
        this.sheetText = this.sheetDraft;
        if (this.sheetKey === 'reject') this.draftRejectReason();
        else this.draftInfoMessage(this.infoItems());
    }

    get isInfoSheet() {
        return this.sheetKey === 'info' || this.sheetKey === 'reject';
    }

    openRejectSheet() {
        this.sheetText = '';
        this.sheetDraft = '';
        this.sheetDraftInfo = '';
        this.sheetKey = 'reject';
        this.draftRejectReason();
    }

    // Internal rejection reason drafted from the application facts (kept in Salesforce, not sent to the applicant).
    async draftRejectReason() {
        const seq = ++this.sheetSeq;
        this.sheetDrafting = true;
        try {
            // Documents rejected in this review but not saved yet, with their reasons.
            const pendingRejections = (this.app?.documents || [])
                .filter((d) => this.state[d.id]?.decision === 'Rejected' && d.status !== 'Rejected')
                .map((d) => d.name + (this.reasonText(d, this.state[d.id]) ? ': ' + this.reasonText(d, this.state[d.id]) : ''));
            const result = await draftRejectionReason({ applicationId: this.recordId, pendingRejections });
            if (seq !== this.sheetSeq || this.sheetKey !== 'reject') return;
            if (result?.text && this.sheetText === this.sheetDraft) {
                this.sheetText = result.text;
                this.sheetDraft = result.text;
            }
            this.sheetDraftInfo = result?.aiGenerated ? t('draftAiReject') : t('draftSuggestedReject');
        } catch (e) {
            if (seq === this.sheetSeq) this.sheetDraftInfo = t('draftRejectUnavailable');
        } finally {
            if (seq === this.sheetSeq) this.sheetDrafting = false;
        }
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
        return this.saving ? t('saving') : t('save');
    }

    // Optional documents made required (or back) for this application.
    get pendingRequired() {
        return Object.entries(this.state).filter(([, st]) => st.required !== undefined);
    }

    get saveDisabled() {
        return this.saving || this.pendingDecisions.length + this.pendingRequired.length === 0;
    }

    get footHint() {
        if (this.pendingDecisions.some(([id, s]) => s.decision === 'Rejected' && !this.reasonFor(id, s))) {
            return t('footReasonNeeded');
        }
        const n = this.pendingDecisions.length + this.pendingRequired.length;
        if (!n) return t('footNoChanges');
        return n === 1 ? t('footOneChange') : t('footChanges', { n });
    }

    validate() {
        const missing = this.pendingDecisions.find(([id, s]) => s.decision === 'Rejected' && !this.reasonFor(id, s));
        if (missing) {
            this.sheetKey = undefined;
            this.select(missing[0]);
            this.toast('error', t('toastReasonNeeded'), t('toastReasonNeededMsg'));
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
            for (const [docId, st] of this.pendingRequired) {
                // eslint-disable-next-line no-await-in-loop
                const result = await setRequired({ documentId: docId, required: st.required });
                if (result.success) saved++;
                else failures.push(result.message);
            }
            for (const [docId, s] of this.pendingDecisions) {
                const doc = (this.app.documents || []).find((d) => d.id === docId);
                const comment = s.decision === 'Rejected'
                    ? this.reasonText(doc, s)
                    : t('checkedPrefix') + this.checksFor(doc).filter((c) => !!this.stateOf(doc?.id).checks[c.key]).map((c) => c.label.toLowerCase()).join(', ');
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
                this.toast('error', t('toastSomeNotSaved'), failures.join(' '));
            } else {
                const docsMessage = saved ? (saved === 1 ? t('oneDocUpdated') : t('docsUpdated', { n: saved })) : '';
                this.toast('success', t('toastSaved'), (docsMessage + stepMessage).trim() || t('savedDot'));
            }
            this.dispatchEvent(new CustomEvent('saved'));
        } catch (e) {
            this.toast('error', t('toastNotSaved'), e?.body?.message || e?.message || t('somethingWrong'));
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