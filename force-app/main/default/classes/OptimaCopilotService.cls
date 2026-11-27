/**
 * Optima Copilot: a natural-language loan assistant in Slack (DMs and @mentions).
 *
 * Slack events arrive through OptimaSlackEventsResource as Optima_Copilot_Request__e. The subscriber runs as an
 * internal user, and each message goes through three stages, because Apex can't make callouts after DML:
 *   1. Understand (Queueable, callouts): match the Slack member to a Salesforce user by email, and read
 *      the message with the Einstein Models API into an intent (JSON). Publishes a "decide" event.
 *   2. Decide (platform event trigger): answers questions, or runs a loan decision as the matched user
 *      (OptimaActor) once they confirm with "yes". Enqueues the reply.
 *   3. Reply (Queueable, callouts): translates to Spanish when the user wrote Spanish and posts in Slack.
 * Decisions use LoanReviewService, so the same permissions, document checks and notifications apply as on
 * the record page. Identity numbers and documents are never sent to Slack.
 */
public without sharing class OptimaCopilotService {

    private static final String MODEL = 'sfdc_ai__DefaultGPT4OmniMini';
    private static final String CHAT_ENDPOINT = 'callout:Slack_API/api/chat.postMessage';
    private static final String USER_ENDPOINT = 'callout:Slack_API/api/users.info?user=';
    private static final String REPLIES_ENDPOINT = 'callout:Slack_API/api/conversations.replies';
    // Intents about one application: without a number, Copilot uses the thread's post or the last one asked about.
    private static final Set<String> APP_INTENTS = new Set<String>{
        'status', 'details', 'documents', 'next_steps', 'summarize', 'assign_to_me',
        'send_to_manager', 'final_approve', 'reject', 'request_info'
    };
    private static final Integer MEMORY_HOURS = 8;
    private static final Integer TIMEOUT_MS = 10000;
    private static final Integer CONFIRM_MINUTES = 10;
    private static final Integer MAX_SLACK_TEXT = 3900;
    /** Slack needs a few seconds to transcribe a clip; check again, at most this many times. */
    private static final Integer MAX_VOICE_ATTEMPTS = 4;

    public static final Set<String> DECISIONS = new Set<String>{ 'send_to_manager', 'final_approve', 'reject', 'request_info' };

    // Tests replace the model and capture what would be posted.
    @TestVisible private static String fakeModelResponse;
    @TestVisible private static List<Reply> lastReplies = new List<Reply>();
    @TestVisible private static List<Map<String, Object>> lastDecideEvents = new List<Map<String, Object>>();

    // ---------- Entry (Optima_Copilot_Request__e subscriber) ----------

    public static void handle(List<Optima_Copilot_Request__e> events) {
        for (Optima_Copilot_Request__e event : events) {
            try {
                Map<String, Object> payload = (Map<String, Object>) JSON.deserializeUntyped(event.Payload__c);
                if (payload.get('kind') == 'decide') {
                    enqueue(decide(payload));
                } else if (payload.get('kind') == 'interaction') {
                    System.enqueueJob(new OptimaSlackActions.Interact((String) payload.get('payload')));
                } else if (payload.get('kind') == 'slack_action') {
                    OptimaSlackActions.decide(payload);
                } else if (payload.get('kind') == 'home_refresh') {
                    System.enqueueJob(new OptimaSlackHome.Publish(null));
                } else if (homeOpened(payload) != null) {
                    System.enqueueJob(new OptimaSlackHome.Publish(homeOpened(payload)));
                } else {
                    System.enqueueJob(new Understand(event.Payload__c));
                }
            } catch (Exception e) {
                System.debug(LoggingLevel.ERROR, 'Optima Copilot: ' + e.getTypeName() + ': ' + e.getMessage());
            }
        }
    }

    /** The Slack member who opened the Home tab, or null for other events. */
    private static String homeOpened(Map<String, Object> payload) {
        Map<String, Object> event = (Map<String, Object>) payload.get('event');
        return event != null && event.get('type') == 'app_home_opened' ? (String) event.get('user') : null;
    }

    private static void enqueue(Reply reply) {
        lastReplies.add(reply);
        if (!Test.isRunningTest()) {
            System.enqueueJob(reply);
        }
    }

    // ---------- 1. Understand ----------

    public class Understand implements Queueable, Database.AllowsCallouts {
        private final String raw;
        /** Times this voice clip was checked for Slack's transcript. */
        private final Integer attempt;

        public Understand(String raw) {
            this(raw, 0);
        }

        public Understand(String raw, Integer attempt) {
            this.raw = raw;
            this.attempt = attempt;
        }

        public void execute(QueueableContext context) {
            Map<String, Object> event = (Map<String, Object>) ((Map<String, Object>) JSON.deserializeUntyped(raw)).get('event');
            String slackUser = (String) event.get('user');
            String channel = (String) event.get('channel');
            // Mentions in a channel are answered in a thread; DMs in the conversation (or its thread).
            String thread = (String) event.get('thread_ts');
            if (thread == null && event.get('type') == 'app_mention') {
                thread = (String) event.get('ts');
            }
            String text = cleanText((String) event.get('text'));

            Reply reply = new Reply(channel, thread, null, 'en');
            String heard;
            Map<String, Object> clip = OptimaVoiceTranscriber.firstClip(event);
            if (clip != null && (String.isBlank(text) || text.length() < 3)) {
                OptimaVoiceTranscriber.Result voice = OptimaVoiceTranscriber.transcribe((String) clip.get('id'));
                if (voice.status == OptimaVoiceTranscriber.Status.PROCESSING && attempt < MAX_VOICE_ATTEMPTS) {
                    try {
                        if (attempt == 0) {
                            new Reply(channel, thread, ':studio_microphone: Got your voice note, I\'ll answer in a moment...', 'en').run();
                        }
                        if (!Test.isRunningTest()) {
                            // Slack shares the transcript with bots 1-3 minutes after the clip: check each minute.
                            // The org allows only 5 chained jobs.
                            System.enqueueJob(new Understand(raw, attempt + 1), 1);
                        }
                        return;
                    } catch (Exception e) {
                        System.debug(LoggingLevel.ERROR, 'Optima Copilot voice retry: ' + e.getMessage());
                    }
                }
                if (voice.status != OptimaVoiceTranscriber.Status.READY) {
                    reply.text = voice.status == OptimaVoiceTranscriber.Status.MISSING_SCOPE
                        ? ':warning: I can\'t read voice notes yet: the Optima Copilot Slack app needs the *files:read* scope.'
                        : 'I couldn\'t make out that voice note. Please try again or type your question.';
                    reply.run();
                    return;
                }
                heard = voice.text;
                text = heard;
            }
            try {
                User user = matchUser(slackUser);
                if (user == null) {
                    reply.text = 'I couldn\'t match your Slack account to an Optima Salesforce user. '
                        + 'Your Slack email must be the same as your Salesforce user email.';
                    reply.run();
                    return;
                }
                // While a lead is being created, the model also gets the details collected so far.
                Map<String, Object> intent = understand(text, OptimaCopilotLeads.draftContext(slackUser));
                // "summarize this" in a post's thread: the application is the one the post is about.
                if (event.get('thread_ts') != null && intent.get('application') == null
                        && APP_INTENTS.contains(String.valueOf(intent.get('intent')))) {
                    String fromPost = applicationNumber(parentText(channel, (String) event.get('thread_ts')));
                    if (fromPost != null) {
                        intent.put('application', fromPost);
                    }
                }
                Map<String, Object> decide = new Map<String, Object>{
                    'kind' => 'decide', 'slackUser' => slackUser, 'userId' => user.Id,
                    'channel' => channel, 'thread' => thread, 'text' => text, 'intent' => intent, 'heard' => heard
                };
                lastDecideEvents.add(decide);
                Database.SaveResult r = EventBus.publish(new Optima_Copilot_Request__e(Payload__c = JSON.serialize(decide)));
                if (!r.isSuccess()) {
                    throw new CopilotException('Could not hand the request on: ' + r.getErrors()[0].getMessage());
                }
            } catch (Exception e) {
                System.debug(LoggingLevel.ERROR, 'Optima Copilot understand: ' + e.getTypeName() + ': ' + e.getMessage());
                reply.text = 'Sorry, I couldn\'t process that right now. Please try again in a moment.';
                reply.run();
            }
        }
    }

    public class CopilotException extends Exception {}

    /** Text of a thread's first message (title, fields and buttons), or null without the history scope. */
    @TestVisible
    private static String parentText(String channel, String threadTs) {
        try {
            HttpRequest req = new HttpRequest();
            req.setEndpoint(REPLIES_ENDPOINT + '?channel=' + EncodingUtil.urlEncode(channel, 'UTF-8')
                + '&ts=' + EncodingUtil.urlEncode(threadTs, 'UTF-8') + '&limit=1');
            req.setMethod('GET');
            req.setTimeout(TIMEOUT_MS);
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(new Http().send(req).getBody());
            List<Object> messages = (List<Object>) body.get('messages');
            if (body.get('ok') != true || messages == null || messages.isEmpty()) {
                System.debug(LoggingLevel.WARN, 'Slack conversations.replies: ' + body.get('error'));
                return null;
            }
            // The whole message as JSON: the number may be in the text, the header block or a button.
            return JSON.serialize(messages[0]);
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Slack conversations.replies failed: ' + e.getMessage());
            return null;
        }
    }

    /** Removes the bot mention and Slack link markup: "<@U123> status <mailto:a@b|a@b>" -> "status a@b". */
    @TestVisible
    private static String cleanText(String text) {
        if (text == null) {
            return '';
        }
        String clean = text.replaceAll('<@[A-Z0-9]+>', ' ')
            .replaceAll('<[^>|]+\\|([^>]+)>', '$1')
            .replaceAll('<([^>]+)>', '$1')
            .replace('&amp;', '&').replace('&lt;', '<').replace('&gt;', '>');
        return clean.normalizeSpace();
    }

    public static User matchUser(String slackUserId) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(USER_ENDPOINT + EncodingUtil.urlEncode(slackUserId, 'UTF-8'));
        req.setMethod('GET');
        req.setTimeout(TIMEOUT_MS);
        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(new Http().send(req).getBody());
        if (body.get('ok') != true) {
            System.debug(LoggingLevel.WARN, 'Slack users.info: ' + body.get('error'));
            return null;
        }
        Map<String, Object> profile = (Map<String, Object>) ((Map<String, Object>) body.get('user')).get('profile');
        String email = profile == null ? null : (String) profile.get('email');
        if (String.isBlank(email)) {
            return null;
        }
        List<User> users = [
            SELECT Id, Name, FirstName, TimeZoneSidKey FROM User
            WHERE Email = :email.trim() AND IsActive = true AND UserType = 'Standard'
            WITH SYSTEM_MODE
            ORDER BY LastLoginDate DESC NULLS LAST
            LIMIT 1
        ];
        return users.isEmpty() ? null : users[0];
    }

    // ---------- Reading the message ----------

    private static final Pattern YES = Pattern.compile('(?i)^(yes|y|yeah|yep|confirm|confirmed|ok|okay|go ahead|do it|s[ií]|dale|confirmo|adelante)[.! ]*$');
    private static final Pattern NO = Pattern.compile('(?i)^(no|n|nope|cancel|stop|don\'t|cancelar|cancela)[.! ]*$');
    private static final Pattern SPANISH = Pattern.compile('(?i)^(s[ií]|dale|confirmo|adelante|cancelar|cancela)[.! ]*$');
    private static final Pattern APP_NUMBER = Pattern.compile('(?i)\\bAF[- ]?0*(\\d{1,8})\\b');
    private static final Pattern SKIP = Pattern.compile('(?i)^(skip|skip it|later|not yet|don\'t know|i don\'t know|omitir|om[ií]telo|saltar|despu[eé]s|no s[eé]|todav[ií]a no)[.! ]*$');

    /** The message as an intent map. Yes/no answers skip the model. */
    @TestVisible
    private static Map<String, Object> understand(String text) {
        return understand(text, null);
    }

    /** leadDraft: the lead being created (JSON), so a bare "maria@gmail.com" is read as one of its details. */
    @TestVisible
    private static Map<String, Object> understand(String text, String leadDraft) {
        String language = SPANISH.matcher(text).matches() ? 'es' : 'en';
        if (YES.matcher(text).matches()) {
            return new Map<String, Object>{ 'intent' => 'confirm', 'language' => language };
        }
        if (NO.matcher(text).matches()) {
            return new Map<String, Object>{ 'intent' => 'cancel', 'language' => language };
        }
        if (String.isBlank(text)) {
            return new Map<String, Object>{ 'intent' => 'help', 'language' => 'en' };
        }
        if (leadDraft != null && SKIP.matcher(text).matches()) {
            return new Map<String, Object>{ 'intent' => 'skip', 'language' => language };
        }
        Map<String, Object> intent;
        try {
            intent = parseJson(generate(classifyPrompt(text, leadDraft)));
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Optima Copilot model: ' + e.getTypeName() + ': ' + e.getMessage());
            intent = new Map<String, Object>{ 'intent' => 'help', 'language' => 'en' };
        }
        // The model can take "Create a lead for María López" as Spanish because of the name: the sentence's own
        // words decide when they are clear. A message that is only data has no language (a lead draft keeps its own).
        String detected = sentenceLanguage(text);
        if (detected == 'en' || detected == 'es') {
            intent.put('language', detected);
        } else if (detected == 'none' && leadDraft != null) {
            intent.put('language', null);
        }
        // The model sometimes drops or reformats the number; the text is the source of truth.
        String appNumber = applicationNumber(text);
        if (appNumber != null) {
            intent.put('application', appNumber);
        } else if (intent.get('application') != null) {
            intent.put('application', applicationNumber(String.valueOf(intent.get('application'))));
        }
        return intent;
    }

    private static final Set<String> ENGLISH_WORDS = new Set<String>{
        'the', 'is', 'are', 'was', 'and', 'his', 'her', 'their', 'he', 'she', 'they', 'for', 'of', 'over', 'with', 'from',
        'about', 'month', 'months', 'want', 'wants', 'create', 'new', 'email', 'mobile', 'number', 'phone', 'loan', 'to',
        'buy', 'what', 'whats', 'which', 'how', 'does', 'do', 'can', 'you', 'my', 'me', 'please', 'show', 'status', 'this',
        'that', 'it', 'on', 'in', 'plate', 'queue', 'approve', 'reject', 'send', 'summarize', 'find', 'store', 'shop'
    };
    private static final Set<String> SPANISH_WORDS = new Set<String>{
        'el', 'la', 'los', 'las', 'de', 'del', 'para', 'su', 'sus', 'es', 'y', 'quiere', 'credito', 'meses', 'mes', 'correo',
        'celular', 'crea', 'crear', 'nuevo', 'nueva', 'cliente', 'un', 'una', 'que', 'por', 'con', 'en', 'cual', 'estado',
        'solicitud', 'solicitudes', 'mi', 'mis', 'muestrame', 'dame', 'esta', 'son', 'como', 'prestamo', 'numero',
        'telefono', 'ella', 'comprar', 'temporada', 'aprobar', 'rechazar', 'resume', 'busca', 'tienda', 'negocio', 'dolares'
    };

    /**
     * The language of the message's ordinary words: 'en' or 'es' when one clearly wins, 'none' when there are no
     * ordinary words at all (only names, emails, numbers), null when unclear (the model's answer stands).
     */
    @TestVisible
    private static String sentenceLanguage(String text) {
        String plain = text.toLowerCase()
            .replace('á', 'a').replace('é', 'e').replace('í', 'i').replace('ó', 'o').replace('ú', 'u').replace('ñ', 'n');
        Integer en = 0;
        Integer es = 0;
        for (String word : plain.split('\\s+')) {
            if (word.contains('@') || word.contains('.com')) {
                continue;
            }
            word = word.replaceAll('[^a-z]', '');
            if (ENGLISH_WORDS.contains(word)) {
                en++;
            }
            if (SPANISH_WORDS.contains(word)) {
                es++;
            }
        }
        if (en == 0 && es == 0) {
            return 'none';
        }
        if (en >= 2 && en > es) {
            return 'en';
        }
        if (es >= 2 && es > en) {
            return 'es';
        }
        return null;
    }

    /** "AF-12", "af 0012", "AF-00000012" -> "AF-00000012". */
    @TestVisible
    private static String applicationNumber(String text) {
        if (text == null) {
            return null;
        }
        Matcher m = APP_NUMBER.matcher(text);
        return m.find() ? 'AF-' + m.group(1).leftPad(8, '0') : null;
    }

    @TestVisible
    private static String classifyPrompt(String text, String leadDraft) {
        List<String> lines = new List<String>{
            'You read messages sent to Optima Loan Agent, a Slack assistant for loan officers and loan managers at Optima, a lender in El Salvador.',
            'Return ONLY a JSON object (no markdown, no prose) with these keys:',
            '"intent": one of',
            '  "my_queue" (my work, my applications, what is waiting for me, what should I do today),',
            '  "team_pending" (all applications waiting for review across the team),',
            '  "search" (find or list applications by applicant name, product or status: "find Maria", "list the rejected applications", "which loans were approved"),',
            '  "status" (status of one application),',
            '  "details" (full details or summary of one application),',
            '  "documents" (the documents of ONE application: missing, uploaded, verified or rejected; is its documentation complete),',
            '  "next_steps" (what should happen next on one application),',
            '  "summarize" (a summary, overview, brief or recap of one application: "summarize AF-12", "summarize this", "resumen de AF-12"),',
            '  "assign_to_me" (take, claim or assign an application to me),',
            '  "send_to_manager" (officer approves and sends to the manager),',
            '  "final_approve" (manager gives final approval),',
            '  "reject" (reject an application),',
            '  "request_info" (ask the applicant for more information or documents),',
            '  "create_lead" (create, register or add a new lead, prospect or customer: "create a lead for Maria Lopez", '
                + '"new customer Juan Perez wants a seasonal loan", "registra un cliente nuevo"),',
            '  "help" (what can you do),',
            '  "chitchat" (greetings, thanks, anything else).',
            '"application": the application number if mentioned (like AF-00000012), else null.',
            '"query": for "search", the applicant name, number or product to look for (not the status), else null.',
            '"status": for "search", the application status asked for, exactly one of Registered, In Progress, Submitted, '
                + 'Under Review, More Information Required, Pending Manager Approval, Approved, Rejected; else null.',
            '"focus": "overdue" if they only want late or overdue work, else null.',
            '"amount": the approved amount as a number if they state one, else null.',
            '"text": for "reject" the reason; for "request_info" what the applicant must send or fix; for "send_to_manager" or "final_approve" any comment; else null.',
            '"language": the language of the sentence itself, "es" for Spanish or "en" for English. Judge it by the ordinary '
                + 'words only: ignore people\'s names (María López is a name, not Spanish), emails, numbers and product names. '
                + 'If the message is only data (names, an email, a phone number, amounts) with no sentence, use null.',
            '"reply": only for "chitchat", one short friendly sentence in the user\'s language; else null.',
            '"lead": for "create_lead" (and "lead_update"), an object with the customer details the message gives: '
                + '"firstName", "lastName", "email", "mobile", "product", "amount", "term", "customerLanguage"; null for the rest. '
                + 'Write a spoken email as text ("maria dot lopez at gmail dot com" -> maria.lopez@gmail.com) and phone numbers as digits. '
                + '"product" must be one of: ' + OptimaCopilotLeads.productNames() + ' (or null). '
                + '"amount" is the loan amount as a number; "term" the number of months; '
                + '"customerLanguage" "en" or "es" only if they say which language the customer prefers. Else "lead": null.'
        };
        if (leadDraft != null) {
            lines.add('The user is in the middle of creating a lead. Details collected so far (JSON): ' + leadDraft);
            lines.add('If the message gives or corrects any of those details (a name, an email, a phone number, a product, '
                + 'an amount or a number of months, even on its own like "maria@gmail.com", "7000 1234" or "3000 for 12 months"), '
                + 'use intent "lead_update" and put only the given details in "lead". '
                + 'If it asks something else, classify it as usual.');
        }
        lines.add('Message: """' + text.replace('"""', '"') + '"""');
        return String.join(lines, '\n');
    }

    @TestVisible
    public static String generate(String prompt) {
        if (Test.isRunningTest()) {
            return fakeModelResponse;
        }
        aiplatform.ModelsAPI.createChatGenerations_Request req = new aiplatform.ModelsAPI.createChatGenerations_Request();
        req.modelName = MODEL;
        aiplatform.ModelsAPI_ChatGenerationsRequest body = new aiplatform.ModelsAPI_ChatGenerationsRequest();
        aiplatform.ModelsAPI_ChatMessageRequest message = new aiplatform.ModelsAPI_ChatMessageRequest();
        message.role = 'user';
        message.content = prompt;
        body.messages = new List<aiplatform.ModelsAPI_ChatMessageRequest>{ message };
        req.body = body;
        aiplatform.ModelsAPI.createChatGenerations_Response res = new aiplatform.ModelsAPI().createChatGenerations(req);
        return res.Code200.generationDetails.generations[0].content;
    }

    @TestVisible
    private static Map<String, Object> parseJson(String content) {
        Integer start = content == null ? -1 : content.indexOf('{');
        Integer finish = content == null ? -1 : content.lastIndexOf('}');
        if (start < 0 || finish < start) {
            throw new CopilotException('The model did not return JSON: ' + content);
        }
        return (Map<String, Object>) JSON.deserializeUntyped(content.substring(start, finish + 1));
    }

    // ---------- 2. Decide ----------

    @TestVisible
    private static Reply decide(Map<String, Object> payload) {
        Map<String, Object> intent = (Map<String, Object>) payload.get('intent');
        String language = intent.get('language') == 'es' ? 'es' : 'en';
        Reply reply = new Reply((String) payload.get('channel'), (String) payload.get('thread'), null, language);
        try {
            Id userId = (Id) payload.get('userId');
            User user = [SELECT Id, Name, FirstName FROM User WHERE Id = :userId WITH SYSTEM_MODE];
            pendingSummary = null;
            OptimaCopilotLeads.replyLanguage = null;
            reply.text = answer(user, (String) payload.get('slackUser'), intent);
            // A lead conversation keeps the officer's language even when a reply is just "maria@gmail.com".
            if (OptimaCopilotLeads.replyLanguage != null) {
                reply.language = OptimaCopilotLeads.replyLanguage;
            }
            if (pendingSummary != null) {
                reply.summaryJson = JSON.serialize(pendingSummary);
                reply.summaryFacts = OptimaCopilotSummary.facts(pendingSummary);
                reply.linkText = reply.text.substringAfterLast('\n');
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Optima Copilot decide: ' + e.getTypeName() + ': ' + e.getMessage() + '\n' + e.getStackTraceString());
            reply.text = ':warning: ' + e.getMessage();
        } finally {
            OptimaActor.clear();
        }
        // Voice clips: every reply (answers, warnings, summary cards) shows what was heard.
        reply.heard = (String) payload.get('heard');
        return reply;
    }

    private static String answer(User user, String slackUser, Map<String, Object> intent) {
        Boolean officer = OptimaActor.userHasPermission(user.Id, LoanReviewService.OFFICER_PERMISSION);
        Boolean manager = OptimaActor.userHasPermission(user.Id, LoanReviewService.MANAGER_PERMISSION);
        if (!officer && !manager) {
            return 'Optima Loan Agent is for loan officers and loan managers. Ask your admin for the Optima Loan Officer or Loan Manager permission set.';
        }

        String name = str(intent, 'intent');
        Optima_Copilot_Pending__c pending = pendingFor(slackUser);
        // Creating a lead: replies (details, skip, yes, cancel) go to the draft. Anything else is answered as usual,
        // the draft stays, and a line reminds the officer about it.
        if (pending != null && pending.Action__c == OptimaCopilotLeads.ACTION) {
            String leadReply = OptimaCopilotLeads.handle(user, slackUser, pending, intent, officer);
            if (leadReply != null) {
                return leadReply;
            }
            String reminder = OptimaCopilotLeads.reminder(pending);
            String other = answerOther(user, slackUser, intent, name, null, officer, manager);
            return pendingFor(slackUser) != null && pendingFor(slackUser).Action__c == OptimaCopilotLeads.ACTION
                ? other + '\n\n' + reminder : other;
        }
        if (name == 'create_lead' || name == 'lead_update') {
            return OptimaCopilotLeads.start(user, slackUser, intent, officer);
        }
        return answerOther(user, slackUser, intent, name, pending, officer, manager);
    }

    private static String answerOther(User user, String slackUser, Map<String, Object> intent, String name,
            Optima_Copilot_Pending__c pending, Boolean officer, Boolean manager) {
        if (name == 'confirm') {
            return pending == null ? 'There is nothing waiting for your confirmation.' : execute(user, pending);
        }
        if (pending != null) {
            Database.delete(pending, AccessLevel.SYSTEM_MODE);
            if (name == 'cancel') {
                return 'OK, cancelled. Nothing was changed.';
            }
        } else if (name == 'cancel') {
            return 'OK.';
        }

        String appNumber = str(intent, 'application');
        if (APP_INTENTS.contains(name)) {
            appNumber = appNumber != null ? remember(slackUser, appNumber) : recall(slackUser);
        }
        switch on name {
            when 'my_queue' {
                OptimaHomeController.Summary s = OptimaHomeController.summaryFor(user.Id, user.FirstName);
                if (str(intent, 'focus') == 'overdue') {
                    GetMyWorkQueueAction.onlyOverdue(s);
                }
                return GetMyWorkQueueAction.describe(s);
            }
            when 'team_pending' {
                return '*Waiting for review*\n' + LoanAgentService.formatList(
                    LoanAgentService.pendingApplications(null), 'No applications are waiting for review.');
            }
            when 'search' {
                String query = str(intent, 'query');
                String status = str(intent, 'status');
                List<ApplicationForm> found = LoanAgentService.searchApplications(query, status);
                // One match: "what's the status?" next is about it.
                if (found.size() == 1) {
                    remember(slackUser, found[0].Name);
                }
                String heading = status == null ? '' : '*' + status + ' applications*\n';
                String none = 'No ' + (status == null ? '' : status.toLowerCase() + ' ') + 'applications'
                    + (String.isBlank(query) ? '' : ' match "' + query + '"') + '.';
                return found.isEmpty() ? none : heading + LoanAgentService.formatList(found, none);
            }
            when 'status', 'details', 'documents', 'next_steps' {
                ApplicationForm app = application(appNumber);
                if (name == 'status') {
                    return LoanAgentService.formatStatus(app) + '\n' + link(app);
                }
                if (name == 'details') {
                    return LoanAgentService.formatDetails(app) + '\n' + link(app);
                }
                if (name == 'documents') {
                    return LoanAgentService.formatDocuments(app) + '\n' + link(app);
                }
                return LoanAgentService.nextSteps(app) + '\n' + link(app);
            }
            when 'summarize' {
                ApplicationForm app = application(appNumber);
                OptimaCopilotSummary.Data data = OptimaCopilotSummary.build(app.Id);
                pendingSummary = data;
                // Plain fallback; Reply posts the Slack card with the AI assessment.
                return OptimaCopilotSummary.text(data) + '\n' + link(app);
            }
            when 'assign_to_me' {
                return assign(user, application(appNumber));
            }
            when 'send_to_manager', 'final_approve', 'reject', 'request_info' {
                return propose(user, slackUser, name, application(appNumber), intent, officer, manager);
            }
            when 'chitchat' {
                String text = str(intent, 'reply');
                return (String.isBlank(text) ? 'Hi ' + user.FirstName + '!' : text) + '\n' + help();
            }
            when else {
                return help();
            }
        }
    }

    private static OptimaCopilotSummary.Data pendingSummary;

    /** For other Copilot features (a new lead's application): "status of it" next is about this one. */
    public static void rememberApplication(String slackUser, String appNumber) {
        remember(slackUser, appNumber);
    }

    /** Remembers the application someone just asked about, so "summarize it" works next. Returns the number. */
    private static String remember(String slackUser, String appNumber) {
        if (slackUser != null) {
            Database.upsert(new Optima_Copilot_Pending__c(
                Slack_User_Id__c = 'L' + slackUser, Action__c = 'last_application', Application__c = appNumber,
                Expires__c = Datetime.now().addHours(MEMORY_HOURS)
            ), Optima_Copilot_Pending__c.Slack_User_Id__c, AccessLevel.SYSTEM_MODE);
        }
        return appNumber;
    }

    private static String recall(String slackUser) {
        List<Optima_Copilot_Pending__c> rows = [
            SELECT Application__c FROM Optima_Copilot_Pending__c
            WHERE Slack_User_Id__c = :('L' + slackUser) AND Expires__c > :Datetime.now()
            WITH SYSTEM_MODE LIMIT 1
        ];
        return rows.isEmpty() ? null : rows[0].Application__c;
    }

    private static ApplicationForm application(String appNumber) {
        if (String.isBlank(appNumber)) {
            throw new CopilotException('Which application? Include its number, for example AF-00000012.');
        }
        return LoanAgentService.findApplication(appNumber);
    }

    private static String assign(User user, ApplicationForm app) {
        if (!OptimaHomeController.isInReview(app.Status__c)) {
            return app.Name + ' is ' + app.Status__c + ', so it can\'t be assigned.';
        }
        OptimaActor.actAs(user);
        Database.update(new ApplicationForm(Id = app.Id, OwnerId = user.Id), AccessLevel.SYSTEM_MODE);
        return ':white_check_mark: ' + app.Name + ' is now assigned to you.\n' + link(app);
    }

    /** Checks what can be checked now, then waits for "yes" before changing anything. */
    private static String propose(User user, String slackUser, String action, ApplicationForm app,
            Map<String, Object> intent, Boolean officer, Boolean manager) {
        String text = str(intent, 'text');
        Decimal amount = intent.get('amount') == null ? null : Decimal.valueOf(String.valueOf(intent.get('amount')));
        String question;
        switch on action {
            when 'send_to_manager' {
                if (!officer) {
                    return 'Only loan officers can send applications to the manager.';
                }
                if (!CreditGradeService.hasGrade(app.Id)) {
                    return ':warning: Fetch the credit grade for *' + app.Name
                        + '* in Salesforce before sending it to the manager.\n' + link(app);
                }
                question = 'Approve *' + app.Name + '* (' + LoanAgentService.applicantName(app) + ', '
                    + LoanAgentService.amount(app.Requested_Amount__c) + ') and send it to the manager?';
            }
            when 'final_approve' {
                if (!manager) {
                    return 'Only loan managers can give final approval.';
                }
                Decimal approved = amount != null ? amount : app.Requested_Amount__c;
                question = 'Give final approval to *' + app.Name + '* (' + LoanAgentService.applicantName(app) + ') for *'
                    + LoanAgentService.amount(approved) + '*? The Lead will be converted to a customer.';
            }
            when 'reject' {
                if (String.isBlank(text)) {
                    return 'What is the reason? For example: _reject ' + app.Name + ' because the income could not be verified_.';
                }
                question = 'Reject *' + app.Name + '* (' + LoanAgentService.applicantName(app) + ')?\nReason: _' + text + '_';
            }
            when else {
                if (String.isBlank(text)) {
                    return 'What should the applicant send or fix? For example: _ask ' + app.Name + ' for a clearer photo of the ID_.';
                }
                question = 'Ask the applicant of *' + app.Name + '* for more information? They get an email with a link to upload.\nRequested: _' + text + '_';
            }
        }
        Database.upsert(new Optima_Copilot_Pending__c(
            Slack_User_Id__c = slackUser, Action__c = action, Application__c = app.Name, Detail__c = text,
            Amount__c = amount, Expires__c = Datetime.now().addMinutes(CONFIRM_MINUTES)
        ), Optima_Copilot_Pending__c.Slack_User_Id__c, AccessLevel.SYSTEM_MODE);
        return question + '\nReply *yes* to confirm or *no* to cancel.';
    }

    private static String execute(User user, Optima_Copilot_Pending__c pending) {
        Database.delete(pending, AccessLevel.SYSTEM_MODE);
        OptimaActor.actAs(user);
        LoanReviewService.Outcome outcome;
        switch on pending.Action__c {
            when 'send_to_manager' {
                outcome = LoanReviewService.approveForManagerReview(pending.Application__c, pending.Detail__c);
            }
            when 'final_approve' {
                outcome = LoanReviewService.finalApprove(pending.Application__c, pending.Amount__c, pending.Detail__c);
            }
            when 'reject' {
                outcome = LoanReviewService.reject(pending.Application__c, pending.Detail__c);
            }
            when else {
                outcome = LoanReviewService.requestMoreInformation(pending.Application__c, pending.Detail__c);
            }
        }
        return (outcome.success ? ':white_check_mark: ' : ':warning: ') + outcome.message;
    }

    private static Optima_Copilot_Pending__c pendingFor(String slackUser) {
        List<Optima_Copilot_Pending__c> rows = [
            SELECT Id, Action__c, Application__c, Detail__c, Amount__c, Expires__c
            FROM Optima_Copilot_Pending__c
            WHERE Slack_User_Id__c = :slackUser
            WITH SYSTEM_MODE
            LIMIT 1
        ];
        if (rows.isEmpty()) {
            return null;
        }
        if (rows[0].Expires__c < Datetime.now()) {
            Database.delete(rows[0], AccessLevel.SYSTEM_MODE);
            return null;
        }
        return rows[0];
    }

    @TestVisible
    private static String help() {
        return String.join(new List<String>{
            'I\'m *Optima Loan Agent*. Ask me in English or Spanish, for example:',
            '• _What\'s on my plate today?_  /  _anything overdue?_',
            '• _What is waiting for review?_  /  _find applications for Maria_',
            '• _Status of AF-00000012_  /  _what documents are missing on AF-12?_',
            '• _Summarize AF-12_  (or _summarize this_ in a post\'s thread)',
            '• _Assign AF-12 to me_',
            '• _Send AF-12 to the manager_  /  _approve AF-12 for $5,000_',
            '• _Reject AF-12 because the income could not be verified_  /  _ask AF-12 for a clearer ID photo_',
            '• _Create a lead for Maria Lopez, maria@example.com, 7000-1234, working capital loan_ (I\'ll ask for anything missing)',
            'I always ask before changing anything.'
        }, '\n');
    }

    private static String link(ApplicationForm app) {
        return '<' + LoanAgentService.recordUrl(app.Id) + '|Open ' + app.Name + ' in Salesforce>';
    }

    private static String str(Map<String, Object> m, String key) {
        Object value = m.get(key);
        return value == null || String.valueOf(value) == 'null' || String.isBlank(String.valueOf(value))
            ? null : String.valueOf(value).trim();
    }

    // ---------- 3. Reply ----------

    /** Puts "Heard: ..." above a voice reply: at the top of the text, and as the first block of a card. */
    @TestVisible
    private static String withHeard(String heard, String out, List<Object> blocks) {
        if (heard == null) {
            return out;
        }
        String heardLine = ':studio_microphone: _Heard:_ "' + heard + '"';
        if (blocks != null) {
            blocks.add(0, new Map<String, Object>{ 'type' => 'context', 'elements' => new List<Object>{
                new Map<String, Object>{ 'type' => 'mrkdwn', 'text' => heardLine.abbreviate(3000) } } });
        }
        return heardLine + '\n\n' + out;
    }

    public class Reply implements Queueable, Database.AllowsCallouts {
        public String channel;
        public String thread;
        public String text;
        public String language;
        /** Set for "summarize": the card data (OptimaCopilotSummary.Data as JSON), its facts, and the record link. */
        public String summaryJson;
        public String summaryFacts;
        public String linkText;
        /** The transcript of a voice clip, shown above the reply as said (not translated). */
        public String heard;

        public Reply(String channel, String thread, String text, String language) {
            this.channel = channel;
            this.thread = thread;
            this.text = text;
            this.language = language;
        }

        public void execute(QueueableContext context) {
            run();
        }

        public void run() {
            if (Test.isRunningTest()) {
                lastReplies.add(this);
                return;
            }
            String out = text;
            List<Object> blocks;
            if (summaryJson != null) {
                OptimaCopilotSummary.Data data = (OptimaCopilotSummary.Data) JSON.deserialize(summaryJson, OptimaCopilotSummary.Data.class);
                Map<String, Object> ai;
                try {
                    ai = OptimaCopilotSummary.parseAi(generate(OptimaCopilotSummary.prompt(data, language)));
                } catch (Exception e) {
                    System.debug(LoggingLevel.WARN, 'Optima Copilot summary: ' + e.getMessage());
                }
                blocks = OptimaCopilotSummary.blocks(data, ai, language);
                out = OptimaCopilotSummary.text(data);
            } else if (language == 'es') {
                try {
                    out = generate('Translate this Slack message into Spanish as used in El Salvador. Keep application numbers, '
                        + 'amounts, people\'s names, email addresses, phone numbers, emoji codes like :warning:, *bold*, _italics_, '
                        + '<links|labels> and line breaks exactly. '
                        + 'Return only the translation.\n\n' + text);
                } catch (Exception e) {
                    System.debug(LoggingLevel.WARN, 'Optima Copilot translation: ' + e.getMessage());
                }
            }
            out = withHeard(heard, out, blocks);
            Map<String, Object> body = new Map<String, Object>{ 'channel' => channel, 'text' => out.abbreviate(MAX_SLACK_TEXT) };
            if (blocks != null) {
                body.put('blocks', blocks);
            }
            if (thread != null) {
                body.put('thread_ts', thread);
            }
            HttpRequest req = new HttpRequest();
            req.setEndpoint(CHAT_ENDPOINT);
            req.setMethod('POST');
            req.setHeader('Content-Type', 'application/json; charset=utf-8');
            req.setTimeout(TIMEOUT_MS);
            req.setBody(JSON.serialize(body));
            HttpResponse res = new Http().send(req);
            if (!res.getBody().contains('"ok":true')) {
                System.debug(LoggingLevel.ERROR, 'Optima Copilot reply failed: ' + res.getBody());
            }
        }
    }
}