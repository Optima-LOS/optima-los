/**
 * Works out an application's credit grade for the Fetch Credit Grade button.
 * Error messages are shown only on the internal record page, so they follow the user's language (OptimaLosI18n).
 *
 * The rules live in the Business Rules Engine, not here. Expression set Optima_Credit_Grade:
 * - Repayment capacity = monthly instalment (requested amount / term) as a % of monthly income.
 * - Bureau score -> category A1, A2, A3 or B1 (decision matrix Optima Bureau Category).
 * - Capacity limits for A, B and C per category (decision matrix Optima Grade Thresholds).
 * - Rules A, B, C and D can each be switched on or off (decision matrix Optima Grade Rules, Active = Yes/No).
 *   A switched-off rule is skipped and the next active one applies; Grade is None when none does.
 *
 * The bureau score comes from a mock bureau until a real one is connected (see bureauScore). The mock follows
 * the application's own repayment capacity, so a strong application always grades well and a weak one poorly.
 */
public with sharing class CreditGradeService {

    public static final String EXPRESSION_SET = 'Optima_Credit_Grade';
    public static final List<String> CATEGORIES = new List<String>{ 'A1', 'A2', 'A3', 'B1' };
    // Mock bureau: the capacity (%) up to which each score is given, one score per category band in
    // Optima Bureau Category (750+, 700-749, 650-699, below 650). Above the last limit the score is 620 (B1).
    private static final List<Decimal> MOCK_CAPACITY_LIMITS = new List<Decimal>{ 30, 40, 50 };
    private static final List<Integer> MOCK_SCORES = new List<Integer>{ 780, 720, 670, 620 };
    private static final Decimal MAX_CAPACITY = 999.99; // Repayment_Capacity__c is Percent(5,2)

    /** Tests set this to stand in for the expression set (its rows are org data that tests cannot see). */
    @TestVisible private static Map<String, Object> ruleEngineResult;
    /** The inputs last sent to the expression set, for tests. */
    @TestVisible private static Map<String, Object> lastInputs;

    public class Evaluation {
        @AuraEnabled public String grade;
        @AuraEnabled public String category;
        @AuraEnabled public Decimal capacity;
        @AuraEnabled public String outcome;
    }

    public class CreditGradeException extends Exception {}

    /** True once Fetch Credit Grade has been run; needed before an application can go to the manager. */
    public static Boolean hasGrade(Id applicationId) {
        List<ApplicationForm> rows = [
            SELECT Credit_Grade__c FROM ApplicationForm WHERE Id = :applicationId WITH SYSTEM_MODE
        ];
        return !rows.isEmpty() && String.isNotBlank(rows[0].Credit_Grade__c);
    }

    public static Evaluation evaluate(Decimal requestedAmount, Decimal termMonths, Decimal monthlyIncome) {
        if (requestedAmount == null || requestedAmount <= 0) {
            throw new CreditGradeException(OptimaLosI18n.t('A requested amount is needed to fetch a credit grade.',
                'Se necesita un monto solicitado para consultar la calificación crediticia.'));
        }
        if (termMonths == null || termMonths <= 0) {
            throw new CreditGradeException(OptimaLosI18n.t('A loan term is needed to fetch a credit grade.',
                'Se necesita un plazo del préstamo para consultar la calificación crediticia.'));
        }
        if (monthlyIncome == null || monthlyIncome <= 0) {
            throw new CreditGradeException(OptimaLosI18n.t('The primary applicant\'s monthly income is needed to fetch a credit grade.',
                'Se necesita el ingreso mensual del solicitante principal para consultar la calificación crediticia.'));
        }
        Map<String, Object> out = runRuleEngine(new Map<String, Object>{
            'RequestedAmount' => requestedAmount,
            'TermMonths' => termMonths,
            'MonthlyIncome' => monthlyIncome,
            'BureauScore' => bureauScore(requestedAmount / termMonths / monthlyIncome * 100)
        });
        Evaluation ev = new Evaluation();
        ev.grade = (String) out.get('Grade');
        if (String.isBlank(ev.grade) || ev.grade == 'None') {
            throw new CreditGradeException(OptimaLosI18n.t('No active credit grade rule applies to this application. '
                + 'Ask an admin to check the Optima Grade Rules decision matrix.',
                'Ninguna regla activa de calificación crediticia aplica a esta solicitud. '
                + 'Pida a un administrador que revise la matriz de decisión Optima Grade Rules.'));
        }
        ev.category = (String) out.get('Category');
        ev.capacity = capped(out.get('Capacity'));
        ev.outcome = outcome(ev.grade);
        return ev;
    }

    private static Map<String, Object> runRuleEngine(Map<String, Object> inputs) {
        lastInputs = inputs;
        if (ruleEngineResult != null) {
            return ruleEngineResult;
        }
        Invocable.Action action = Invocable.Action.createCustomAction('runExpressionSet', EXPRESSION_SET);
        for (String name : inputs.keySet()) {
            action.setInvocationParameter(name, inputs.get(name));
        }
        Invocable.Action.Result result = action.invoke()[0];
        if (!result.isSuccess() || result.getOutputParameters() == null) {
            String detail = result.getErrors().isEmpty() ? 'no result' : result.getErrors()[0].getMessage();
            throw new CreditGradeException(OptimaLosI18n.t('The credit rules could not be run ({0}).',
                'No se pudieron ejecutar las reglas de crédito ({0}).', new List<Object>{ detail }));
        }
        return result.getOutputParameters();
    }

    private static Decimal capped(Object capacity) {
        Decimal pct = capacity == null ? 0 : Decimal.valueOf(String.valueOf(capacity)).setScale(2, RoundingMode.HALF_UP);
        return pct > MAX_CAPACITY ? MAX_CAPACITY : pct;
    }

    @TestVisible
    private static String outcome(String grade) {
        switch on grade {
            when 'A', 'B' { return 'Eligible'; }
            when 'C' { return 'Refer'; }
            when else { return 'Decline'; }
        }
    }

    /** Mock bureau: the lower the repayment capacity, the better the score. Replace with the real bureau callout. */
    @TestVisible
    private static Integer bureauScore(Decimal capacity) {
        for (Integer i = 0; i < MOCK_CAPACITY_LIMITS.size(); i++) {
            if (capacity <= MOCK_CAPACITY_LIMITS[i]) {
                return MOCK_SCORES[i];
            }
        }
        return MOCK_SCORES[MOCK_SCORES.size() - 1];
    }
}