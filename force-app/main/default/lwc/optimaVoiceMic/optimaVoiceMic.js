import { LightningElement } from 'lwc';
import { getLang, subscribe } from 'c/optimaI18n';

const TEXT = {
    en: {
        talk: 'Ask Olivia by voice',
        stop: 'Stop listening',
        listening: 'Listening…',
        sending: 'Sending to Olivia…',
        denied: 'Please allow the microphone to talk to Olivia.',
        noSpeech: "I didn't hear anything. Tap the mic and try again.",
        noChat: 'Olivia is not ready yet. Please try again in a moment.',
        failed: "Sorry, that didn't work. Please type your question in the chat."
    },
    es: {
        talk: 'Pregúntale a Olivia por voz',
        stop: 'Dejar de escuchar',
        listening: 'Escuchando…',
        sending: 'Enviando a Olivia…',
        denied: 'Permite el micrófono para hablar con Olivia.',
        noSpeech: 'No escuché nada. Toca el micrófono e inténtalo de nuevo.',
        noChat: 'Olivia aún no está lista. Inténtalo de nuevo en un momento.',
        failed: 'Lo siento, no funcionó. Escribe tu pregunta en el chat.'
    }
};
const RECOGNITION_LANG = { en: 'en-US', es: 'es-SV' };
const SEND_TRIES = 8;
const SEND_WAIT_MS = 1000;

/**
 * Microphone docked on the Olivia chat window (Optima website). Turns speech into text with the browser's
 * speech recognition and sends it into the Olivia chat as the customer (Enhanced Web Chat utilAPI.sendTextMessage).
 * Shown only while the chat window is open, in browsers with speech recognition (Chrome, Edge, Safari).
 */
export default class OptimaVoiceMic extends LightningElement {
    lang = getLang();
    listening = false;
    status = '';
    chatOpen = false;
    recognition;
    finalText = '';
    unsubscribe;
    statusTimer;

    get supported() {
        return typeof window !== 'undefined' && !!(window.SpeechRecognition || window.webkitSpeechRecognition);
    }

    get showMic() {
        return this.supported && this.chatOpen;
    }

    get t() {
        return TEXT[this.lang] || TEXT.en;
    }

    get label() {
        return this.listening ? this.t.stop : this.t.talk;
    }

    get micClass() {
        return 'mic' + (this.listening ? ' listening' : '') + (this.chatOpen ? ' chat-open' : '');
    }

    get statusClass() {
        return 'status' + (this.chatOpen ? ' chat-open' : '');
    }

    connectedCallback() {
        this.unsubscribe = subscribe((lang) => {
            this.lang = lang;
        });
        this.onMax = () => {
            this.chatOpen = true;
        };
        this.onMin = () => {
            this.chatOpen = false;
            // The mic is hidden while the chat is minimised, so stop listening too.
            if (this.listening) {
                this.recognition.abort();
            }
            this.showStatus('', 0);
        };
        window.addEventListener('onEmbeddedMessagingWindowMaximized', this.onMax);
        window.addEventListener('onEmbeddedMessagingWindowMinimized', this.onMin);
        window.addEventListener('onEmbeddedMessagingWindowClosed', this.onMin);
    }

    disconnectedCallback() {
        if (this.unsubscribe) {
            this.unsubscribe();
        }
        window.removeEventListener('onEmbeddedMessagingWindowMaximized', this.onMax);
        window.removeEventListener('onEmbeddedMessagingWindowMinimized', this.onMin);
        window.removeEventListener('onEmbeddedMessagingWindowClosed', this.onMin);
        if (this.recognition) {
            this.recognition.abort();
        }
    }

    handleClick() {
        if (this.listening) {
            this.recognition.stop();
            return;
        }
        this.start();
    }

    start() {
        const Recognition = window.SpeechRecognition || window.webkitSpeechRecognition;
        const recognition = new Recognition();
        recognition.lang = RECOGNITION_LANG[this.lang] || 'en-US';
        recognition.interimResults = true;
        recognition.continuous = false;
        recognition.maxAlternatives = 1;
        this.finalText = '';

        recognition.onresult = (event) => {
            let interim = '';
            for (let i = event.resultIndex; i < event.results.length; i++) {
                const piece = event.results[i][0].transcript;
                if (event.results[i].isFinal) {
                    this.finalText += piece;
                } else {
                    interim += piece;
                }
            }
            this.showStatus((this.finalText + interim).trim() || this.t.listening, 0);
        };
        recognition.onerror = (event) => {
            this.listening = false;
            if (event.error === 'not-allowed' || event.error === 'service-not-allowed') {
                this.showStatus(this.t.denied);
            } else if (event.error === 'no-speech') {
                this.showStatus(this.t.noSpeech);
            } else if (event.error !== 'aborted') {
                this.showStatus(this.t.failed);
            }
        };
        recognition.onend = () => {
            this.listening = false;
            const text = this.finalText.trim();
            if (text) {
                this.send(text);
            } else if (this.status === this.t.listening) {
                this.showStatus(this.t.noSpeech);
            }
        };

        this.recognition = recognition;
        this.listening = true;
        this.showStatus(this.t.listening, 0);
        try {
            recognition.start();
        } catch (e) {
            this.listening = false;
            this.showStatus(this.t.failed);
        }
    }

    async send(text) {
        this.showStatus('“' + text + '” · ' + this.t.sending, 0);
        const chat = window.embeddedservice_bootstrap;
        if (!chat || !chat.utilAPI) {
            // Lightning Web Security hides the chat API from components: ask the page script (site head markup).
            const result = await this.sendThroughPage(text);
            if (result.ok) {
                this.showStatus('', 0);
            } else {
                // eslint-disable-next-line no-console
                console.warn('Optima voice: not sent to Olivia chat:', result.error);
                this.showStatus(result.error === 'chat not loaded' ? this.t.noChat : this.t.failed);
            }
            return;
        }
        try {
            await chat.utilAPI.launchChat();
        } catch (e) {
            // Already open, or opening: the send below retries until the conversation is ready.
        }
        for (let attempt = 1; attempt <= SEND_TRIES; attempt++) {
            try {
                // eslint-disable-next-line no-await-in-loop
                await chat.utilAPI.sendTextMessage(text);
                this.showStatus('', 0);
                return;
            } catch (e) {
                // eslint-disable-next-line no-await-in-loop, @lwc/lwc/no-async-operation
                await new Promise((resolve) => setTimeout(resolve, SEND_WAIT_MS));
            }
        }
        this.showStatus(this.t.failed);
    }

    /** Sends through the page script: 'optimavoicesend' out, 'optimavoiceresult' back (JSON strings). */
    sendThroughPage(text) {
        const id = String(Date.now()) + Math.random().toString(36).slice(2);
        return new Promise((resolve) => {
            let answered = false;
            const finish = (result) => {
                if (!answered) {
                    answered = true;
                    document.removeEventListener('optimavoiceresult', onResult);
                    resolve(result);
                }
            };
            const onResult = (event) => {
                try {
                    const result = JSON.parse(event.detail);
                    if (result.id === id) {
                        finish(result);
                    }
                } catch (e) {
                    // not ours
                }
            };
            document.addEventListener('optimavoiceresult', onResult);
            document.dispatchEvent(new CustomEvent('optimavoicesend', { detail: JSON.stringify({ id, text }) }));
            // The page script retries for up to ~8 s; no answer at all means the script is not on the page.
            // eslint-disable-next-line @lwc/lwc/no-async-operation
            setTimeout(() => finish({ ok: false, error: 'page script did not answer' }), 15000);
        });
    }

    showStatus(message, hideAfterMs = 5000) {
        this.status = message;
        clearTimeout(this.statusTimer);
        if (message && hideAfterMs) {
            // eslint-disable-next-line @lwc/lwc/no-async-operation
            this.statusTimer = setTimeout(() => {
                this.status = '';
            }, hideAfterMs);
        }
    }
}