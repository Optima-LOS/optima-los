import { LightningElement, api } from 'lwc';
import getEmails from '@salesforce/apex/OptimaApplicationRecordController.getEmails';
import getEmailBody from '@salesforce/apex/OptimaApplicationRecordController.getEmailBody';
import { makeT, isSpanish } from 'c/optimaLosI18n';
import LABELS from './labels';

const t = makeT(LABELS);
const L = isSpanish ? { ...LABELS.en, ...LABELS.es } : LABELS.en;
const PAGE = 5;
// Hidden for now: the standard Activity timeline is enough. Set to true to show the Emails card again.
const ENABLED = false;

function bodyContent(html) {
    const match = /<body([^>]*)>([\s\S]*?)<\/body>/i.exec(html);
    if (!match) return html;
    const style = /style\s*=\s*"([^"]*)"/i.exec(match[1]);
    return `<div style="${style ? style[1] : ''}">${match[2]}</div>`;
}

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

    get enabled() {
        return ENABLED;
    }

    connectedCallback() {
        if (!ENABLED) return;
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

    // The open email's HTML is written in after render (LWS blocks iframe srcdoc and sanitizes innerHTML).
    // Only the <body> content is kept, wrapped in a div that carries the body's own background style.
    renderedCallback() {
        const frame = this.template.querySelector('.mail-frame');
        if (frame && frame.dataset.loaded !== frame.dataset.id) {
            frame.innerHTML = bodyContent(this.bodies[frame.dataset.id] || '');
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