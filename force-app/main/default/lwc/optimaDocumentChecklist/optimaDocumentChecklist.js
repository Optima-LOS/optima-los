import { LightningElement, api } from 'lwc';
import uploadDocument from '@salesforce/apex/OptimaPortalController.uploadDocument';
import removeDocument from '@salesforce/apex/OptimaPortalController.removeDocument';
import { LABELS, format, getLang, subscribe } from 'c/optimaI18n';
import { MAX_FILE_MB, errorMessage } from 'c/optimaShared';

const ALLOWED_TYPES = ['image/jpeg', 'image/png', 'application/pdf'];
const ALLOWED_EXT = /\.(jpe?g|png|pdf)$/i;
const DONE = ['Uploaded', 'Verified'];
// Photos are re-encoded in the browser so phone pictures stay under the Apex payload limit.
const MAX_RAW_IMAGE_MB = 20;
const MAX_IMAGE_EDGE = 1800;
const JPEG_QUALITY = 0.82;

function isImage(file) {
    return /^image\/(jpeg|png)$/.test(file.type) || /\.(jpe?g|png)$/i.test(file.name);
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
        return format(this.L.docsSubtitle, { size: MAX_FILE_MB });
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
                error: this.errorsById[doc.id],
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

    setError(id, message) {
        this.errorsById = { ...this.errorsById, [id]: message };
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
        if (!ALLOWED_TYPES.includes(file.type) && !ALLOWED_EXT.test(file.name)) {
            this.setError(documentId, this.L.errFileType);
            return;
        }
        const limitBytes = MAX_FILE_MB * 1024 * 1024;
        const image = isImage(file);
        if (file.size > (image ? MAX_RAW_IMAGE_MB * 1024 * 1024 : limitBytes)) {
            this.setError(documentId, format(this.L.errFileSize, { size: image ? MAX_RAW_IMAGE_MB : MAX_FILE_MB }));
            return;
        }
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
            const base64Data = dataUrl.split(',')[1];
            if (base64Data.length * 0.75 > limitBytes) {
                this.setError(documentId, format(this.L.errFileSize, { size: MAX_FILE_MB }));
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