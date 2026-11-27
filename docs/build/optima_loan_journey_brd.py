"""Builds the Optima Loan Application Journey BRD (business-friendly, non-technical).

Usage:  python docs/build/optima_loan_journey_brd.py <diagram_dir> <output.docx>
Diagrams come from optima_flow_diagrams.py: overview, apply_submit, assignment, officer_review, more_info, manager.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from docx.shared import Pt  # noqa: E402
from optima_docx import OptimaDoc, WIDTH, GREEN  # noqa: E402

img, out = sys.argv[1], sys.argv[2]
W = WIDTH
d = OptimaDoc("Optima Digital Loan Origination · Loan Application Journey BRD · v1.1")


def pic(name, caption, width=W):
    d.image(os.path.join(img, name + ".png"), caption, width)


def status_line(app, opp):
    p = d.para(after=6)
    r = p.add_run("Status after this stage:  ")
    r.bold, r.font.size, r.font.color.rgb = True, Pt(9), GREEN
    d._rich(p, f"Application → **{app}**   ·   Opportunity → **{opp}**", size=9)


# ------------------------------------------------------------------ cover
d.title("OPTIMA DIGITAL LOAN ORIGINATION", "Loan Application Journey · Business Requirements",
        "Version 1.1 · 21 October 2026 · Owner: Mahesh Cheegiti (Ksquare) · Applies to: micro-entrepreneur loans through the Optima portal")

# ------------------------------------------------------------------ 1
d.h1("1. Purpose")
d.para("This document describes, in plain language, how a loan application moves through Optima: from the moment a "
       "micro-entrepreneur applies on the Optima portal until the loan is approved (or rejected) and the applicant "
       "receives the outcome. It shows who does each step, what the applicant and staff see, and how the team is kept "
       "informed in Slack and by email.")

d.h1("2. Who Is Involved")
d.table(["Who", "Role in the journey"], [
    ("Applicant", "A micro-entrepreneur who applies for a loan on the Optima portal, fills the form, uploads KYC documents and responds to requests."),
    ("Optima (automatic)", "Creates records, moves statuses, offers work to available officers and sends emails."),
    ("Loan Officer", "Reviews the application, verifies documents, checks the credit risk, and either sends it to the manager, asks for more information or rejects it."),
    ("Loan Manager", "Makes the final decision on applications recommended by the loan officer."),
    ("Slack – Loan Review channel", "Keeps the whole team informed at every key step; officers can also pick up applications from here."),
], [4.2, W - 4.2])

d.h2("How to read the diagrams")
d.bullets([
    ("Columns: ", "each coloured column shows who does the step: Applicant, Optima (automatic), Loan Officer, Loan Manager or Slack."),
    ("Diamonds: ", "a decision, with each way out labelled (for example Yes / No, or High / Low / Medium)."),
    ("Green text: ", "the status the Application and Opportunity move to at that step."),
    ("Dashed purple arrows: ", "a Slack notification."),
    ("Green and red rounded boxes: ", "a successful or unsuccessful outcome."),
])

# ------------------------------------------------------------------ 3
d.page_break()
d.h1("3. The Journey at a Glance")
pic("overview", "Figure 1 – The full loan journey, from application to approval", width=15.6)

# ------------------------------------------------------------------ 4
d.page_break()
d.h1("4. Status Tracker")
d.para("Two records move together: the **Application** (what the applicant filled in) and the **Opportunity** "
       "(the sales view of the same loan). This table shows where both stand at each stage.")
d.table(["Stage", "What has just happened", "Application status", "Opportunity stage"], [
    ("1. Apply", "Applicant has started on the portal", "Registered", "— (not yet created; a Lead exists)"),
    ("2. Submit", "Applicant submitted the completed form", "Submitted", "Application Submitted"),
    ("3. Assign", "A loan officer took the application", "Under Review", "Under Review"),
    ("4A. More information", "Officer asked the applicant for corrections", "Under Review (waiting for applicant)", "Under Review"),
    ("4B. Rejected", "High credit risk, or officer rejected", "Rejected", "Closed Lost"),
    ("4C. Sent to manager", "Low or medium risk, approved for manager review", "Manager Approval", "Awaiting Approval"),
    ("5–6. Approved", "Manager approved the loan", "Approved", "Closed Won"),
], [3.4, 5.8, 4.2, W - 13.4])

# ------------------------------------------------------------------ 5
d.h1("5. Stage by Stage")

# 5.1 + 5.2
d.h2("Stages 1 and 2 – Applicant applies and submits")
d.para("A micro-entrepreneur applies on the Optima portal. Optima creates a **Lead** and an **Application** "
       "(status **Registered**) and emails a link to the form. The applicant can fill the form straight away or "
       "later from the email link: they complete the **first tab**, upload the **KYC documents**, give **consent** "
       "and click **Submit Application**. Optima then converts the Lead, creates an **Opportunity**, and sends the "
       "application to the **Loan Review Queue**.")
status_line("Submitted", "Application Submitted")
pic("apply_submit", "Figure 2 – Applying and submitting", width=6.0)

# 5.3
d.page_break()
d.h2("Stage 3 – Application is assigned to a loan officer")
d.para("Optima offers the new application to a loan officer who is **online**. At the same time it is posted in the "
       "Slack **Loan Review channel**, where any officer can click **Assign to me**.")
pic("assignment", "Figure 3 – Assigning the application to a loan officer", width=11.5)
d.callout("If the officer does **not accept within 2 minutes**, the application is automatically offered to **another available officer**. "
          "Whichever happens first – accepted in Optima or assigned in Slack – that officer owns the application.",
          fill="FFF6E0", lead="Rule: ")
status_line("Under Review", "Under Review")

# 5.4
d.page_break()
d.h2("Stage 4 – Loan officer reviews the application")
d.para("The officer clicks **Verify Documents** in the Documents section of the Application and verifies every document. "
       "They then check the applicant's **party credit profile** – the credit report is assessed against the "
       "**business rules (BRE)**, which give a **risk level**.")
pic("officer_review", "Figure 4 – Officer review: documents, then credit risk", width=11.5)
d.para("The credit risk level decides what the officer does next:", bold=True)
d.table(["Risk level", "Officer action", "Result"], [
    ("Low", "Click **Approve for Manager Review**", "Goes to the manager (4C)"),
    ("Medium", "Click **Approve for Manager Review**", "Goes to the manager (4C)"),
    ("High", "Click **Reject Application**", "Application rejected (4B)"),
], [3.0, 7.6, W - 10.6])

d.h3("4A – Ask the applicant for more information")
d.para("Used when a document or detail is missing or incorrect. The officer clicks **Reject**; Optima fills in the "
       "reasons from the **checklist items that are not ticked**. The officer can add more reasons and clicks "
       "**Request More Information**. The applicant receives an email listing everything to correct, clicks "
       "**Update My Application** and resubmits. Slack announces the resubmission and the officer gets a "
       "**direct message** showing the updated documents.")
pic("more_info", "Figure 5 – Requesting more information and resubmission", width=14.0)

d.h3("4B – Reject the application")
d.para("When the credit risk is **High** (or the application otherwise does not qualify), the officer clicks "
       "**Reject Application**. The journey ends.")
status_line("Rejected", "Closed Lost")

d.h3("4C – Approve for Manager Review")
d.para("When the credit risk is **Low** or **Medium**, the officer clicks **Approve for Manager Review**. "
       "The Slack Loan Review channel is notified that the application is waiting for the manager.")
status_line("Manager Approval", "Awaiting Approval")

# 5.5 + 5.6
d.page_break()
d.h2("Stages 5 and 6 – Manager decision and approval")
d.para("The manager **assigns the application to themselves**, clicks **Manager Decision** and **approves** the loan "
       "with comments. The loan is marked approved, Slack announces it, and the applicant receives the "
       "**approval email with the Sanction Letter**, which is also saved in the application's **Related Files**.")
status_line("Approved", "Closed Won")
pic("manager", "Figure 6 – Manager decision and loan approval", width=14.0)

# ------------------------------------------------------------------ 6
d.h1("6. Who Gets Notified, and When")
d.table(["When", "Slack – Loan Review channel", "Slack – direct message", "Email to applicant"], [
    ("Applicant registers", "—", "—", "Link to continue the application"),
    ("Application submitted", "New application posted, with **Assign to me**", "—", "—"),
    ("More information requested", "Yes", "—", "Resubmission request with all details"),
    ("Applicant resubmits", "Resubmission posted", "Officer is told which documents were updated", "—"),
    ("Sent to manager", "Yes – waiting for manager", "—", "—"),
    ("Loan approved", "Yes – loan approved", "—", "Approval email with Sanction Letter"),
], [3.8, 5.0, 4.2, W - 13.0])

# ------------------------------------------------------------------ 7
d.h1("7. Key Business Rules")
d.bullets([
    ("Who can apply: ", "this journey covers micro-entrepreneur applicants on the Optima portal."),
    ("Before submitting: ", "the applicant must complete the first tab, upload KYC documents and give consent."),
    ("Fair assignment: ", "a new application is offered to an online loan officer; if not accepted within 2 minutes it goes to another officer."),
    ("Pick up from Slack: ", "any loan officer can assign an application to themselves from the Slack Loan Review channel."),
    ("Reasons are always given: ", "when asking for more information, the reasons come from the unticked checklist items plus any notes the officer adds, and the applicant sees all of them."),
    ("Documents first: ", "all documents must be verified before the credit profile is assessed."),
    ("Credit risk decides the path: ", "Low or Medium risk goes to the manager for approval; High risk is rejected."),
    ("Final approval is the manager's: ", "only the loan manager can approve the loan, and must add comments."),
    ("Records stay in step: ", "the Application status and Opportunity stage always move together (see section 4)."),
    ("Proof of approval: ", "the Sanction Letter is emailed to the applicant and kept in the application's Related Files."),
])

d.h1("8. Glossary")
d.table(["Term", "Meaning"], [
    ("Optima portal", "The public website where applicants apply for and track their loan."),
    ("Lead", "A prospective customer record created when someone first applies."),
    ("Application", "The loan application form and its documents."),
    ("Opportunity", "The record that tracks the loan as a deal, from submission to won or lost."),
    ("KYC documents", "\"Know Your Customer\" identity and business documents the applicant uploads."),
    ("Loan Review Queue", "The shared list of submitted applications waiting for a loan officer."),
    ("Party credit profile", "The applicant's credit report and score."),
    ("BRE rules", "Business Rules Engine – the bank's lending rules that give the credit risk level (Low, Medium or High)."),
    ("Sanction Letter", "The formal letter confirming the approved loan."),
], [4.2, W - 4.2])

d.save(out)
