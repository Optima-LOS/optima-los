import { LightningElement, api } from 'lwc';
import getEmails from '@salesforce/apex/OptimaApplicationRecordController.getEmails';
import getEmailBody from '@salesforce/apex/OptimaApplicationRecordController.getEmailBody';
import { makeT, isSpanish } from 'c/optimaLosI18n';
import LABELS from './labels';

const t = makeT(LABELS);
const L = isSpanish ? { ...LABELS.en, ...LABELS.es } : LABELS.en;
const PAGE = 5;

// Emails sent for the application, each expandable to the real HTML email in a sandboxed frame
// (the standard Activity timeline only shows the plain-text body).
export default class OptimaApplicationEmails extends LightningElement {
    @api recordId;
    emails = [];
    bodies = {};
    openId;
    loaded = false;
    showingAll = false;
    errorMessage;

    get L() {
        return L;
    }

    connectedCallback() {
        getEmails({ recordId: this.recordId })
            .then((result) => {
                this.emails = result || [];
            })
            .catch((e) => {
                this.errorMessage = e?.body?.message || t('loadError');
            })
            .finally(() => {
                this.loaded = true;
            });
    }

    get hasEmails() {
        return this.emails.length > 0;
    }

    get countLabel() {
        return this.hasEmails ? String(this.emails.length) : '';
    }

    get canShowMore() {
        return !this.showingAll && this.emails.length > PAGE;
    }

    get viewAllLabel() {
        return t('viewAll', { count: this.emails.length });
    }

    get visibleEmails() {
        const list = this.showingAll ? this.emails : this.emails.slice(0, PAGE);
        return list.map((e) => {
            const open = e.id === this.openId;
            const body = this.bodies[e.id];
            return {
                ...e,
                subjectText: e.subject || L.noSubject,
                open,
                rowClass: open ? 'mail-row open' : 'mail-row',
                chevron: open ? 'utility:chevrondown' : 'utility:chevronright',
                bodyLoaded: body !== undefined
            };
        });
    }

    // Templates may not bind srcdoc, so the open email's HTML is written into its frame after render.
    renderedCallback() {
        const frame = this.template.querySelector('iframe.mail-frame');
        if (frame && frame.dataset.loaded !== frame.dataset.id) {
            frame.srcdoc = this.bodies[frame.dataset.id] || '';
            frame.dataset.loaded = frame.dataset.id;
        }
    }

    toggle(event) {
        const id = event.currentTarget.dataset.id;
        this.openId = this.openId === id ? null : id;
        if (this.openId && this.bodies[id] === undefined) {
            getEmailBody({ emailId: id })
                .then((html) => {
                    this.bodies = { ...this.bodies, [id]: html || '' };
                })
                .catch((e) => {
                    this.errorMessage = e?.body?.message || t('loadError');
                });
        }
    }

    showAll() {
        this.showingAll = true;
    }
}
