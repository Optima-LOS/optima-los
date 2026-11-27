import { LightningElement, api } from 'lwc';
import getHistory from '@salesforce/apex/OptimaApplicationRecordController.getHistory';
import { makeT, valueLabel, isSpanish } from 'c/optimaLosI18n';
import LABELS from './labels';

const t = makeT(LABELS);
const L = isSpanish ? { ...LABELS.en, ...LABELS.es } : LABELS.en;
const STEP_ES = { personal: 'datos personales', documents: 'documentos', review: 'revisión' };
const LOCAL_ES = { true: 'Sí', false: 'No', Expired: 'Vencido', Locked: 'Bloqueado' };
// Spanish users see stored values (statuses, picklists, steps) translated; free text passes through unchanged.
const displayValue = (field, v) => {
    if (!isSpanish || v == null || v === '') return v;
    if (field === 'Current_Step__c' && STEP_ES[v]) return STEP_ES[v];
    if (LOCAL_ES[v] != null) return LOCAL_ES[v];
    return valueLabel(v);
};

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

    get L() {
        return L;
    }

    get viewAllLabel() {
        return t('viewAll', { count: this.changes.length });
    }

    connectedCallback() {
        getHistory({ recordId: this.recordId })
            .then((result) => {
                this.changes = result || [];
            })
            .catch((e) => {
                this.errorMessage = e?.body?.message || t('loadError');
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
                fieldLabel: c.field === 'created' ? t('recordCreated') : c.fieldLabel,
                hasValues: c.field !== 'created',
                oldText: c.field === 'created' ? '' : displayValue(c.field, c.oldValue) || '—',
                newText: c.field === 'created' ? '' : displayValue(c.field, c.newValue) || '—'
            };
        });
    }

    showAll() {
        this.showingAll = true;
    }
}