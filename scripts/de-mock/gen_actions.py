"""Generates the optimaDE versions of the 10 Optima loan agent actions (same names and inputs as force-app)."""
import glob
import os

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'apex', 'classes')
APP = ('loanApplicationId', 'Loan Application', 'Application number (for example AF-00000041) or record Id.', True)

READ = [
    ('SearchLoanApplicationsAction', 'Search Loan Applications',
     'Searches loan applications by application number, applicant name, product or status.',
     [('searchQuery', 'Search Query', 'Application number, applicant name, product name or status.', False)],
     ('loanApplications', 'Loan Applications', 'One line per matching application.'),
     "OptimaDeLoanService.formatList(OptimaDeLoanService.searchApplications(q.searchQuery), "
     "'No loan applications match \"' + q.searchQuery + '\".')", "'Search failed: ' + e.getMessage()"),
    ('GetLoanApplicationDetailsAction', 'Get Loan Application Details',
     'Returns the details of one loan application: status, applicant, product, amount, documents, missing documents and review decisions.',
     [APP], ('applicationDetails', 'Application Details', 'Application details as text.'),
     'OptimaDeLoanService.formatDetails(OptimaDeLoanService.findApplication(q.loanApplicationId))', 'e.getMessage()'),
    ('ListPendingApplicationsAction', 'List Pending Review Applications',
     'Lists applications waiting for a reviewer: Submitted, Under Review or Pending Manager Approval.',
     [('reviewerId', 'Reviewer Id', 'Not used in the demo org; leave blank.', False)],
     ('pendingApplications', 'Pending Applications', 'One line per pending application.'),
     "OptimaDeLoanService.formatList(OptimaDeLoanService.pendingApplications(), 'No applications are waiting for review.')",
     "'Could not list pending applications: ' + e.getMessage()"),
    ('GetApplicationStatusAction', 'Get Loan Application Status',
     'Returns the status, submission date and document progress of one loan application.',
     [APP], ('statusSummary', 'Status Summary', 'Status summary as text.'),
     'OptimaDeLoanService.formatStatus(OptimaDeLoanService.findApplication(q.loanApplicationId))', 'e.getMessage()'),
    ('GetReviewNextStepsAction', 'Get Loan Review Next Steps',
     'Returns the fixed next step in the review process for one application, based on its status and documents.',
     [APP], ('nextSteps', 'Next Steps', 'Next steps as text.'),
     'OptimaDeLoanService.nextSteps(OptimaDeLoanService.findApplication(q.loanApplicationId))', 'e.getMessage()'),
    ('GetMyWorkQueueAction', 'Get My Loan Work Queue',
     "Returns the current user's own loan work: applications they own with document progress and the next step, applicants "
     "waiting to send information, overdue items, applications waiting in the Loan Review and Manager Approval queues, and tasks due.",
     [('focus', 'Focus', 'Optional: "overdue" to list only overdue applications, or leave blank for the full queue.', False)],
     ('myWork', 'My Work', "The user's queue: one line per application with status, documents and next step, then waiting, team queues and tasks."),
     "OptimaDeLoanService.workQueue(q != null && q.focus != null && q.focus.trim().toLowerCase() == 'overdue')",
     "'Could not load your work queue: ' + e.getMessage()"),
]
DECIDE = [
    ('ApproveForManagerReviewAction', 'Approve Loan Application for Manager Review',
     'Loan Officer decision: moves a Submitted or Under Review application to Pending Manager Approval.',
     [('comments', 'Comments', 'Loan Officer review comments.', False)],
     'OptimaDeLoanService.approveForManagerReview(q.loanApplicationId, q.comments)'),
    ('RejectLoanApplicationAction', 'Reject Loan Application',
     'Rejects the application at the current review stage (Loan Officer or Loan Manager) with a reason and closes it.',
     [('rejectionReason', 'Rejection Reason', 'Reason for rejection, as stated by the user.', True)],
     'OptimaDeLoanService.reject(q.loanApplicationId, q.rejectionReason)'),
    ('RequestMoreInformationAction', 'Request More Information',
     'Sets the application to More Information Required and records the documents or corrections the applicant must provide.',
     [('requestedItems', 'Requested Items', 'Documents or corrections needed, as stated by the user.', True)],
     'OptimaDeLoanService.requestMoreInformation(q.loanApplicationId, q.requestedItems)'),
    ('FinalApproveLoanAction', 'Final Approve Loan Application',
     'Loan Manager decision: approves an application Pending Manager Approval and records the approved amount.',
     [('approvedAmount', 'Approved Amount', 'Approved loan amount. Leave blank to approve the requested amount.', False),
      ('comments', 'Comments', 'Loan Manager comments.', False)], None),
]
HDR = '/** optimaDE version for OptiLoanAgent: same name and inputs as the force-app action. Deploy only to optimaDE. */\n'


def esc(t):
    return t.replace("'", "\\'")


def var(name, label, desc, required=False, typ='String'):
    return "        @InvocableVariable(label='%s' description='%s'%s)\n        public %s %s;\n" % (
        esc(label), esc(desc), ' required=true' if required else '', typ, name)


def head(name, ins, outs, label, desc):
    return (HDR + 'public with sharing class %s {\n\n    public class Request {\n%s    }\n\n    public class Response {\n%s    }\n\n'
            "    @InvocableMethod(label='%s' description='%s' category='Optima Loan Assistant')\n"
            '    public static List<Response> run(List<Request> requests) {\n        List<Response> responses = new List<Response>();\n'
            '        for (Request q : requests) {\n            Response r = new Response();\n') % (name, ins, outs, esc(label), esc(desc))


TAIL = '            responses.add(r);\n        }\n        return responses;\n    }\n}\n'

for name, label, desc, ins, out, call, err in READ:
    s = head(name, ''.join(var(*i) for i in ins), var(out[0], out[1], out[2]), label, desc)
    s += '            try {\n                r.%s = %s;\n            } catch (Exception e) {\n                r.%s = %s;\n            }\n' % (out[0], call, out[0], err)
    open(os.path.join(OUT, name + '.cls'), 'w', encoding='utf-8', newline='\n').write(s + TAIL)

for name, label, desc, extra, call in DECIDE:
    outs = var('success', 'Success', 'True only when Salesforce saved the decision.', False, 'Boolean') + \
        var('result', 'Result', 'Message to show the user exactly as returned.')
    s = head(name, ''.join(var(*i) for i in [APP] + extra), outs, label, desc)
    if call is None:
        s += ('            Decimal amount = OptimaDeLoanService.parseAmount(q.approvedAmount);\n'
              '            if (String.isNotBlank(q.approvedAmount) && amount == null) {\n'
              '                r.success = false;\n'
              "                r.result = 'Not completed. \"' + q.approvedAmount + '\" is not a valid amount. No changes were made.';\n"
              '            } else {\n'
              '                OptimaDeLoanService.Outcome o = OptimaDeLoanService.finalApprove(q.loanApplicationId, amount, q.comments);\n'
              '                r.success = o.success;\n                r.result = o.message;\n            }\n')
    else:
        s += '            OptimaDeLoanService.Outcome o = %s;\n            r.success = o.success;\n            r.result = o.message;\n' % call
    open(os.path.join(OUT, name + '.cls'), 'w', encoding='utf-8', newline='\n').write(s + TAIL)

for f in glob.glob(os.path.join(OUT, '*.cls')):
    open(f + '-meta.xml', 'w', newline='\n').write(
        '<?xml version="1.0" encoding="UTF-8"?>\n<ApexClass xmlns="http://soap.sforce.com/2006/04/metadata">\n'
        '    <apiVersion>62.0</apiVersion>\n    <status>Active</status>\n</ApexClass>\n')
print(sorted(os.path.basename(f) for f in glob.glob(os.path.join(OUT, '*.cls'))))
