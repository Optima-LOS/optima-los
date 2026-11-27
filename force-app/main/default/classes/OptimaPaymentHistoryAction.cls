/** Agent action (Olivia), sensitive and read-only: see OptimaSensitiveLoanService. */
public with sharing class OptimaPaymentHistoryAction {

    @InvocableMethod(label='Get Optima Payment History' description='The latest payments received on one of the loans of the verified customer, with principal and interest. Only after the mobile code check.')
    public static List<OptimaSensitiveLoanService.Response> run(List<OptimaSensitiveLoanService.Request> requests) {
        return OptimaSensitiveLoanService.run(requests, OptimaSensitiveLoanService.PAYMENTS);
    }
}