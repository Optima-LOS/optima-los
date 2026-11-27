import { LightningElement, api } from 'lwc';
import { getSpanishVoice, ES_VOICE_LATAM } from 'c/optimaI18n';

const OPTI_ROLES = ['Chatbot', 'Agent'];
const SPANISH = /[¿¡ñ]|\b(el|la|los|las|de|del|que|para|por|con|una|préstamo|préstamos|tasa|cuota|usted|puede|hola|gracias)\b/i;
// "Latin American Spanish" voice: Latin America (419), then US Spanish (the neutral Latin American voice
// most browsers ship), then Mexico, then any other Latin American country. Spain (es-ES) is never used.
const LATAM_CODES = [
    'es-419', 'es-us', 'es-mx', 'es-co', 'es-ar', 'es-cl', 'es-pe', 'es-ve', 'es-ec', 'es-gt', 'es-cu',
    'es-bo', 'es-do', 'es-hn', 'es-py', 'es-sv', 'es-ni', 'es-cr', 'es-pa', 'es-pr', 'es-uy'
];

function voiceCode(voice) {
    return String(voice.lang || '').toLowerCase().replace(/_/g, '-');
}

/** The best Latin American Spanish voice this browser has, or null if it has none. */
function latinAmericanVoice(voices) {
    for (const code of LATAM_CODES) {
        const matches = voices.filter((v) => voiceCode(v) === code || voiceCode(v).startsWith(code + '-'));
        if (matches.length) {
            return matches.find((v) => /natural|neural|google|premium|enhanced/i.test(v.name || '')) || matches[0];
        }
    }
    return null;
}

// Chrome loads its voices a moment after the page opens; until then getVoices() is empty and the
// browser would read with its default voice. Wait (briefly) for the list before choosing a voice.
const VOICE_WAIT_MS = 1500;

function whenVoicesReady(synth) {
    const voices = synth.getVoices();
    if (voices.length) {
        return Promise.resolve(voices);
    }
    return new Promise((resolve) => {
        let done = false;
        const finish = () => {
            if (done) {
                return;
            }
            done = true;
            try {
                synth.removeEventListener('voiceschanged', finish);
            } catch (e) {
                // ignore
            }
            resolve(synth.getVoices());
        };
        try {
            synth.addEventListener('voiceschanged', finish);
        } catch (e) {
            // older browsers: the timer below still finishes the wait
        }
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        setTimeout(finish, VOICE_WAIT_MS);
    });
}

/**
 * Text message bubble for the Opti website chat (Enhanced Web Chat custom UI component).
 * Looks like the standard bubble, and adds a speaker button on Opti's replies that reads them aloud
 * with the browser's own voice (English or Spanish).
 */
export default class OptimaVoiceBubble extends LightningElement {
    @api configuration;
    @api conversationEntry;

    speaking = false;
    request = 0;

    get role() {
        return this.conversationEntry?.sender?.role;
    }

    get isOpti() {
        return OPTI_ROLES.includes(this.role);
    }

    get text() {
        try {
            const payload = JSON.parse(this.conversationEntry.entryPayload);
            return payload?.abstractMessage?.staticContent?.text ?? '';
        } catch (e) {
            return '';
        }
    }

    get bubbleClass() {
        return 'bubble ' + (this.isOpti ? 'opti' : 'customer');
    }

    get rowClass() {
        return 'row ' + (this.isOpti ? 'row-opti' : 'row-customer');
    }

    /** The text as safe HTML: **bold**, [label](url), bare links and line breaks. */
    get html() {
        let s = this.text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
        s = s.replace(/\[([^\]]+)\]\((https?:\/\/[^)\s]+)\)/g, '<a href="$2" target="_blank" rel="noopener">$1</a>');
        s = s.replace(/(^|[\s(])(https?:\/\/[^\s<)]+)/g, '$1<a href="$2" target="_blank" rel="noopener">$2</a>');
        s = s.replace(/\*\*([^*]+)\*\*/g, '<b>$1</b>');
        return s.replace(/\n/g, '<br>');
    }

    get canSpeak() {
        return this.isOpti && !!this.text && typeof window !== 'undefined' && 'speechSynthesis' in window;
    }

    get speakLabel() {
        return this.speaking ? 'Stop reading' : 'Read aloud';
    }

    get speakClass() {
        return 'speak' + (this.speaking ? ' speaking' : '');
    }

    /** What is read aloud: no links, markdown or emojis. */
    get spokenText() {
        return this.text
            .replace(/\[([^\]]+)\]\([^)]+\)/g, '$1')
            .replace(/https?:\/\/\S+/g, '')
            .replace(/[*_#`>]/g, '')
            .replace(/[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE0F}]/gu, '')
            .replace(/\s+/g, ' ')
            .trim();
    }

    connectedCallback() {
        // Ask for the voice list early so it is ready by the time the speaker is clicked.
        try {
            if (typeof window !== 'undefined' && 'speechSynthesis' in window) {
                window.speechSynthesis.getVoices();
            }
        } catch (e) {
            // ignore
        }
    }

    handleSpeak() {
        const synth = window.speechSynthesis;
        if (this.speaking) {
            synth.cancel();
            this.speaking = false;
            this.request += 1; // a click during the voice wait cancels it
            return;
        }
        synth.cancel();
        this.speaking = true;
        const request = ++this.request;
        whenVoicesReady(synth).then((voices) => {
            if (this.speaking && request === this.request) {
                this.speak(synth, voices);
            }
        });
    }

    speak(synth, voices) {
        const utterance = new SpeechSynthesisUtterance(this.spokenText);
        const lang = SPANISH.test(this.text) ? 'es' : 'en';
        utterance.lang = lang === 'es' ? 'es-US' : 'en-US';
        // Latin American Spanish chosen in the header: use a Latin American voice when the browser has one.
        const latam = lang === 'es' && getSpanishVoice() === ES_VOICE_LATAM ? latinAmericanVoice(voices) : null;
        if (latam) {
            utterance.voice = latam;
            utterance.lang = voiceCode(latam);
        } else {
            // Normal Spanish and English: the original behaviour, unchanged.
            const voice = voices.find((v) => v.lang && v.lang.toLowerCase().startsWith(lang));
            if (voice) {
                utterance.voice = voice;
            }
        }
        utterance.onend = () => {
            this.speaking = false;
        };
        utterance.onerror = () => {
            this.speaking = false;
        };
        synth.speak(utterance);
    }

    disconnectedCallback() {
        if (this.speaking) {
            window.speechSynthesis.cancel();
        }
    }
}