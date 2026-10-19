import { LightningElement, api } from 'lwc';
import getHistory from '@salesforce/apex/OptimaApplicationRecordController.getHistory';

const PAGE = 10;

// Icon per kind of field, so the timeline is scannable.
function iconFor(field) {
    if (field === 'Status__c') return ['utility:routing_offline', 'tl-icon tl-navy'];
    if (field === 'created') return ['utility:add', 'tl-icon tl-green'];
    if (/Amount|Deposit/.test(field)) return ['utility:currency', 'tl-icon tl-green'];
    if (/Date|Sent|Expires/.test(field)) return ['utility:event', 'tl-icon tl-sky'];
    if (/Step/.test(field)) return ['utility:steps', 'tl-icon tl-sky'];
    return ['utility:edit', 'tl-icon tl-grey'];
}

export default class OptimaApplicationHistory extends LightningElement {
    @api recordId;
    changes = [];
    loaded = false;
    showingAll = false;
    errorMessage;

    connectedCallback() {
        getHistory({ recordId: this.recordId })
            .then((result) => {
                this.changes = result || [];
            })
            .catch((e) => {
                this.errorMessage = e?.body?.message || 'Could not load the history.';
            })
            .finally(() => {
                this.loaded = true;
            });
    }

    get hasChanges() {
        return this.changes.length > 0;
    }

    get countLabel() {
        return this.hasChanges ? String(this.changes.length) : '';
    }

    get canShowMore() {
        return !this.showingAll && this.changes.length > PAGE;
    }

    get visibleChanges() {
        const list = this.showingAll ? this.changes : this.changes.slice(0, PAGE);
        return list.map((c) => {
            const [icon, iconClass] = iconFor(c.field);
            return {
                ...c,
                icon,
                iconClass,
                hasValues: c.field !== 'created',
                oldText: c.field === 'created' ? '' : c.oldValue || '—',
                newText: c.field === 'created' ? '' : c.newValue || '—'
            };
        });
    }

    showAll() {
        this.showingAll = true;
    }
}