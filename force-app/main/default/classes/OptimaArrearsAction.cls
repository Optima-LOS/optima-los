/** Agent action (Olivia), sensitive and read-only: see OptimaSensitiveLoanService. */
public with sharing class OptimaArrearsAction {

    @InvocableMethod(label='Get Optima Arrears and Fees' description='Overdue amount, days late, unpaid fees and the amount to bring one of the loans of the verified customer up to date. Only after the mobile code check.')
    public static List<OptimaSensitiveLoanService.Response> run(List<OptimaSensitiveLoanService.Request> requests) {
        return OptimaSensitiveLoanService.run(requests, OptimaSensitiveLoanService.ARREARS);
    }
}