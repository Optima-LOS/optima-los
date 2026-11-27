/** Agent action (Olivia), sensitive and read-only: see OptimaSensitiveLoanService. */
public with sharing class OptimaPayoffAction {

    @InvocableMethod(label='Get Optima Payoff Amount' description='Estimated amount to pay off one of the loans of the verified customer today (balance, interest to date, unpaid fees). Only after the mobile code check.')
    public static List<OptimaSensitiveLoanService.Response> run(List<OptimaSensitiveLoanService.Request> requests) {
        return OptimaSensitiveLoanService.run(requests, OptimaSensitiveLoanService.PAYOFF);
    }
}