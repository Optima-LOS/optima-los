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
    en: {
        placeholder: 'dd/mm/yyyy', open: 'Open calendar', previous: 'Previous month', next: 'Next month', month: 'Month', year: 'Year',
        clear: 'Clear', close: 'Close', invalid: 'Enter a valid date of birth (dd/mm/yyyy).'
    },
    es: {
        placeholder: 'dd/mm/aaaa', open: 'Abrir calendario', previous: 'Mes anterior', next: 'Mes siguiente', month: 'Mes', year: 'Año',
        clear: 'Borrar', close: 'Cerrar', invalid: 'Ingresa una fecha de nacimiento válida (dd/mm/aaaa).'
    }
};

const pad = (n) => String(n).padStart(2, '0');
const toIso = (y, m, d) => `${y}-${pad(m + 1)}-${pad(d)}`;

/**
 * Digits a dd/mm/yyyy date can actually have, typed one by one: a day of 01-31 and a month of 01-12
 * (a first digit that can only start a one-digit day or month gets a leading 0) and a year starting with 1 or 2.
 */
function plausibleDigits(raw) {
    const out = [];
    for (const ch of raw.replace(/\D/g, '')) {
        const pos = out.length;
        if (pos === 0) {
            out.push(...(ch > '3' ? ['0', ch] : [ch]));
        } else if (pos === 1) {
            if ((out[0] === '3' && ch > '1') || (out[0] === '0' && ch === '0')) {
                continue;
            }
            out.push(ch);
        } else if (pos === 2) {
            out.push(...(ch > '1' ? ['0', ch] : [ch]));
        } else if (pos === 3) {
            if ((out[2] === '1' && ch > '2') || (out[2] === '0' && ch === '0')) {
                continue;
            }
            out.push(ch);
        } else if (pos === 4) {
            if (ch !== '1' && ch !== '2') {
                continue;
            }
            out.push(ch);
        } else {
            out.push(ch);
        }
        if (out.length >= 8) {
            break;
        }
    }
    return out.slice(0, 8).join('');
}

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
    isInvalid = false;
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
        // Deleting keeps the digits as they are, so a leading 0 that was added can be removed again.
        const deleting = typeof event.inputType === 'string' && event.inputType.startsWith('delete');
        const digits = deleting ? event.target.value.replace(/\D/g, '').slice(0, 8) : plausibleDigits(event.target.value);
        let masked = digits;
        if (digits.length > 4) {
            masked = `${digits.slice(0, 2)}/${digits.slice(2, 4)}/${digits.slice(4)}`;
        } else if (digits.length > 2) {
            masked = `${digits.slice(0, 2)}/${digits.slice(2)}`;
        }
        event.target.value = masked;
        this.text = masked;
        if (digits.length < 8) {
            this.commit('', false, false);
            return;
        }
        const candidate = `${digits.slice(4)}-${digits.slice(2, 4)}-${digits.slice(0, 2)}`;
        this.commit(this.isPossible(candidate) ? candidate : '', false, !this.isPossible(candidate));
    }

    /** An unfinished date is invalid once the customer leaves the field. */
    handleBlur() {
        if (this.text && !this._value) {
            this.commit('', false, true);
        }
    }

    /** A real calendar date, not in the future and not before the earliest allowed date. Too recent = age rule (parent). */
    isPossible(iso) {
        if (!parseIso(iso)) {
            return false;
        }
        const now = new Date();
        const today = toIso(now.getFullYear(), now.getMonth(), now.getDate());
        const earliest = this.min || toIso(this.minParts.y, this.minParts.m, this.minParts.d);
        return iso <= today && iso >= earliest;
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
        this.mode = 'days';
        this.open = true;
        this.startOutsideClose();
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        requestAnimationFrame(() => {
            const target = this.template.querySelector('.day.selected') || this.template.querySelector('.year-btn');
            if (target) {
                target.focus();
            }
        });
    }

    close() {
        this.open = false;
        this.mode = 'days';
        this.stopOutsideClose();
    }

    // Month and year are chosen from lists drawn inside the calendar. Native <select> lists open outside the
    // pop-up, where choosing an option could count as a click outside and close the calendar.
    mode = 'days';

    get isMonths() {
        return this.mode === 'months';
    }

    get isYears() {
        return this.mode === 'years';
    }

    get isDays() {
        return this.mode === 'days';
    }

    get monthLabel() {
        return MONTHS[this.lang === 'es' ? 'es' : 'en'][this.viewMonth];
    }

    get monthsExpanded() {
        return this.isMonths ? 'true' : 'false';
    }

    get yearsExpanded() {
        return this.isYears ? 'true' : 'false';
    }

    get monthOptions() {
        const names = MONTHS[this.lang === 'es' ? 'es' : 'en'];
        const min = this.minParts;
        const max = this.maxParts;
        return names.map((label, index) => {
            const selected = index === this.viewMonth;
            return {
                value: String(index),
                label,
                selected: selected ? 'true' : 'false',
                disabled: (this.viewYear === min.y && index < min.m) || (this.viewYear === max.y && index > max.m),
                cssClass: selected ? 'choice selected' : 'choice'
            };
        });
    }

    get yearOptions() {
        const years = [];
        for (let y = this.maxParts.y; y >= this.minParts.y; y--) {
            const selected = y === this.viewYear;
            years.push({ value: String(y), label: String(y), selected: selected ? 'true' : 'false', cssClass: selected ? 'choice selected' : 'choice' });
        }
        return years;
    }

    toggleMonths() {
        this.mode = this.isMonths ? 'days' : 'months';
    }

    toggleYears() {
        this.mode = this.isYears ? 'days' : 'years';
        if (this.isYears) {
            // Bring the current year into view inside the list (not the page).
            // eslint-disable-next-line @lwc/lwc/no-async-operation
            requestAnimationFrame(() => {
                const list = this.template.querySelector('.years');
                const current = this.template.querySelector('.years .selected');
                if (list && current) {
                    list.scrollTop = current.offsetTop - list.clientHeight / 2 + current.clientHeight / 2;
                    current.focus({ preventScroll: true });
                }
            });
        }
    }

    pickMonth(event) {
        this.viewMonth = Number(event.currentTarget.dataset.value);
        this.mode = 'days';
    }

    /** Birth dates are usually picked year first: after the year, show the months. */
    pickYear(event) {
        this.viewYear = Number(event.currentTarget.dataset.value);
        this.clampMonth();
        this.mode = 'months';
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

    /** Keeps the month inside the allowed range of the year on show. */
    clampMonth() {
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

    /**
     * Updates the value and tells the parent. `invalid` means the typed text is not a usable date: the value is
     * empty and the detail carries the message to show (in the picker's language).
     */
    commit(iso, updateText, invalid = false) {
        if (updateText) {
            const parts = parseIso(iso);
            this.text = parts ? `${pad(parts.d)}/${pad(parts.m + 1)}/${parts.y}` : '';
        }
        if (iso === this._value && invalid === this.isInvalid) {
            return;
        }
        this._value = iso;
        this.isInvalid = invalid;
        this.dispatchEvent(new CustomEvent('change', { detail: { value: iso, invalid, message: invalid ? this.t.invalid : null } }));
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