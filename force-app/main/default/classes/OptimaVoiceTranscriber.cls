/**
 * Voice clips sent to Optima Copilot in Slack.
 *
 * Slack transcribes audio/video clips itself, but shares the text with bots (files.info, file.transcription)
 * only 1-3 minutes later (status "none" until then). So when Optima_Copilot_Setting__c.Groq_Api_Key__c is set,
 * the clip is downloaded (Slack_Files named credential) and transcribed by Groq Whisper in a few seconds;
 * Slack's transcript stays the fallback. The bot needs the files:read scope.
 */
public without sharing class OptimaVoiceTranscriber {

    private static final String FILE_INFO_ENDPOINT = 'callout:Slack_API/api/files.info?file=';
    private static final Integer TIMEOUT_MS = 10000;

    public enum Status { READY, PROCESSING, NO_TRANSCRIPT, MISSING_SCOPE, FAILED }

    public class Result {
        public Status status;
        public String text;
        public Result(Status status, String text) {
            this.status = status;
            this.text = text;
        }
    }

    /** True when the event carries a file that is (or may be) a voice clip. */
    public static Boolean hasClip(Map<String, Object> event) {
        return firstClip(event) != null;
    }

    /** The first audio/video file of the message; files Slack sent without details ("check_file_info") count too. */
    public static Map<String, Object> firstClip(Map<String, Object> event) {
        List<Object> files = event == null ? null : (List<Object>) event.get('files');
        if (files == null) {
            return null;
        }
        for (Object o : files) {
            Map<String, Object> file = (Map<String, Object>) o;
            String mime = (String) file.get('mimetype');
            String subtype = (String) file.get('subtype');
            if ((mime != null && (mime.startsWith('audio/') || mime.startsWith('video/')))
                    || subtype == 'slack_audio' || subtype == 'slack_video'
                    || (mime == null && file.get('id') != null)) {
                return file;
            }
        }
        return null;
    }

    /**
     * The clip's text: Slack's transcript when it is already there, else Groq Whisper on the downloaded clip
     * (a few seconds), else PROCESSING so the caller checks Slack again later.
     */
    public static Result transcribe(String fileId) {
        String raw;
        try {
            HttpRequest req = new HttpRequest();
            req.setEndpoint(FILE_INFO_ENDPOINT + EncodingUtil.urlEncode(fileId, 'UTF-8'));
            req.setMethod('GET');
            req.setTimeout(TIMEOUT_MS);
            raw = new Http().send(req).getBody();
            System.debug(LoggingLevel.INFO, 'Slack files.info: ' + raw.abbreviate(4000));
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Slack files.info failed: ' + e.getMessage());
            return new Result(Status.FAILED, null);
        }
        Result slack;
        try {
            slack = parse(raw);
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Slack files.info unreadable: ' + e.getMessage());
            return new Result(Status.FAILED, null);
        }
        if (slack.status != Status.PROCESSING) {
            return slack;
        }
        String text = whisper((Map<String, Object>) ((Map<String, Object>) JSON.deserializeUntyped(raw)).get('file'));
        return String.isBlank(text) ? slack : new Result(Status.READY, text.normalizeSpace());
    }

    // ---------- Groq Whisper ----------

    private static final String GROQ_ENDPOINT = 'https://api.groq.com/openai/v1/audio/transcriptions';
    private static final String GROQ_MODEL = 'whisper-large-v3-turbo';
    private static final String SLACK_FILES_HOST = 'https://files.slack.com';
    private static final Integer GROQ_TIMEOUT_MS = 30000;

    /** Downloads the clip from Slack and transcribes it with Groq; null when there is no key or it fails. */
    @TestVisible
    private static String whisper(Map<String, Object> file) {
        Optima_Copilot_Setting__c setting = Optima_Copilot_Setting__c.getOrgDefaults();
        String key = setting == null ? null : setting.Groq_Api_Key__c;
        String url = file == null ? null : (String) file.get('url_private_download');
        if (String.isBlank(key) || url == null || !url.startsWith(SLACK_FILES_HOST)) {
            return null;
        }
        try {
            HttpRequest download = new HttpRequest();
            download.setEndpoint('callout:Slack_Files' + url.substringAfter(SLACK_FILES_HOST));
            download.setMethod('GET');
            download.setTimeout(TIMEOUT_MS);
            HttpResponse audio = new Http().send(download);
            String type = audio.getHeader('Content-Type');
            if (audio.getStatusCode() != 200 || (type != null && type.startsWith('text/html'))) {
                System.debug(LoggingLevel.ERROR, 'Slack clip download: ' + audio.getStatusCode() + ' ' + type);
                return null;
            }
            String name = url.substringBefore('?').substringAfterLast('/');
            String mime = file.get('mimetype') == null ? 'audio/mp4' : (String) file.get('mimetype');

            String boundary = 'OptimaVoice' + String.valueOf(Math.abs(Crypto.getRandomLong()));
            String head = part(boundary, 'model', GROQ_MODEL) + part(boundary, 'response_format', 'json')
                + '--' + boundary + '\r\nContent-Disposition: form-data; name="file"; filename="' + name + '"\r\n'
                + 'Content-Type: ' + mime + '\r\n\r\n';
            String tail = '\r\n--' + boundary + '--\r\n';
            // Apex cannot join Blobs; join them as hex.
            Blob body = EncodingUtil.convertFromHex(EncodingUtil.convertToHex(Blob.valueOf(head))
                + EncodingUtil.convertToHex(audio.getBodyAsBlob()) + EncodingUtil.convertToHex(Blob.valueOf(tail)));

            HttpRequest req = new HttpRequest();
            req.setEndpoint(GROQ_ENDPOINT);
            req.setMethod('POST');
            req.setHeader('Authorization', 'Bearer ' + key);
            req.setHeader('Content-Type', 'multipart/form-data; boundary=' + boundary);
            req.setBodyAsBlob(body);
            req.setTimeout(GROQ_TIMEOUT_MS);
            HttpResponse res = new Http().send(req);
            if (res.getStatusCode() != 200) {
                System.debug(LoggingLevel.ERROR, 'Groq transcription: ' + res.getStatusCode() + ' ' + res.getBody().abbreviate(500));
                return null;
            }
            String text = (String) ((Map<String, Object>) JSON.deserializeUntyped(res.getBody())).get('text');
            System.debug(LoggingLevel.INFO, 'Groq transcription: ' + text);
            return text;
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Groq transcription failed: ' + e.getTypeName() + ': ' + e.getMessage());
            return null;
        }
    }

    private static String part(String boundary, String name, String value) {
        return '--' + boundary + '\r\nContent-Disposition: form-data; name="' + name + '"\r\n\r\n' + value + '\r\n';
    }

    @TestVisible
    private static Result parse(String raw) {
        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(raw);
        if (body.get('ok') != true) {
            String error = String.valueOf(body.get('error'));
            return new Result(error == 'missing_scope' ? Status.MISSING_SCOPE : Status.FAILED, error);
        }
        Map<String, Object> file = (Map<String, Object>) body.get('file');
        String mime = file == null ? null : (String) file.get('mimetype');
        if (mime != null && !mime.startsWith('audio/') && !mime.startsWith('video/')) {
            return new Result(Status.NO_TRANSCRIPT, null);
        }
        Map<String, Object> transcription = file == null ? null : (Map<String, Object>) file.get('transcription');
        // Slack adds the transcription a few seconds after the clip is posted; until it is "complete"
        // (whatever it reports meanwhile), ask again later.
        if (transcription == null || transcription.get('status') != 'complete') {
            System.debug(LoggingLevel.WARN, 'Slack transcription not ready: ' + JSON.serialize(transcription)
                + ' file keys: ' + (file == null ? null : file.keySet()));
            return new Result(Status.PROCESSING, null);
        }
        Map<String, Object> preview = (Map<String, Object>) transcription.get('preview');
        String text = preview == null ? null : (String) preview.get('content');
        if (preview != null && preview.get('has_more') == true) {
            String full = fromVtt((String) file.get('vtt'));
            if (String.isNotBlank(full)) {
                text = full;
            }
        }
        return String.isBlank(text) ? new Result(Status.NO_TRANSCRIPT, null) : new Result(Status.READY, text.normalizeSpace());
    }

    /** Caption text from a WebVTT file (plain or base64), without the header, cue numbers and timings. */
    @TestVisible
    private static String fromVtt(String vtt) {
        if (String.isBlank(vtt)) {
            return null;
        }
        if (!vtt.startsWith('WEBVTT')) {
            try {
                vtt = EncodingUtil.base64Decode(vtt).toString();
            } catch (Exception e) {
                return null;
            }
        }
        List<String> words = new List<String>();
        for (String line : vtt.split('\n')) {
            String l = line.trim();
            if (l == '' || l.startsWith('WEBVTT') || l.contains('-->') || l.isNumeric()) {
                continue;
            }
            words.add(l.replaceAll('<[^>]+>', ''));
        }
        return String.join(words, ' ');
    }
}
