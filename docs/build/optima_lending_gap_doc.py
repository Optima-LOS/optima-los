"""Builds the Optima Digital Lending Gap Analysis and Target Architecture document (Word).

Usage:  python docs/build/optima_lending_gap_doc.py <diagram_dir> <output.docx>
Diagrams come from optima_lending_gap_diagrams.py (run it first with the same <diagram_dir>).
Object availability was read from optimapartnerorg with `sf sobject list` on 30 Oct 2026.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from optima_docx import OptimaDoc  # noqa: E402

img, out = sys.argv[1], sys.argv[2]
d = OptimaDoc("Optima Digital Origination PoC · Lending Gap Analysis · v1.0")


def pic(name, caption, width=17.6):
    d.image(os.path.join(img, name + ".png"), caption, width)


# ---------------------------------------------------------------- cover
d.title("OPTIMA DIGITAL ORIGINATION POC", "Digital Lending Data Model: Gap Analysis and Target Architecture",
        "Version 1.0 · 30 October 2026 · Source: force-app on branch new-org, PoC org optimapartnerorg · "
        "The Ksquare Group · Internal")

d.h1("1. Why the data model matters now")
d.para("The Optima PoC uses **11 of the roughly 40** standard Financial Services Cloud (FSC) lending objects available in "
       "`optimapartnerorg`. The rest of the lending data sits in custom fields on `Applicant` and `ApplicationForm`. "
       "Moving that data onto the standard objects is the base for all three concerns the prospect (Marcelo) raised after the demo.")
d.table(["Prospect concern", "Why standard objects matter"], [
    ["One place for data held in other systems",
     "Core banking, bureau and AML data lands on objects FSC already defines (Party Profile, Financial Account, Credit Profile). "
     "Future integrations (MuleSoft, Data Cloud FSC data kits) map to them without custom work."],
    ["Each role sees the right data, with access control",
     "Compliant Data Sharing, FSC record pages and the Actionable Relationship Center work on the standard objects and "
     "relationships, not on custom fields."],
    ["Acting on data with rules, reporting and export",
     "Standard report types, the Business Rules Engine and Action Plans read standard objects directly. One customer's income, "
     "debt and loans can be reported across products."],
], [5.2, 12.4])
d.callout("Mock data stays for the PoC; the prospect has no live systems connected yet. The change is **where** the mocked "
          "data is stored, not where it comes from.", fill="F1F0F6", lead="Scope: ")

# ---------------------------------------------------------------- current
d.h1("2. Current PoC architecture")
d.para("The PoC runs the full loan journey across four channels. The data underneath is split: core records are standard, "
       "but customer financial data and verification results sit in custom fields.")
pic("lg_current", "Diagram 1. The Optima PoC today: channels, platform logic and data.")

# ---------------------------------------------------------------- coverage
d.h1("3. Standard object coverage today")
d.para("We use the core of the application model correctly. The gaps are customer financial data, verification results, "
       "consent and the booked loan. Every object below was confirmed available in `optimapartnerorg` on 30 October 2026.")

d.h2("3.1 Standard objects already in use")
d.table(["Area", "Standard object", "How the PoC uses it"], [
    ["Customer", "Account (Person Account), Contact", "Customer 360 record, portal user"],
    ["Pipeline", "Lead, Opportunity", "Pre-qualification, lead sync, one opportunity per application"],
    ["Application", "ApplicationForm, ApplicationFormProduct, Applicant", "Loan application, product line, primary applicant"],
    ["Documents", "DocumentChecklistItem, DocumentCategory, ContentDocument", "Required documents per product, uploads"],
    ["Party data", "PartyIncome, IdentityDocument", "Income written at submit; DUI and NIT written at final approval (`OptimaLendingRecords`)"],
    ["Booked loan", "FinancialAccount, FinancialAccountParty", "Loan account after approval, shown on Customer 360"],
    ["Rules", "ExpressionSet, DecisionMatrix", "Credit grade (`Optima_Credit_Grade`)"],
    ["Activity", "Task, EmailMessage", "Follow-ups, customer emails"],
], [2.8, 6.2, 8.6])

d.h2("3.2 Gaps: custom fields that duplicate standard objects")
d.table(["Data today (custom)", "Standard object to use", "Priority"], [
    ["`Applicant`: Employer_Business_Name, Employment_Type, Occupation, Years_In_Business", "**PersonEmployment**", "High"],
    ["`Applicant`: Monthly_Income (also written to PartyIncome)", "**PartyIncome** as the only home, plus **PartyExpense**", "High"],
    ["Bureau data in `Mock_Verification__mdt` (Active_Credits, Arrears_60_Plus, Bureau_Debt_Payment)",
     "**PartyCreditProfile**, plus PartyFinancialLiability per bureau debt", "High"],
    ["AML and RNPN results in `Mock_Verification__mdt`",
     "**PartyScreeningSummary** / PartyScreeningStep, **PartyIdentityVerification** / PartyIdentityVerificationStep", "High"],
    ["`ApplicationForm`: Credit_Grade, Credit_Grade_Outcome, Repayment_Capacity", "**ApplicationFormEvaluation**", "High"],
    ["`FinancialAccount`: Balance, Days_Past_Due, Payments_Made",
     "**FinancialAccountBalance**, **FinancialAccountTransaction**, FinancialAccountStatement", "High"],
    ["`Applicant`: Address_Line, Municipality, Department", "**PartyProfileAddress** (or ContactPointAddress)", "Medium"],
    ["Customer risk (SSF category)", "**PartyProfileRisk**", "Medium"],
    ["`ApplicationForm`: Requested_Amount, Term_Months, Approved_Amount, Product__c",
     "**ApplicationFormProduct** plus ApplicationFormTerm / ApplicationFormProductProposal", "Medium"],
    ["`ApplicationForm`: Privacy_Consent, Declaration_Accepted",
     "**AuthorizationForm** + **AuthorizationFormConsent**, ContactPointTypeConsent", "Medium"],
    ["`Application_Review__c` (officer and manager decisions)",
     "ApplicationFormEvaluation (one row per review stage), or keep as the audit log", "Low"],
    ["`Product_Document__c` + `Optima_Document_Requirement__mdt`", "DocumentType on DocumentChecklistItem, ReceivedDocument", "Low"],
    ["`Optima_Product__mdt` + Product2", "ProductCatalog, ProductCategory, ProductAttributeDefinition", "Low"],
], [7.4, 7.8, 2.4])

d.h2("3.3 Standard objects not used yet (new capability)")
d.table(["Standard object", "What it adds for the demo"], [
    ["ApplicantApplicantRelation, ApplicationFormParticipant", "Co-borrowers and guarantors on one application"],
    ["AccountContactRelation, AccountAccountRelation, PartyRoleRelation", "Household and business-owner relationships on Customer 360"],
    ["PartyFinancialAsset, PartyFinancialLiability", "Full balance sheet for repayment capacity"],
    ["FinancialAccountFee, FinancialAccountMilestone", "Loan fees and repayment milestones"],
    ["Interaction, InteractionSummary", "Branch meetings and call notes, visible to the right roles"],
    ["ActionPlanTemplate, ActionPlan", "Standard onboarding and collections task lists"],
    ["Assessment (Discovery Framework)", "Guided questionnaires, for example a socio-economic assessment"],
], [7.4, 10.2])
d.para("Custom objects with no standard equivalent stay custom: `Non_Financial_Enrollment__c`, `Document_Verification_Rule__c`, "
       "the Slack and Copilot objects, and the routing and portal settings.")

# ---------------------------------------------------------------- target model
d.page_break()
d.h1("4. Target data model")
d.para("The Person Account is the hub, with four layers under it. Every layer uses standard FSC objects only. "
       "Green boxes are objects to add; blue boxes are already in use.")
pic("lg_data_model", "Diagram 2. Target data model. PartyProfileRisk (SSF category) and PartyProfileAddress also belong to the "
    "profile layer; they are left out to keep the picture readable.")

d.h1("5. Target lending flow")
d.para("The journey keeps its current steps. What changes is where each step writes its results. Steps 4, 6 and 7 change "
       "the most: verification results and loan balances move off custom fields onto the Party and Financial Account objects.")
pic("lg_flow", "Diagram 3. Target lending flow, with the standard objects each step writes.")

d.h1("6. Target architecture")
d.para("Data from every source lands in one FSC data model. Every user reaches it through the access layer, and rules, "
       "reports and the agent act on it. This one picture answers all three prospect concerns.")
pic("lg_architecture", "Diagram 4. Target architecture. Sources stay mocked in the PoC; the integration layer and its log show "
    "how the data would arrive.")

# ---------------------------------------------------------------- access
d.h1("7. Access and visibility model")
d.para("The demo opens one customer as four different users and shows four different views. Today 5 objects are Private and "
       "permission sets exist, but no role hierarchy, sharing rules or field restrictions are deployed.")
d.table(["Persona", "Sees which records", "Hidden fields", "Can export", "Main actions"], [
    ["Branch Loan Officer", "Customers and applications in their branch", "None in branch", "No", "Capture, verify documents, recommend"],
    ["Branch Manager", "Everything in their branch (role hierarchy)", "None", "Branch reports", "Approve within tier, reassign"],
    ["Head Office / Credit Committee", "All branches", "None", "Yes", "Final approval, portfolio dashboards"],
    ["Risk and Compliance", "All customers, read only", "None", "Yes", "AML review, 60+ day arrears follow-up"],
    ["Marketing", "Customers who consented", "DUI, NIT, income, bureau, AML", "Segments only", "Campaign lists, cross-sell"],
    ["Customer (portal)", "Own applications and loans", "Internal notes, grade", "No", "Apply, upload, track"],
], [3.4, 4.2, 3.4, 2.4, 4.2])
d.h2("How to build it")
d.steps([
    "**Role hierarchy:** Branch Officer → Branch Manager → Regional → Head Office, with Risk and Marketing as separate branches.",
    "**Record access by branch:** Compliant Data Sharing on Account, ApplicationForm and FinancialAccount if the FSC licence "
    "includes it; otherwise criteria sharing rules on `Branch__c`.",
    "**Field protection:** field-level security in persona permission sets, plus restriction rules for Marketing.",
    "**Export control:** the Export Reports permission only in the Head Office and Risk permission sets.",
    "**Audit:** Field History Tracking on status, amount and grade, to show who changed what.",
])

# ---------------------------------------------------------------- backlog
d.h1("8. Migration plan and backlog")
d.para("Three waves, so the demo works after each one. During the PoC we keep the custom fields and write to both places, "
       "so the portal, LWCs and Slack agent keep working while reads switch over.")
d.table(["Wave", "Item", "Objects", "Effort (rough)", "Status"], [
    ["1. Customer 360 data", "Write bureau, AML and RNPN mock results at verification time",
     "PartyCreditProfile, PartyScreeningSummary, PartyIdentityVerification", "2–3 days", "Planned"],
    ["1. Customer 360 data", "Employment, address, income and expenses as standard records",
     "PersonEmployment, PartyProfileAddress, PartyIncome, PartyExpense", "2 days", "Planned"],
    ["1. Customer 360 data", "Credit grade result as an evaluation record", "ApplicationFormEvaluation", "1 day", "Planned"],
    ["1. Customer 360 data", "Booked loan with balances and payments", "FinancialAccountBalance, FinancialAccountTransaction",
     "2 days", "Planned"],
    ["2. Access and reporting", "Roles, branch sharing or Compliant Data Sharing, persona permission sets, test users",
     "Role, sharing rules", "2–3 days", "Planned"],
    ["2. Access and reporting", "Report types, reports and persona dashboards on the standard objects",
     "Report types, dashboards", "3 days", "Planned"],
    ["2. Access and reporting", "Seed data: 4 branches, ~50 customers, ~100 applications, ~40 loans", "All", "1–2 days", "Planned"],
    ["3. Actions and relationships", "Co-borrower and guarantor", "ApplicantApplicantRelation, ApplicationFormParticipant",
     "2 days", "Planned"],
    ["3. Actions and relationships", "Household and business-owner relationships", "AccountContactRelation, PartyRoleRelation",
     "1 day", "Planned"],
    ["3. Actions and relationships", "Consent records from the portal", "AuthorizationFormConsent", "1 day", "Planned"],
    ["3. Actions and relationships", "Rules on stored data: arrears alert, cross-sell, document reminder",
     "Flows, ActionPlanTemplate", "2–3 days", "Planned"],
    ["3. Actions and relationships", "New Opti agent actions over the standard objects", "Agentforce actions", "2 days", "Planned"],
], [3.2, 5.2, 5.0, 2.2, 2.0], size=8.5, status_col=4)
d.callout("Effort figures are rough estimates, not yet checked against field-level describes of the standard objects.",
          fill="FFF6E0")
d.para("Left out of the PoC: replacing `Product_Document__c` with DocumentType, Product Catalog Management, and the older "
       "mortgage objects (ResidentialLoanApplication, LoanApplicant*). They do not change what the prospect sees.")

# ---------------------------------------------------------------- risks
d.h1("9. Risks and open questions")
d.h2("Risks")
d.bullets([
    ("Licence features. ", "The objects exist in the org, but Compliant Data Sharing, the Actionable Relationship Center and "
     "Data Cloud data kits depend on licence and settings. Check them in Setup before wave 2."),
    ("Field names. ", "Check standard object fields (for example on ApplicationFormEvaluation and PartyCreditProfile) with "
     "`sf sobject describe` before mapping; some are restricted picklists."),
    ("Two copies of the data. ", "Write both from one service class (`OptimaLendingRecords`) and read from the standard object first."),
    ("Shared org. ", "Teammates deploy to the same org: pull from the org before every deploy (Arnav, Khateeja)."),
    ("Spanish. ", "New labels, report names and dashboards need ES translations for JP's demo."),
])
d.h2("Questions for the discovery session (week of 9 November)")
d.steps([
    "Which systems hold customer, loan and payment data today (core banking, bureau, AML list, spreadsheets)?",
    "Is a customer owned by a branch, by an officer, or shared across branches?",
    "Which roles must not see income, bureau or AML data?",
    "Who exports data today, in what format, and to whom?",
    "Do loans have co-borrowers or guarantors?",
    "Which business rules run on existing customers (arrears, renewals, cross-sell)?",
    "Is Marketing Cloud in scope for phase 1 or later?",
])

d.h1("10. Change log")
d.table(["Version", "Date", "Change"], [
    ["1.0", "30 Oct 2026", "First version, after the prospect feedback on the PoC demo. Object list read from optimapartnerorg."],
], [2, 3, 12.6])

d.save(out)
