/**
 * Copies a completed phone-call survey's answers (rating, solved yes/no, comment) onto its Optima_Phone_Call__c,
 * so one simple report shows calls and feedback together. OptimaSurveyInvitationTrigger calls handle() when a
 * survey invitation's response status becomes Completed; the copy runs a moment later in a queued job so every
 * answer is saved. (The trigger sits on SurveyInvitation because tests can create invitations but not responses.)
 */
public without sharing class OptimaPhoneSurveyResults implements Queueable {
    /** Question API names in the optima_call_feedback survey. */
    public static final String RATING_QUESTION = 'q_optima_rating';
    public static final String SOLVED_QUESTION = 'q_optima_solved';
    public static final String COMMENT_QUESTION = 'q_optima_comment';

    private final Set<Id> invitationIds;

    public OptimaPhoneSurveyResults(Set<Id> invitationIds) {
        this.invitationIds = invitationIds;
    }

    /** SurveyInvitation trigger. Never throws: a problem here must not stop the customer's survey from saving. */
    public static void handle(List<SurveyInvitation> invitations, Map<Id, SurveyInvitation> before) {
        try {
            Set<Id> ids = new Set<Id>();
            for (SurveyInvitation invitation : invitations) {
                Boolean wasDone = before != null && before.containsKey(invitation.Id) && before.get(invitation.Id).ResponseStatus == 'Completed';
                if (invitation.ResponseStatus == 'Completed' && !wasDone) {
                    ids.add(invitation.Id);
                }
            }
            Set<String> idTexts = texts(ids);
            if (ids.isEmpty() || [SELECT COUNT() FROM Optima_Phone_Call__c WHERE Survey_Invitation_Id__c IN :idTexts] == 0) {
                return;
            }
            System.enqueueJob(new OptimaPhoneSurveyResults(ids));
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Optima phone survey results: ' + e.getTypeName() + ': ' + e.getMessage());
        }
    }

    public void execute(QueueableContext context) {
        List<Answer> answers = new List<Answer>();
        for (SurveyQuestionResponse row : [
            SELECT InvitationId, Question.DeveloperName, ResponseValue, NumberValue
            FROM SurveyQuestionResponse
            WHERE InvitationId IN :invitationIds
        ]) {
            answers.add(new Answer(row.InvitationId, row.Question.DeveloperName, row.ResponseValue, row.NumberValue));
        }
        copy(invitationIds, answers);
    }

    @TestVisible
    private static void copy(Set<Id> ids, List<Answer> answers) {
        Set<String> idTexts = texts(ids);
        List<Optima_Phone_Call__c> calls = [
            SELECT Id, Survey_Invitation_Id__c
            FROM Optima_Phone_Call__c
            WHERE Survey_Invitation_Id__c IN :idTexts
        ];
        for (Optima_Phone_Call__c call : calls) {
            List<Answer> mine = new List<Answer>();
            for (Answer answer : answers) {
                if (answer.invitationId == call.Survey_Invitation_Id__c) {
                    mine.add(answer);
                }
            }
            apply(call, mine);
        }
        update calls;
    }

    @TestVisible
    private static void apply(Optima_Phone_Call__c call, List<Answer> answers) {
        for (Answer answer : answers) {
            if (answer.question == RATING_QUESTION) {
                call.Rating__c = answer.numberValue != null
                    ? answer.numberValue
                    : (String.isNotBlank(answer.text) && answer.text.trim().isNumeric() ? Decimal.valueOf(answer.text.trim()) : null);
            } else if (answer.question == SOLVED_QUESTION && String.isNotBlank(answer.text)) {
                call.Solved__c = isYes(answer.text) ? 'Yes' : 'No';
            } else if (answer.question == COMMENT_QUESTION && answer.text != null) {
                call.Comment__c = answer.text.left(2000);
            }
        }
        call.Survey_Status__c = OptimaPhoneCallLog.COMPLETED;
        call.Survey_Completed_At__c = System.now();
    }

    private static Boolean isYes(String text) {
        String value = text.trim().toLowerCase();
        return value.contains('yes') || value.startsWith('sí') || value.startsWith('si');
    }

    private static Set<String> texts(Set<Id> ids) {
        Set<String> values = new Set<String>();
        for (Id value : ids) {
            values.add(String.valueOf(value));
        }
        return values;
    }

    public class Answer {
        public String invitationId;
        public String question;
        public String text;
        public Decimal numberValue;

        public Answer(Id invitationId, String question, String text, Decimal numberValue) {
            this.invitationId = invitationId == null ? null : String.valueOf(invitationId);
            this.question = question;
            this.text = text;
            this.numberValue = numberValue;
        }
    }
}