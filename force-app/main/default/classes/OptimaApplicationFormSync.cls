/**
 * Keeps the standard Digital Lending fields of an Optima application in step with the Optima fields:
 * - Stage follows Status__c, UsageType follows the product type, LeadId follows Lead__c,
 *   SubmissionDate follows Submitted_Date__c (which keeps the exact time),
 * - one ApplicationFormProduct line holds the product, requested amount, term and initial deposit.
 * The application number is the standard auto-number Name (AF-00001001).
 */
public without sharing class OptimaApplicationFormSync {

    @TestVisible
    private static final Map<String, String> STAGE_BY_STATUS = new Map<String, String>{
        'Registered' => 'Initiated',
        'In Progress' => 'In Progress',
        'Submitted' => 'Submitted',
        'Under Review' => 'In Review',
        'Pending Manager Approval' => 'In Review',
        'More Information Required' => 'On Hold',
        'Approved' => 'Approved',
        'Rejected' => 'Rejected'
    };

    public static void beforeSave(List<ApplicationForm> forms) {
        for (ApplicationForm f : forms) {
            if (STAGE_BY_STATUS.containsKey(f.Status__c)) {
                f.Stage = STAGE_BY_STATUS.get(f.Status__c);
            }
            if (f.Product_Type__c == 'Loan') {
                f.UsageType = 'LoanOrigination';
            } else if (f.Product_Type__c == 'Savings') {
                f.UsageType = 'DepositOrigination';
            } else if (String.isBlank(f.UsageType)) {
                f.UsageType = 'LoanOrigination';
            }
            if (f.Lead__c != null) {
                f.LeadId = f.Lead__c;
            }
            f.SubmissionDate = f.Submitted_Date__c?.date();
        }
    }

    public static void afterSave(List<ApplicationForm> forms, Map<Id, ApplicationForm> oldMap) {
        List<ApplicationForm> productChanged = new List<ApplicationForm>();
        for (ApplicationForm f : forms) {
            ApplicationForm old = oldMap?.get(f.Id);
            if (f.Product__c != null && (old == null || old.Product__c != f.Product__c
                || old.Requested_Amount__c != f.Requested_Amount__c || old.Term_Months__c != f.Term_Months__c
                || old.Initial_Deposit__c != f.Initial_Deposit__c)) {
                productChanged.add(f);
            }
        }
        if (productChanged.isEmpty()) {
            return;
        }
        Map<Id, ApplicationForm> byId = new Map<Id, ApplicationForm>(productChanged);
        Map<Id, Id> lineByForm = new Map<Id, Id>();
        for (ApplicationFormProduct line : [
            SELECT Id, ApplicationFormId FROM ApplicationFormProduct WHERE ApplicationFormId IN :byId.keySet() WITH SYSTEM_MODE
        ]) {
            lineByForm.put(line.ApplicationFormId, line.Id);
        }
        List<ApplicationFormProduct> lines = new List<ApplicationFormProduct>();
        for (ApplicationForm f : productChanged) {
            ApplicationFormProduct line = lineByForm.containsKey(f.Id)
                ? new ApplicationFormProduct(Id = lineByForm.get(f.Id))
                : new ApplicationFormProduct(ApplicationFormId = f.Id);
            line.ProductId = f.Product__c;
            line.RequestedAmount = f.Requested_Amount__c;
            line.RequestedTerm = f.Term_Months__c == null ? null : f.Term_Months__c.intValue();
            line.InitialDepositAmount = f.Initial_Deposit__c;
            lines.add(line);
        }
        Database.upsert(lines, AccessLevel.SYSTEM_MODE);
    }
}
