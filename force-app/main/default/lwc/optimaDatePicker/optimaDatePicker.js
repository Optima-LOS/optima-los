import { LightningElement, api } from 'lwc';

const MONTHS = {
    en: ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'],
    es: ['Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio', 'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre']
};
const WEEKDAYS = {
    en: ['Su', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa'],
    es: ['Do', 'Lu', 'Ma', 'Mi', 'Ju', 'Vi', 'Sá']
};
const TEXT = {
    en: { placeholder: 'dd/mm/yyyy', open: 'Open calendar', previous: 'Previous month', next: 'Next month', month: 'Month', year: 'Year', clear: 'Clear', close: 'Close' },
    es: { placeholder: 'dd/mm/aaaa', open: 'Abrir calendario', previous: 'Mes anterior', next: 'Mes siguiente', month: 'Mes', year: 'Año', clear: 'Borrar', close: 'Cerrar' }
};

const pad = (n) => String(n).padStart(2, '0');
const toIso = (y, m, d) => `${y}-${pad(m + 1)}-${pad(d)}`;

/** { y, m (0-11), d } from yyyy-mm-dd, or null. */
function parseIso(value) {
    const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value || '');
    if (!match) {
        return null;
    }
    const y = Number(match[1]);
    const m = Number(match[2]) - 1;
    const d = Number(match[3]);
    const date = new Date(y, m, d);
    return date.getFullYear() === y && date.getMonth() === m && date.getDate() === d ? { y, m, d } : null;
}

/**
 * Date field in the Optima style: type dd/mm/yyyy, or pick from a calendar with month and year lists.
 * The value is ISO (yyyy-mm-dd); min / max (ISO) limit both the typing and the calendar.
 * Fires `change` when the value changes; the parent reads `value`.
 */
export default class OptimaDatePicker extends LightningElement {
    @api inputId;
    @api label;
    @api min;
    @api max;
    @api lang = 'en';
    @api invalid = false;

    text = '';
    open = false;
    viewYear;
    viewMonth;
    _value = '';

    @api
    get value() {
        return this._value;
    }

    set value(v) {
        this._value = v || '';
        const parts = parseIso(this._value);
        // A date that is still being typed has no value yet: keep what the customer typed.
        if (parts) {
            this.text = `${pad(parts.d)}/${pad(parts.m + 1)}/${parts.y}`;
        }
    }

    disconnectedCallback() {
        this.stopOutsideClose();
    }

    get t() {
        return TEXT[this.lang === 'es' ? 'es' : 'en'];
    }

    get inputClass() {
        return this.invalid ? 'o-input date-input invalid' : 'o-input date-input';
    }

    get minParts() {
        return parseIso(this.min) || { y: new Date().getFullYear() - 100, m: 0, d: 1 };
    }

    get maxParts() {
        const today = new Date();
        return parseIso(this.max) || { y: today.getFullYear(), m: today.getMonth(), d: today.getDate() };
    }

    get expanded() {
        return this.open ? 'true' : 'false';
    }

    // ------------------------------------------------------------------ typing

    handleTyping(event) {
        const digits = event.target.value.replace(/\D/g, '').slice(0, 8);
        let masked = digits;
        if (digits.length > 4) {
            masked = `${digits.slice(0, 2)}/${digits.slice(2, 4)}/${digits.slice(4)}`;
        } else if (digits.length > 2) {
            masked = `${digits.slice(0, 2)}/${digits.slice(2)}`;
        }
        event.target.value = masked;
        this.text = masked;
        let iso = '';
        if (digits.length === 8) {
            const candidate = `${digits.slice(4)}-${digits.slice(2, 4)}-${digits.slice(0, 2)}`;
            iso = parseIso(candidate) ? candidate : '';
        }
        this.commit(iso, false);
    }

    // ------------------------------------------------------------------ calendar

    toggle() {
        if (this.open) {
            this.close();
            return;
        }
        const start = parseIso(this._value) || this.maxParts;
        this.viewYear = start.y;
        this.viewMonth = start.m;
        this.open = true;
        this.startOutsideClose();
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        requestAnimationFrame(() => {
            const target = this.template.querySelector('.day.selected') || this.template.querySelector('.month-select');
            if (target) {
                target.focus();
            }
        });
    }

    close() {
        this.open = false;
        this.stopOutsideClose();
    }

    get monthOptions() {
        const names = MONTHS[this.lang === 'es' ? 'es' : 'en'];
        const min = this.minParts;
        const max = this.maxParts;
        return names.map((label, index) => ({
            value: String(index),
            label,
            selected: index === this.viewMonth,
            disabled: (this.viewYear === min.y && index < min.m) || (this.viewYear === max.y && index > max.m)
        }));
    }

    get yearOptions() {
        const years = [];
        for (let y = this.maxParts.y; y >= this.minParts.y; y--) {
            years.push({ value: String(y), label: String(y), selected: y === this.viewYear });
        }
        return years;
    }

    get weekdays() {
        return WEEKDAYS[this.lang === 'es' ? 'es' : 'en'].map((label) => ({ key: label, label }));
    }

    get weeks() {
        const first = new Date(this.viewYear, this.viewMonth, 1).getDay();
        const days = new Date(this.viewYear, this.viewMonth + 1, 0).getDate();
        const min = this.min || toIso(this.minParts.y, this.minParts.m, this.minParts.d);
        const max = this.max || toIso(this.maxParts.y, this.maxParts.m, this.maxParts.d);
        const blank = (key) => ({ key, label: '', disabled: true, selected: 'false', cssClass: 'day blank' });
        const cells = [];
        for (let i = 0; i < first; i++) {
            cells.push(blank(`blank-${i}`));
        }
        for (let d = 1; d <= days; d++) {
            const iso = toIso(this.viewYear, this.viewMonth, d);
            const selected = iso === this._value;
            const disabled = iso < min || iso > max;
            cells.push({
                key: iso,
                iso,
                label: d,
                disabled,
                selected: selected ? 'true' : 'false',
                cssClass: ['day', selected ? 'selected' : '', disabled ? 'disabled' : ''].join(' ').trim()
            });
        }
        while (cells.length % 7) {
            cells.push(blank(`end-${cells.length}`));
        }
        const weeks = [];
        for (let i = 0; i < cells.length; i += 7) {
            weeks.push({ key: `week-${i}`, days: cells.slice(i, i + 7) });
        }
        return weeks;
    }

    get previousDisabled() {
        const min = this.minParts;
        return this.viewYear < min.y || (this.viewYear === min.y && this.viewMonth <= min.m);
    }

    get nextDisabled() {
        const max = this.maxParts;
        return this.viewYear > max.y || (this.viewYear === max.y && this.viewMonth >= max.m);
    }

    handleMonth(event) {
        this.viewMonth = Number(event.target.value);
    }

    handleYear(event) {
        this.viewYear = Number(event.target.value);
        // Keep the month inside the allowed range of the new year.
        const min = this.minParts;
        const max = this.maxParts;
        if (this.viewYear === max.y && this.viewMonth > max.m) {
            this.viewMonth = max.m;
        } else if (this.viewYear === min.y && this.viewMonth < min.m) {
            this.viewMonth = min.m;
        }
    }

    previous() {
        if (this.previousDisabled) {
            return;
        }
        if (this.viewMonth === 0) {
            this.viewMonth = 11;
            this.viewYear -= 1;
        } else {
            this.viewMonth -= 1;
        }
    }

    next() {
        if (this.nextDisabled) {
            return;
        }
        if (this.viewMonth === 11) {
            this.viewMonth = 0;
            this.viewYear += 1;
        } else {
            this.viewMonth += 1;
        }
    }

    pick(event) {
        const iso = event.currentTarget.dataset.iso;
        if (!iso) {
            return;
        }
        this.commit(iso, true);
        this.close();
        this.focusInput();
    }

    clear() {
        this.text = '';
        this.commit('', true);
        this.close();
        this.focusInput();
    }

    handleKeydown(event) {
        if (event.key === 'Escape') {
            event.stopPropagation();
            this.close();
            this.focusInput();
        }
    }

    // ------------------------------------------------------------------ helpers

    commit(iso, updateText) {
        if (updateText) {
            const parts = parseIso(iso);
            this.text = parts ? `${pad(parts.d)}/${pad(parts.m + 1)}/${parts.y}` : '';
        }
        if (iso === this._value) {
            return;
        }
        this._value = iso;
        this.dispatchEvent(new CustomEvent('change', { detail: { value: iso } }));
    }

    focusInput() {
        const input = this.template.querySelector('input');
        if (input) {
            input.focus();
        }
    }

    /** Clicks inside the picker (including the one that opens it) reach this before the window listener. */
    handleInsideClick() {
        this.clickedInside = true;
    }

    // Comparing nodes from event.composedPath() is unreliable under Lightning Web Security (wrapped nodes),
    // so an inside click is recognised by the flag set just above instead.
    startOutsideClose() {
        if (this.outsideClose) {
            return;
        }
        this.outsideClose = () => {
            if (this.clickedInside) {
                this.clickedInside = false;
                return;
            }
            this.close();
        };
        window.addEventListener('click', this.outsideClose);
    }

    stopOutsideClose() {
        if (this.outsideClose) {
            window.removeEventListener('click', this.outsideClose);
            this.outsideClose = null;
        }
    }
}