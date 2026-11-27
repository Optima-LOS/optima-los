@IsTest
private class OptimaVoiceTranscriberTest {

    private static final String NOT_READY = '{"ok":true,"file":{"id":"F1","mimetype":"audio/mp4","transcription":{"status":"none"},'
        + '"url_private_download":"https://files.slack.com/files-tmb/T1-F1-x/download/audio_message_audio.mp4"}}';

    /** files.info, the clip download and Groq, each with its own answer. */
    private class SlackGroqMock implements HttpCalloutMock {
        private final String fileInfo;
        private final Integer groqStatus;
        public HttpRequest groqRequest;
        SlackGroqMock(String fileInfo, Integer groqStatus) {
            this.fileInfo = fileInfo;
            this.groqStatus = groqStatus;
        }
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            String endpoint = req.getEndpoint();
            if (endpoint.contains('files.info?file=F1')) {
                res.setBody(fileInfo);
            } else if (endpoint.startsWith('callout:Slack_Files/files-tmb/')) {
                res.setHeader('Content-Type', 'audio/mp4');
                res.setBodyAsBlob(Blob.valueOf('fake audio bytes'));
            } else if (endpoint.startsWith('https://api.groq.com/')) {
                groqRequest = req;
                res.setStatusCode(groqStatus);
                res.setBody(groqStatus == 200 ? '{"text":" Show my   queue "}' : '{"error":{"message":"rate limited"}}');
            } else {
                Assert.fail('unexpected callout ' + endpoint);
            }
            return res;
        }
    }

    private static OptimaVoiceTranscriber.Result call(String body) {
        Test.setMock(HttpCalloutMock.class, new SlackGroqMock(body, 200));
        return OptimaVoiceTranscriber.transcribe('F1');
    }

    private static void groqKey() {
        insert new Optima_Copilot_Setting__c(SetupOwnerId = UserInfo.getOrganizationId(), Groq_Api_Key__c = 'gsk_test');
    }

    @IsTest
    static void readsSlacksTranscript() {
        OptimaVoiceTranscriber.Result r = call('{"ok":true,"file":{"id":"F1","mimetype":"audio/webm","transcription":'
            + '{"status":"complete","locale":"en-US","preview":{"content":"What is the status of  AF-1042?","has_more":false}}}}');
        Assert.areEqual(OptimaVoiceTranscriber.Status.READY, r.status);
        Assert.areEqual('What is the status of AF-1042?', r.text);
    }

    @IsTest
    static void usesTheCaptionsWhenThePreviewIsCut() {
        String vtt = 'WEBVTT\n\n1\n00:00:00.000 --> 00:00:02.000\nShow my queue\n\n2\n00:00:02.000 --> 00:00:04.000\nfor today please\n';
        OptimaVoiceTranscriber.Result r = call('{"ok":true,"file":{"id":"F1","mimetype":"audio/webm","vtt":"'
            + EncodingUtil.base64Encode(Blob.valueOf(vtt)) + '","transcription":{"status":"complete","preview":{"content":"Show my","has_more":true}}}}');
        Assert.areEqual('Show my queue for today please', r.text);
    }

    @IsTest
    static void transcribesWithGroqWhileSlackIsNotReady() {
        groqKey();
        SlackGroqMock mock = new SlackGroqMock(NOT_READY, 200);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        OptimaVoiceTranscriber.Result r = OptimaVoiceTranscriber.transcribe('F1');
        Test.stopTest();
        Assert.areEqual(OptimaVoiceTranscriber.Status.READY, r.status);
        Assert.areEqual('Show my queue', r.text);
        Assert.areEqual('Bearer gsk_test', mock.groqRequest.getHeader('Authorization'));
        Assert.isTrue(mock.groqRequest.getHeader('Content-Type').startsWith('multipart/form-data; boundary='));
        String body = mock.groqRequest.getBodyAsBlob().toString();
        Assert.isTrue(body.contains('whisper-large-v3-turbo') && body.contains('filename="audio_message_audio.mp4"')
            && body.contains('fake audio bytes'), body);
    }

    @IsTest
    static void waitsForSlackWithoutAGroqKey() {
        Test.setMock(HttpCalloutMock.class, new SlackGroqMock(NOT_READY, 200));
        Assert.areEqual(OptimaVoiceTranscriber.Status.PROCESSING, OptimaVoiceTranscriber.transcribe('F1').status);
    }

    @IsTest
    static void waitsForSlackWhenGroqFails() {
        groqKey();
        Test.setMock(HttpCalloutMock.class, new SlackGroqMock(NOT_READY, 429));
        Test.startTest();
        Assert.areEqual(OptimaVoiceTranscriber.Status.PROCESSING, OptimaVoiceTranscriber.transcribe('F1').status);
        Test.stopTest();
    }

    @IsTest
    static void reportsProcessingMissingScopeAndOtherFiles() {
        Assert.areEqual(OptimaVoiceTranscriber.Status.PROCESSING,
            call('{"ok":true,"file":{"id":"F1","mimetype":"audio/webm","transcription":{"status":"processing"}}}').status);
        Assert.areEqual(OptimaVoiceTranscriber.Status.PROCESSING,
            call('{"ok":true,"file":{"id":"F1","mimetype":"audio/webm"}}').status);
        Assert.areEqual(OptimaVoiceTranscriber.Status.PROCESSING,
            call('{"ok":true,"file":{"id":"F1","mimetype":"audio/mp4","transcription":{"status":"none"}}}').status);
        Assert.areEqual(OptimaVoiceTranscriber.Status.MISSING_SCOPE,
            call('{"ok":false,"error":"missing_scope"}').status);
        Assert.areEqual(OptimaVoiceTranscriber.Status.NO_TRANSCRIPT,
            call('{"ok":true,"file":{"id":"F1","mimetype":"application/pdf"}}').status);
        Assert.areEqual(OptimaVoiceTranscriber.Status.FAILED, call('not json').status);
    }

    @IsTest
    static void findsTheClip() {
        Map<String, Object> event = (Map<String, Object>) JSON.deserializeUntyped(
            '{"files":[{"id":"F0","mimetype":"image/png"},{"id":"F1","mimetype":"video/mp4"}]}');
        Assert.areEqual('F1', OptimaVoiceTranscriber.firstClip(event).get('id'));
        Assert.isTrue(OptimaVoiceTranscriber.hasClip((Map<String, Object>) JSON.deserializeUntyped(
            '{"files":[{"id":"F9","file_access":"check_file_info"}]}')), 'files without details may be clips');
        Assert.isFalse(OptimaVoiceTranscriber.hasClip(new Map<String, Object>()));
    }
}
