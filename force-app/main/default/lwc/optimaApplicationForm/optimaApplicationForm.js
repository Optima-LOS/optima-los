import { LightningElement, api } from 'lwc';
import getApplication from '@salesforce/apex/OptimaPortalController.getApplication';
import savePersonalInfo from '@salesforce/apex/OptimaPortalController.savePersonalInfo';
import submitApplication from '@salesforce/apex/OptimaPortalController.submitApplication';
import { LABELS, format, getLang, optionLabel, subscribe } from 'c/optimaI18n';
import { errorCode, errorMessage, formatCurrency, formatDate, getParam, localizeProduct, siteUrl } from 'c/optimaShared';

const STEP_KEYS = ['personal', 'documents', 'review'];
const LINK_ERRORS = ['INVALID_LINK', 'LINK_EXPIRED'];
const DONE = ['Uploaded', 'Verified'];
const STATUS_KEYS = {
    Registered: 'statusRegistered',
    'In Progress': 'statusInProgress',
    Submitted: 'statusSubmitted',
    'Under Review': 'statusUnderReview',
    'More Information Required': 'statusMoreInfo',
    'Pending Manager Approval': 'statusUnderReview',
    Approved: 'statusApproved',
    Rejected: 'statusRejected'
};

export default class OptimaApplicationForm extends LightningElement {
    @api homePath = '/';
    @api resumePath = '/resumeapplication';
    @api productDetailPath = '/product';

    lang = 'en';
    token;
    app;
    step = 'personal';
    loading = true;
    invalidLink = false;
    saving = false;
    submitting = false;
    declarationAccepted = false;
    serverError;

    connectedCallback() {
        this.lang = getLang();
        this.unsubscribe = subscribe((lang) => {
            this.lang = lang;
        });
        this.token = getParam('token');
        if (!this.token) {
            this.loading = false;
            this.invalidLink = true;
            return;
        }
        this.load();
    }

    disconnectedCallback() {
        if (this.unsubscribe) {
            this.unsubscribe();
        }
    }

    async load() {
        this.loading = true;
        try {
            const app = await getApplication({ token: this.token });
            this.app = app;
            this.step = this.initialStep(app);
        } catch (error) {
            if (LINK_ERRORS.includes(errorCode(error))) {
                this.invalidLink = true;
            } else {
                this.serverError = errorMessage(error, this.lang);
                this.invalidLink = true;
            }
        } finally {
            this.loading = false;
        }
    }

    initialStep(app) {
        if (!app.applicant || !app.applicant.personalInfoCompleted || !this.isRequestComplete(app)) {
            return 'personal';
        }
        return app.currentStep === 'review' ? 'review' : 'documents';
    }

    get L() {
        return LABELS[this.lang];
    }

    get homeUrl() {
        return siteUrl(this.homePath);
    }

    get resumeUrl() {
        return siteUrl(this.resumePath);
    }

    get isSubmitted() {
        return this.app && this.app.isSubmitted;
    }

    get isPersonalStep() {
        return this.step === 'personal';
    }

    get isDocumentsStep() {
        return this.step === 'documents';
    }

    get isReviewStep() {
        return this.step === 'review';
    }

    get applicant() {
        return (this.app && this.app.applicant) || {};
    }

    get greeting() {
        const name = this.applicant.firstName || '';
        return this.lang === 'es' ? `Hola, ${name} 👋` : `Hi, ${name} 👋`;
    }

    /** Product picked in "Your request" but not saved yet; the summary shows it straight away. */
    previewProduct = null;
    /** Amount, term and deposit on the form, not saved yet; shown in the summary with the previewed product. */
    previewRequest = null;

    get summaryProduct() {
        return this.previewProduct || (this.app ? this.app.product : null);
    }

    /** The form's amount, term and deposit while they're being edited; otherwise the saved ones. */
    get summaryRequest() {
        return this.previewRequest || this.app || {};
    }

    get summaryIsLoan() {
        return Boolean(this.summaryProduct && this.summaryProduct.productType === 'Loan');
    }

    get summaryShowsDeposit() {
        return !this.summaryIsLoan && Boolean(this.initialDepositLabel);
    }

    handleProductPreview(event) {
        const detail = event.detail || {};
        this.previewProduct = detail.product || null;
        this.previewRequest = detail.product
            ? { requestedAmount: detail.requestedAmount, termMonths: detail.termMonths, initialDeposit: detail.initialDeposit }
            : null;
    }

    get productView() {
        return this.summaryProduct ? localizeProduct(this.summaryProduct, this.lang) : null;
    }

    get productName() {
        return this.productView ? this.productView.name : '';
    }

    /** Loans need amount + term (captured in step 1); savings have no mandatory request fields. */
    isRequestComplete(app) {
        if (!app || !app.product || app.product.productType !== 'Loan') {
            return true;
        }
        return app.requestedAmount !== null && app.requestedAmount !== undefined && app.termMonths !== null && app.termMonths !== undefined;
    }

    get requestComplete() {
        return this.isRequestComplete(this.app);
    }

    get requestDetails() {
        const app = this.app || {};
        return {
            requestedAmount: app.requestedAmount,
            termMonths: app.termMonths,
            loanPurpose: app.loanPurpose,
            initialDeposit: app.initialDeposit
        };
    }

    get isLoan() {
        return this.app && this.app.product && this.app.product.productType === 'Loan';
    }

    get requestedAmountLabel() {
        const amount = this.summaryRequest.requestedAmount;
        return amount !== null && amount !== undefined ? formatCurrency(amount, this.lang) : '';
    }

    get termLabel() {
        const term = this.summaryRequest.termMonths;
        return term ? `${term} ${this.L.months}` : '';
    }

    get initialDepositLabel() {
        const deposit = this.summaryRequest.initialDeposit;
        return deposit ? formatCurrency(deposit, this.lang, 2) : null;
    }

    get statusLabel() {
        const key = this.app && STATUS_KEYS[this.app.status];
        return key ? this.L[key] : (this.app && this.app.status) || '';
    }

    get submittedDate() {
        return this.app ? formatDate(this.app.submittedDate, this.lang) : '';
    }

    get needsMoreInfo() {
        return this.app && this.app.status === 'More Information Required';
    }

    get rejectedDocNames() {
        const es = this.lang === 'es';
        return (this.app?.documents || [])
            .filter((d) => d.status === 'Rejected')
            .map((d) => ((es ? d.nameEs : d.nameEn) || d.nameEn) + (d.reviewNote ? ': ' + d.reviewNote : ''));
    }

    get hasRejectedDocs() {
        return this.rejectedDocNames.length > 0;
    }

    get submittedText() {
        return format(this.L.submittedText, { name: this.applicant.firstName || '', number: this.app.applicationNumber });
    }

    get requiredDocs() {
        return ((this.app && this.app.documents) || []).filter((doc) => doc.required);
    }

    get missingDocs() {
        return this.requiredDocs.filter((doc) => !DONE.includes(doc.status));
    }

    get docsComplete() {
        return this.missingDocs.length === 0;
    }

    get docsProgressLabel() {
        const done = this.requiredDocs.length - this.missingDocs.length;
        return format(this.L.docsProgress, { done, total: this.requiredDocs.length });
    }

    get docsProgressStyle() {
        const total = this.requiredDocs.length;
        const pct = total ? Math.round(((total - this.missingDocs.length) / total) * 100) : 100;
        return `width: ${pct}%;`;
    }

    get steps() {
        const completed = {
            personal: Boolean(this.applicant.personalInfoCompleted) && this.requestComplete,
            documents: this.docsComplete,
            review: false
        };
        const currentIndex = STEP_KEYS.indexOf(this.step);
        return STEP_KEYS.map((key, index) => {
            const classes = ['step'];
            if (key === this.step) {
                classes.push('current');
            } else if (completed[key]) {
                classes.push('complete');
            } else if (index < currentIndex) {
                classes.push('visited');
            }
            return {
                key,
                number: index + 1,
                complete: completed[key] && key !== this.step,
                label: this.L[key === 'personal' ? 'stepPersonal' : key === 'documents' ? 'stepDocuments' : 'stepReview'],
                cssClass: classes.join(' ')
            };
        });
    }

    get reviewRows() {
        const a = this.applicant;
        const L = this.L;
        const app = this.app || {};
        const requestRows = this.isLoan
            ? [
                  { label: L.requestedAmount, value: app.requestedAmount !== null && app.requestedAmount !== undefined ? formatCurrency(app.requestedAmount, this.lang) : '' },
                  { label: L.termMonths, value: app.termMonths ? `${app.termMonths} ${L.months}` : '' },
                  { label: L.loanPurpose, value: app.loanPurpose }
              ]
            : [{ label: L.initialDeposit, value: app.initialDeposit ? formatCurrency(app.initialDeposit, this.lang, 2) : '' }];
        const rows = [
            ...requestRows,
            { label: L.applicant, value: [a.firstName, a.lastName].filter(Boolean).join(' ') },
            { label: L.dui, value: a.dui },
            { label: L.dateOfBirth, value: formatDate(a.dateOfBirth ? `${a.dateOfBirth}T12:00:00` : null, this.lang) },
            { label: L.email, value: a.email },
            { label: L.mobilePhone, value: a.mobilePhone },
            { label: L.addressLine, value: [a.addressLine, a.municipality, optionLabel('department', a.department, this.lang)].filter(Boolean).join(', ') },
            { label: L.employmentType, value: optionLabel('employmentType', a.employmentType, this.lang) },
            { label: L.monthlyIncome, value: a.monthlyIncome !== null && a.monthlyIncome !== undefined ? formatCurrency(a.monthlyIncome, this.lang, 2) : '' }
        ];
        return rows.map((row) => ({ ...row, value: row.value || '—' }));
    }

    get reviewDocs() {
        const es = this.lang === 'es';
        const labels = { Pending: this.L.docPending, Uploaded: this.L.docUploaded, Verified: this.L.docVerified, Rejected: this.L.docRejected };
        return ((this.app && this.app.documents) || []).map((doc) => ({
            id: doc.id,
            name: (es ? doc.nameEs : doc.nameEn) || doc.nameEn,
            statusLabel: labels[doc.status] || doc.status,
            dotClass: doc.status === 'Rejected' ? 'dot dot-rejected' : DONE.includes(doc.status) ? 'dot dot-ok' : doc.required ? 'dot dot-missing' : 'dot',
            statusClass: 'review-status review-status-' + String(doc.status || 'Pending').toLowerCase()
        }));
    }

    get missingItems() {
        const items = [];
        if (!this.requestComplete) {
            items.push(this.L.missingRequest);
        }
        if (!this.applicant.personalInfoCompleted) {
            items.push(this.L.missingPersonal);
        }
        const es = this.lang === 'es';
        this.missingDocs.forEach((doc) => {
            items.push(format(this.L.missingDocument, { name: (es ? doc.nameEs : doc.nameEn) || doc.nameEn }));
        });
        return items;
    }

    get hasMissing() {
        return this.missingItems.length > 0;
    }

    get declarationClass() {
        return 'consent';
    }

    get submitDisabled() {
        return this.submitting || this.hasMissing || !this.declarationAccepted;
    }

    goToStep(event) {
        const target = event.currentTarget.dataset.step;
        if (STEP_KEYS.includes(target)) {
            this.step = target;
            this.serverError = null;
            this.scrollTop();
        }
    }

    scrollTop() {
        const top = this.template.querySelector('.stepper');
        if (top) {
            top.scrollIntoView({ behavior: 'smooth', block: 'start' });
        }
    }

    async handleSavePersonal(event) {
        this.saving = true;
        this.serverError = null;
        try {
            const payload = { ...event.detail.applicant, ...(event.detail.request || {}) };
            this.app = await savePersonalInfo({ token: this.token, applicantJson: JSON.stringify(payload) });
            // The saved application now carries the chosen product.
            this.previewProduct = null;
            this.previewRequest = null;
            this.step = 'documents';
            this.scrollTop();
        } catch (error) {
            this.handleError(error);
        } finally {
            this.saving = false;
        }
    }

    handleDocumentChange(event) {
        const updated = event.detail.document;
        const documents = this.app.documents.map((doc) => (doc.id === updated.id ? updated : doc));
        this.app = { ...this.app, documents, status: this.app.status === 'Registered' ? 'In Progress' : this.app.status };
    }

    handleDeclaration(event) {
        this.declarationAccepted = event.target.checked;
    }

    async handleSubmit() {
        if (this.submitDisabled) {
            return;
        }
        this.submitting = true;
        this.serverError = null;
        try {
            this.app = await submitApplication({ token: this.token, declarationAccepted: this.declarationAccepted });
            window.scrollTo({ top: 0, behavior: 'smooth' });
        } catch (error) {
            this.handleError(error);
        } finally {
            this.submitting = false;
        }
    }

    handleError(error) {
        if (LINK_ERRORS.includes(errorCode(error))) {
            this.invalidLink = true;
            this.app = null;
            return;
        }
        this.serverError = errorMessage(error, this.lang);
    }
}