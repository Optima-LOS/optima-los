import { LightningElement, api } from 'lwc';
import uploadDocument from '@salesforce/apex/OptimaPortalController.uploadDocument';
import removeDocument from '@salesforce/apex/OptimaPortalController.removeDocument';
import { LABELS, format, getLang, subscribe } from 'c/optimaI18n';
import { MAX_FILE_MB, errorMessage } from 'c/optimaShared';

const DONE = ['Uploaded', 'Verified'];
// Largest file the applicant may pick when a document sets no maximum. Photos are re-encoded in the browser
// so phone pictures stay under the Apex payload limit; PDFs are sent as-is, so they also have a PDF limit.
const MAX_PICK_MB = 20;
// Everything uploaded to one application together (the server enforces the same allowance).
const TOTAL_LIMIT_MB = 100;
const MB = 1024 * 1024;
const MAX_IMAGE_EDGE = 1800;
const JPEG_QUALITY = 0.82;
const ALL_FORMATS = ['PDF', 'JPG', 'PNG'];
const ACCEPT_BY_FORMAT = {
    PDF: '.pdf,application/pdf',
    JPG: '.jpg,.jpeg,image/jpeg',
    PNG: '.png,image/png'
};

/** PDF, JPG or PNG from the file name (the server matches the extension to the content), else null. */
function formatOf(file) {
    const match = /\.(pdf|jpe?g|png)$/i.exec(file.name || '');
    if (!match) {
        return null;
    }
    const ext = match[1].toLowerCase();
    return ext === 'pdf' ? 'PDF' : ext === 'png' ? 'PNG' : 'JPG';
}

function formatsOf(doc) {
    return doc && doc.allowedFormats && doc.allowedFormats.length ? doc.allowedFormats : ALL_FORMATS;
}

/** Largest original file for the document, in bytes. */
function maxBytesOf(doc) {
    return (doc && doc.maxSizeMb ? Math.min(doc.maxSizeMb, MAX_PICK_MB) : MAX_PICK_MB) * MB;
}

/** Largest file the server accepts for the document: PDFs as picked, photos after compression. */
function uploadLimitBytesOf(doc) {
    const pdfMb = doc && doc.pdfMaxSizeMb ? doc.pdfMaxSizeMb : MAX_FILE_MB;
    return pdfMb * MB;
}

/** "850 KB", "1.5 MB". */
export function formatSize(bytes) {
    const value = Number(bytes) || 0;
    if (value < MB) {
        return `${Math.max(1, Math.round(value / 1024))} KB`;
    }
    const mb = value / MB;
    return `${mb >= 10 ? Math.round(mb) : Math.round(mb * 10) / 10} MB`;
}

/**
 * Why a picked file cannot be uploaded for this document, as { key, values } for the i18n dictionary,
 * or null when it is fine: empty file, format not allowed, below the minimum or above the maximum size,
 * PDF above the PDF limit, or the application's total allowance used up (usedBytes = already uploaded).
 */
export function fileProblem(file, doc, usedBytes = 0) {
    const name = file.name;
    if (!file.size) {
        return { key: 'errEmptyFile', values: { name } };
    }
    const formats = formatsOf(doc);
    const format = formatOf(file);
    if (!format || !formats.includes(format)) {
        return { key: 'errFormatNotAllowed', values: { name, formats: formats.join(', ') } };
    }
    if (doc && doc.minSizeKb && file.size < doc.minSizeKb * 1024) {
        return { key: 'errTooSmall', values: { name, size: formatSize(file.size), min: formatSize(doc.minSizeKb * 1024) } };
    }
    if (file.size > maxBytesOf(doc)) {
        return { key: 'errTooLarge', values: { name, size: formatSize(file.size), max: formatSize(maxBytesOf(doc)) } };
    }
    if (format === 'PDF' && file.size > uploadLimitBytesOf(doc)) {
        return { key: 'errPdfSize', values: { name, size: formatSize(uploadLimitBytesOf(doc)) } };
    }
    // Photos are compressed before upload, so their total is checked again on the compressed size.
    if (format === 'PDF') {
        return totalProblem(name, file.size, usedBytes);
    }
    return null;
}

function totalProblem(name, bytes, usedBytes) {
    if (usedBytes + bytes > TOTAL_LIMIT_MB * MB) {
        return { key: 'errTotalSize', values: { name, used: formatSize(usedBytes), total: `${TOTAL_LIMIT_MB} MB` } };
    }
    return null;
}

function readAsDataUrl(blob) {
    return new Promise((resolve, reject) => {
        const reader = new FileReader();
        reader.onload = () => resolve(String(reader.result));
        reader.onerror = reject;
        reader.readAsDataURL(blob);
    });
}

function compressImage(file) {
    return new Promise((resolve, reject) => {
        const url = URL.createObjectURL(file);
        const img = new Image();
        img.onload = () => {
            const scale = Math.min(1, MAX_IMAGE_EDGE / Math.max(img.width, img.height));
            const canvas = document.createElement('canvas');
            canvas.width = Math.round(img.width * scale);
            canvas.height = Math.round(img.height * scale);
            const ctx = canvas.getContext('2d');
            ctx.fillStyle = '#ffffff';
            ctx.fillRect(0, 0, canvas.width, canvas.height);
            ctx.drawImage(img, 0, 0, canvas.width, canvas.height);
            URL.revokeObjectURL(url);
            resolve(canvas.toDataURL('image/jpeg', JPEG_QUALITY));
        };
        img.onerror = (error) => {
            URL.revokeObjectURL(url);
            reject(error);
        };
        img.src = url;
    });
}

export default class OptimaDocumentChecklist extends LightningElement {
    @api documents = [];
    @api token;
    @api readOnly = false;

    lang = 'en';
    uploadingId;
    removingId;
    errorsById = {};

    connectedCallback() {
        this.lang = getLang();
        this.unsubscribe = subscribe((lang) => {
            this.lang = lang;
        });
    }

    disconnectedCallback() {
        if (this.unsubscribe) {
            this.unsubscribe();
        }
    }

    get L() {
        return LABELS[this.lang];
    }

    get subtitle() {
        return this.L.docsSubtitle;
    }

    /**
     * Tag shown under each document, with images and PDFs apart (they have different limits),
     * e.g. "Image (JPG, PNG): 20 KB – 10 MB · PDF: 20 KB – 2 MB".
     */
    fileRulesFor(doc) {
        const formats = formatsOf(doc);
        const range = (maxBytes) => {
            const max = formatSize(maxBytes);
            return doc.minSizeKb
                ? format(this.L.fileRange, { min: formatSize(doc.minSizeKb * 1024), max })
                : format(this.L.fileUpTo, { max });
        };
        const parts = [];
        const imageFormats = formats.filter((f) => f !== 'PDF');
        if (imageFormats.length) {
            parts.push(format(this.L.fileImage, { formats: imageFormats.join(', '), range: range(maxBytesOf(doc)) }));
        }
        if (formats.includes('PDF')) {
            parts.push(format(this.L.filePdf, { range: range(Math.min(maxBytesOf(doc), uploadLimitBytesOf(doc))) }));
        }
        return parts.join(' · ');
    }

    /** Bytes uploaded to this application so far, leaving out one document (the one being replaced). */
    usedBytes(exceptId) {
        return (this.documents || [])
            .filter((doc) => doc.fileName && doc.id !== exceptId)
            .reduce((sum, doc) => sum + (Number(doc.fileSize) || 0), 0);
    }


    get requiredDocs() {
        return (this.documents || []).filter((doc) => doc.required);
    }

    get doneCount() {
        return this.requiredDocs.filter((doc) => DONE.includes(doc.status)).length;
    }

    get progressLabel() {
        return format(this.L.docsProgress, { done: this.doneCount, total: this.requiredDocs.length });
    }

    get progressPercent() {
        const total = this.requiredDocs.length;
        return total ? Math.round((this.doneCount / total) * 100) : 100;
    }

    get progressStyle() {
        return `width: ${this.progressPercent}%;`;
    }

    get items() {
        const es = this.lang === 'es';
        const statusLabels = {
            Pending: this.L.docPending,
            Uploaded: this.L.docUploaded,
            Verified: this.L.docVerified,
            Rejected: this.L.docRejected
        };
        return (this.documents || []).map((doc) => {
            const isDone = DONE.includes(doc.status);
            const uploading = this.uploadingId === doc.id;
            const editable = !this.readOnly && doc.status !== 'Verified';
            const hasFile = Boolean(doc.fileName);
            return {
                ...doc,
                name: (es ? doc.nameEs : doc.nameEn) || doc.nameEn,
                help: es ? doc.helpEs : doc.helpEn,
                isDone,
                uploading,
                removing: this.removingId === doc.id,
                error: this.errorText(this.errorsById[doc.id]),
                fileRules: this.fileRulesFor(doc),
                accept: formatsOf(doc).map((f) => ACCEPT_BY_FORMAT[f]).join(','),
                fileSizeLabel: doc.fileSize ? formatSize(doc.fileSize) : null,
                // An uploaded file is taken back with Remove; Upload then appears again.
                canUpload: editable && !hasFile,
                canRemove: editable && hasFile,
                statusLabel: statusLabels[doc.status] || doc.status,
                statusClass: `status status-${(doc.status || 'Pending').toLowerCase()}`,
                cssClass: isDone ? 'item done' : 'item',
                busy: Boolean(this.uploadingId || this.removingId)
            };
        });
    }

    /** A message, or { key, values } resolved in the current language (so it follows a language switch). */
    setError(id, message) {
        this.errorsById = { ...this.errorsById, [id]: message };
    }

    errorText(error) {
        return error && error.key ? format(this.L[error.key], error.values) : error;
    }

    async handleFile(event) {
        const input = event.target;
        const file = input.files && input.files[0];
        const documentId = input.dataset.id;
        input.value = null;
        if (!file) {
            return;
        }
        this.setError(documentId, null);
        const doc = (this.documents || []).find((d) => d.id === documentId);
        const usedBytes = this.usedBytes(documentId);
        const problem = fileProblem(file, doc, usedBytes);
        if (problem) {
            this.setError(documentId, problem);
            return;
        }
        const limitBytes = uploadLimitBytesOf(doc);
        const image = formatOf(file) !== 'PDF';
        this.uploadingId = documentId;
        try {
            let dataUrl;
            let fileName = file.name;
            let contentType = file.type || 'application/pdf';
            if (image) {
                dataUrl = await compressImage(file);
                fileName = `${file.name.replace(/\.[^.]+$/, '')}.jpg`;
                contentType = 'image/jpeg';
            } else {
                dataUrl = await readAsDataUrl(file);
            }
            const base64Data = dataUrl.split(',')[1] || '';
            const uploadBytes = Math.floor(base64Data.length * 0.75);
            if (!uploadBytes) {
                this.setError(documentId, { key: 'errEmptyFile', values: { name: file.name } });
                this.uploadingId = null;
                return;
            }
            if (uploadBytes > limitBytes) {
                this.setError(documentId, {
                    key: 'errTooLarge',
                    values: { name: file.name, size: formatSize(uploadBytes), max: formatSize(limitBytes) }
                });
                this.uploadingId = null;
                return;
            }
            const totalIssue = image ? totalProblem(file.name, uploadBytes, usedBytes) : null;
            if (totalIssue) {
                this.setError(documentId, totalIssue);
                this.uploadingId = null;
                return;
            }
            await this.upload(documentId, fileName, contentType, base64Data);
        } catch (error) {
            this.setError(documentId, this.L.GENERIC_ERROR);
            this.uploadingId = null;
        }
    }

    async handleRemove(event) {
        const documentId = event.currentTarget.dataset.id;
        if (!documentId || this.removingId) {
            return;
        }
        this.setError(documentId, null);
        this.removingId = documentId;
        try {
            const updated = await removeDocument({ token: this.token, documentId });
            this.dispatchEvent(new CustomEvent('documentchange', { detail: { document: updated } }));
        } catch (error) {
            this.setError(documentId, errorMessage(error, this.lang));
        } finally {
            this.removingId = null;
        }
    }

    async upload(documentId, fileName, contentType, base64Data) {
        this.uploadingId = documentId;
        try {
            const updated = await uploadDocument({
                token: this.token,
                documentId,
                fileName,
                base64Data,
                contentType
            });
            this.dispatchEvent(new CustomEvent('documentchange', { detail: { document: updated } }));
        } catch (error) {
            this.setError(documentId, errorMessage(error, this.lang));
        } finally {
            this.uploadingId = null;
        }
    }
}