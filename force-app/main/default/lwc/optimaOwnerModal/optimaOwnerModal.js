import { api } from 'lwc';
import LightningModal from 'lightning/modal';
import getOwnerOptions from '@salesforce/apex/OptimaApplicationRecordController.getOwnerOptions';
import changeOwner from '@salesforce/apex/OptimaApplicationRecordController.changeOwner';
import { makeT, isSpanish } from 'c/optimaLosI18n';
import LABELS from './labels';

const t = makeT(LABELS);
const L = isSpanish ? { ...LABELS.en, ...LABELS.es } : LABELS.en;

// How many people / queues to list at once; the search narrows the rest.
const LIMIT = 5;

/** Change the owner of an application: search, pick one of the first five matches, optional note. */
export default class OptimaOwnerModal extends LightningModal {
    @api recordId;
    @api applicationName;
    @api currentOwnerId;

    options = [];
    loading = true;
    search = '';
    choice;
    note = '';
    saving = false;
    errorMessage;

    get L() {
        return L;
    }

    async connectedCallback() {
        try {
            this.options = await getOwnerOptions();
        } catch (e) {
            this.errorMessage = e?.body?.message || e?.message || t('loadFailed');
        } finally {
            this.loading = false;
        }
    }

    handleSearch(event) {
        this.search = event.target.value || '';
    }

    handleNote(event) {
        this.note = event.target.value;
    }

    /** Matches by name or role; the chosen owner stays visible while searching. */
    get matches() {
        const term = this.search.trim().toLowerCase();
        if (!term) return this.options;
        return this.options.filter((o) => (o.label + ' ' + (o.detail || '')).toLowerCase().includes(term) || o.id === this.choice);
    }

    get rows() {
        return this.matches.slice(0, LIMIT).map((o) => {
            const current = o.id === this.currentOwnerId;
            const selected = o.id === this.choice;
            return {
                ...o,
                current,
                selected,
                initials: o.isQueue ? 'Q' : o.label.split(' ').filter(Boolean).slice(0, 2).map((p) => p[0].toUpperCase()).join(''),
                cls: 'owner-row' + (selected ? ' owner-row-selected' : '') + (current ? ' owner-row-current' : ''),
                avatarCls: 'owner-avatar' + (o.isQueue ? ' owner-avatar-queue' : '')
            };
        });
    }

    get hiddenCount() {
        return Math.max(0, this.matches.length - LIMIT);
    }

    get moreText() {
        const n = this.hiddenCount;
        return (n === 1 ? t('oneMore') : t('manyMore', { n })) + t('narrow');
    }

    get noMatch() {
        return !this.loading && this.options.length > 0 && this.matches.length === 0;
    }

    get noMatchText() {
        return t('noMatch', { term: this.search });
    }

    get chosen() {
        return this.options.find((o) => o.id === this.choice);
    }

    get footNote() {
        return this.chosen ? t('newOwner', { name: this.chosen.label }) : t('pickOwner');
    }

    get saveDisabled() {
        return this.saving || !this.choice;
    }

    get saveLabel() {
        return this.saving ? t('saving') : t('changeOwner');
    }

    pick(event) {
        const id = event.currentTarget.dataset.id;
        if (id !== this.currentOwnerId) this.choice = id;
    }

    async save() {
        this.saving = true;
        this.errorMessage = undefined;
        try {
            const result = await changeOwner({ recordId: this.recordId, ownerId: this.choice, note: this.note });
            if (result.success) {
                this.close({ saved: true, message: result.message });
            } else {
                this.errorMessage = result.message;
            }
        } catch (e) {
            this.errorMessage = e?.body?.message || e?.message || t('notChanged');
        } finally {
            this.saving = false;
        }
    }

    cancel() {
        this.close();
    }
}