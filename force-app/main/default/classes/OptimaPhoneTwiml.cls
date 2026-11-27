/**
 * Builds TwiML, the XML voice instructions Twilio follows during a call (say, listen, transfer, hang up).
 * Every caller-facing sentence goes through say(), so the voice and language come from one place.
 */
public with sharing class OptimaPhoneTwiml {
    private final String voice;
    private final String language;
    private final List<String> verbs = new List<String>();

    public OptimaPhoneTwiml(String voice, String language) {
        this.voice = voice;
        this.language = language;
    }

    /** Speaks the text. */
    public OptimaPhoneTwiml say(String text) {
        verbs.add(sayXml(text));
        return this;
    }

    /**
     * Speaks the prompt while listening for the caller's speech, then posts what was heard to actionUrl.
     * actionOnEmptyResult makes Twilio call actionUrl even when the caller says nothing.
     */
    public OptimaPhoneTwiml listen(String prompt, String actionUrl) {
        verbs.add(
            '<Gather input="speech" language="' + escape(language) + '" speechTimeout="auto" timeout="6"'
            + recognition()
            + ' actionOnEmptyResult="true" method="POST" action="' + escape(actionUrl) + '">'
            + (String.isBlank(prompt) ? '' : sayXml(prompt))
            + '</Gather>'
        );
        return this;
    }

    /**
     * A menu: plays each prompt (each in its own voice and language) while waiting for one key press or a
     * spoken answer, then posts Digits / SpeechResult to actionUrl (also when the caller does nothing).
     * Each prompt is [voice, language, text]. Speech is recognised in this builder's language, helped by hints.
     */
    public OptimaPhoneTwiml choose(String actionUrl, String hints, List<List<String>> prompts) {
        String says = '';
        for (List<String> prompt : prompts) {
            says += '<Say voice="' + escape(prompt[0]) + '" language="' + escape(prompt[1]) + '">' + escape(prompt[2]) + '</Say>';
        }
        verbs.add(
            '<Gather input="dtmf speech" numDigits="1" timeout="5" speechTimeout="auto" language="' + escape(language) + '"'
            + ' hints="' + escape(hints) + '" actionOnEmptyResult="true" method="POST" action="' + escape(actionUrl) + '">'
            + says
            + '</Gather>'
        );
        return this;
    }

    /**
     * Records what the caller says next (up to 20 seconds, ending after 3 seconds of silence or on #), then posts
     * RecordingSid / RecordingDuration to actionUrl. Used for the email answer, which is transcribed by Whisper.
     */
    public OptimaPhoneTwiml record(String actionUrl) {
        verbs.add(
            '<Record action="' + escape(actionUrl) + '" method="POST" maxLength="20" timeout="3" playBeep="false"'
            + ' trim="trim-silence" finishOnKey="#"/>'
        );
        return this;
    }

    /** Forwards the call to a phone number; when that call ends, Twilio posts DialCallStatus to actionUrl. */
    public OptimaPhoneTwiml dial(String phoneNumber, String actionUrl) {
        verbs.add('<Dial timeout="25" method="POST" action="' + escape(actionUrl) + '">' + escape(phoneNumber) + '</Dial>');
        return this;
    }

    /**
     * Warm transfer: puts the caller on hold in a private Twilio queue. While they wait, Twilio keeps asking waitUrl
     * what to play; when they leave the queue (joined a person, gave up, hung up) it posts QueueResult to actionUrl.
     */
    public OptimaPhoneTwiml enqueue(String queueName, String waitUrl, String actionUrl) {
        verbs.add(
            '<Enqueue method="POST" waitUrlMethod="POST" waitUrl="' + escape(waitUrl) + '" action="' + escape(actionUrl) + '">'
            + escape(queueName) + '</Enqueue>'
        );
        return this;
    }

    /** Silence, in seconds. */
    public OptimaPhoneTwiml pause(Integer seconds) {
        verbs.add('<Pause length="' + seconds + '"/>');
        return this;
    }

    /** In a waitUrl reply: takes the waiting caller out of the queue. */
    public OptimaPhoneTwiml leave() {
        verbs.add('<Leave/>');
        return this;
    }

    /** Warm transfer, staff side: connects whoever is on this call to the caller waiting in the queue. */
    public OptimaPhoneTwiml joinQueue(String queueName) {
        verbs.add('<Dial><Queue>' + escape(queueName) + '</Queue></Dial>');
        return this;
    }

    public OptimaPhoneTwiml hangUp() {
        verbs.add('<Hangup/>');
        return this;
    }

    public String toXml() {
        return '<?xml version="1.0" encoding="UTF-8"?><Response>' + String.join(verbs, '') + '</Response>';
    }

    /** Words callers say while applying (products, email parts), so names and addresses are heard better. */
    @TestVisible
    private static final String SPEECH_HINTS =
        'Seasonal Loan, Working Capital Loan, Asset Acquisition Loan, Remodeling Expansion and Improvement Loan, '
        + 'Electronic Savings Account, at, dot, underscore, dash, gmail, hotmail, outlook, yahoo, icloud, '
        + 'yopmail, mailinator, maildrop, dot com, dot net, dot cc';

    /**
     * Speech recognition tuned for phone audio: the enhanced phone_call model in English; in other languages
     * Twilio's default model (the enhanced one is English-only), with the same hints.
     */
    private String recognition() {
        String model = language != null && language.startsWithIgnoreCase('en') ? ' speechModel="phone_call" enhanced="true"' : '';
        return model + ' hints="' + escape(SPEECH_HINTS) + '"';
    }

    private String sayXml(String text) {
        return '<Say voice="' + escape(voice) + '" language="' + escape(language) + '">' + escape(text) + '</Say>';
    }

    public static String escape(String value) {
        if (value == null) {
            return '';
        }
        return value.replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;').replace('"', '&quot;').replace('\'', '&apos;');
    }
}