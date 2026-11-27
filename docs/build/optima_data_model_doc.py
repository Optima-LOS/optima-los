"""Builds the Optima PoC Data Model document (Word).

Usage:  python docs/build/optima_data_model_doc.py <diagram_dir> <output.docx>
Diagrams and field lists come from optima_data_model_diagrams.py (run it first with the same <diagram_dir>).
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from docx.enum.section import WD_ORIENT, WD_SECTION  # noqa: E402
from docx.shared import Cm  # noqa: E402
from optima_docx import OptimaDoc, WIDTH  # noqa: E402
from optima_data_model_diagrams import MODEL, KIND  # noqa: E402

img, out = sys.argv[1], sys.argv[2]
d = OptimaDoc("Optima Digital Origination PoC · Data Model · v1.0")
LANDSCAPE_WIDTH = 25.0


def orientation(landscape):
    sec = d.doc.add_section(WD_SECTION.NEW_PAGE)
    sec.orientation = WD_ORIENT.LANDSCAPE if landscape else WD_ORIENT.PORTRAIT
    sec.page_width, sec.page_height = (Cm(29.7), Cm(21)) if landscape else (Cm(21), Cm(29.7))
    sec.left_margin = sec.right_margin = Cm(1.7)
    sec.top_margin = sec.bottom_margin = Cm(1.4)


def pic(name, caption, width):
    d.image(os.path.join(img, name + ".png"), caption, width)


# ---------------------------------------------------------------- cover
d.title("OPTIMA DIGITAL ORIGINATION POC", "Data Model",
        "Version 1.0 · 22 October 2026 · Source: force-app on branch new-org, PoC org newOrg · The Ksquare Group · Internal")

d.h1("1. Purpose")
d.para("This document describes the objects the Optima PoC uses today, how they connect and which fields they hold. "
       "It was read from the deployed metadata: every lookup and master-detail field in `force-app`, plus the Apex classes "
       "that create each record. It also compares the build with the data model in the build guide (section 5.2), "
       "so the team can see what is left to build.")
d.bullets([
    ("Diagram 1 ", "shows every object, the relationships between them and the keys that join them."),
    ("Diagram 2 ", "(three parts) shows the same objects with their fields."),
    ("Sections 5–7 ", "list each object's purpose, every field, and the gaps against the guide."),
])

d.h1("2. How to read the diagrams")
d.table(["Mark", "Meaning"], [
    ["PK", "Primary key: the record `Id` (custom metadata: `DeveloperName`)."],
    ["FK", "Lookup: the child holds the parent's Id. Deleting the parent leaves the child."],
    ["MD", "Master-detail: the child is deleted with its parent, and sharing follows the parent. Drawn as a heavy line."],
    ["UK", "Business key, unique in practice: application number, DUI, product code."],
    ["Dotted line", "Matched by value, with no lookup field (for example the product code)."],
    ["1 / N / 0..1", "How many records are on each end of the relationship."],
    ["Green field name", "Field added on 22 October 2026."],
], [3.2, 14.4])
d.table(["Colour", "Kind of object"], [[KIND[k][0], {
    "std": "Standard Salesforce, Financial Services Cloud or Digital Origination object",
    "custom": "Custom object built for the PoC (__c)",
    "mdt": "Custom metadata type (__mdt): configuration deployed with the code, read by Apex and formulas",
    "file": "Standard platform object: users and files"}[k]] for k in ("std", "custom", "mdt", "file")], [4, 13.6])

d.h2("Keys that join the model")
d.table(["Key", "Where it lives", "What it joins"], [
    ["Record Id", "Every object", "All lookups and master-detail fields"],
    ["Application number", "`ApplicationForm.Name` (AF-000xxxxx)", "What applicants, Slack and the agent use to name an application"],
    ["DUI", "`Account.DUI_Number__c` (external id), `Lead.DUI_Number__c`, `Applicant.DUI_Number__c`",
     "The same person across Lead, Applicant and customer; also `Mock_Verification__mdt.DUI__c`"],
    ["Product code", "`Product2.ProductCode`", "= `ApplicationForm.Product_Code__c` = `Optima_Product__mdt.DeveloperName` = "
     "`Product_Policy__mdt.Product_Code__c` (for example `Loan_Working_Capital`)"],
    ["Customer email", "`Account.PersonEmail`", "Reuses an existing customer when the same person applies again"],
], [3.4, 6.6, 7.6])

# ---------------------------------------------------------------- diagrams (landscape)
orientation(True)
d.h1("3. Diagram 1 · Objects, relationships and keys")
pic("dm_relationships", "Diagram 1. Every object the PoC uses, with the field that holds each link.", LANDSCAPE_WIDTH)

d.h1("4. Diagram 2 · Objects with fields")
d.h2("4.1 Prospect and customer")
pic("dm_prospect", "Diagram 2a. Lead, Person Account, Opportunity and identity documents. ApplicationForm shows key fields only; "
    "its full field list is in 4.2.", LANDSCAPE_WIDTH)
d.page_break()
d.h2("4.2 Loan application")
pic("dm_application", "Diagram 2b. The application and everything that hangs off it.", 18.5)
d.page_break()
d.h2("4.3 Product catalog and policy configuration")
pic("dm_catalog", "Diagram 2c. Products, their required documents and verification rules, and the policy metadata added on 22 October.",
    23.5)
orientation(False)

# ---------------------------------------------------------------- relationships list
d.h1("5. Relationships")
d.table(["Child object", "Field", "Parent", "Type", "Set by"], [
    ["ApplicationForm", "`Lead__c` / `LeadId`", "Lead", "Lookup", "Portal registration"],
    ["Lead", "`Latest_Application__c`", "ApplicationForm", "Lookup", "Portal (most recent application)"],
    ["Lead", "`ConvertedAccountId`", "Account", "Conversion", "OptimaCustomerService on submission"],
    ["ApplicationForm", "`AccountId`", "Account", "Lookup", "OptimaCustomerService"],
    ["ApplicationForm", "`OpportunityId`", "Opportunity", "Lookup", "OptimaCustomerService"],
    ["ApplicationForm", "`Product__c`", "Product2", "Lookup", "Portal product choice"],
    ["ApplicationForm", "`Primary_Applicant__c`", "Applicant", "Lookup", "Portal"],
    ["ApplicationForm", "`OwnerId`", "User / Queue", "Owner", "Routing, Omni-Channel, Assign to me"],
    ["ApplicationForm", "`Officer_Reviewed_By__c`, `Manager_Reviewed_By__c`, `Credit_Grade_Fetched_By__c`", "User", "Lookup",
     "LoanReviewService, Fetch Credit Grade"],
    ["Applicant", "`ApplicationFormId`", "ApplicationForm", "Master-detail", "Portal"],
    ["Applicant", "`Lead__c`", "Lead", "Lookup", "Portal"],
    ["Applicant", "`AccountId`", "Account", "Lookup", "Final approval (OptimaLendingRecords)"],
    ["PartyIncome", "`PartyId`", "Applicant", "Lookup", "Submission (OptimaLendingRecords)"],
    ["ApplicationFormProduct", "`ApplicationFormId`", "ApplicationForm", "Master-detail", "OptimaApplicationFormSync"],
    ["ApplicationFormProduct", "`ProductId`", "Product2", "Lookup", "OptimaApplicationFormSync"],
    ["DocumentChecklistItem", "`ParentRecordId`", "ApplicationForm", "Lookup", "Portal (one per required document)"],
    ["DocumentChecklistItem", "`Application_Applicant__c`", "Applicant", "Lookup", "Portal"],
    ["DocumentChecklistItem", "`Product_Document__c`", "Product_Document__c", "Lookup", "Portal"],
    ["DocumentChecklistItem", "`Content_Document_Id__c`", "ContentDocument", "Id in text", "Portal upload"],
    ["Opportunity", "`AccountId`", "Account", "Lookup", "OptimaCustomerService"],
    ["IdentityDocument", "`RelatedLegalEntityId`", "Account", "Lookup", "Final approval (DUI and NIT)"],
    ["Application_Review__c", "`Application__c`", "ApplicationForm", "Lookup", "LoanReviewService, every decision"],
    ["Application_Review__c", "`Reviewed_By__c`", "User", "Lookup", "LoanReviewService"],
    ["Optima_Email_Verification__c", "`Application__c`", "ApplicationForm", "Lookup", "OptimaOtpService"],
    ["Product_Document__c", "`Product__c`", "Product2", "Lookup", "Data load"],
    ["Document_Verification_Rule__c", "`Product_Document__c`", "Product_Document__c", "Master-detail", "Data load"],
    ["Product_Policy__mdt", "`Product_Code__c`", "Product2 (by value)", "Value match", "Metadata"],
    ["Mock_Verification__mdt", "`DUI__c`", "Applicant (by value)", "Value match", "Metadata"],
], [3.6, 4.6, 3.0, 2.2, 4.2])

# ---------------------------------------------------------------- catalogue
d.h1("6. Object catalogue")
creators = {
    "Lead": "OptimaPortalService", "Account": "OptimaCustomerService", "Opportunity": "OptimaCustomerService",
    "IdentityDocument": "OptimaLendingRecords", "ApplicationForm": "OptimaPortalService", "Applicant": "OptimaPortalService",
    "PartyIncome": "OptimaLendingRecords", "ApplicationFormProduct": "OptimaApplicationFormSync",
    "DocumentChecklistItem": "OptimaPortalService", "Application_Review__c": "LoanReviewService",
    "Optima_Email_Verification__c": "OptimaOtpService", "Product2": "Data load", "Product_Document__c": "Data load",
    "Document_Verification_Rule__c": "Data load", "Product_Policy__mdt": "Metadata (22 Oct)",
    "SSF_Category_Rule__mdt": "Metadata (22 Oct)", "Approval_Tier__mdt": "Metadata (22 Oct)", "Mock_Verification__mdt": "Metadata (22 Oct)",
}
rows = [[name, KIND[kind][0], purpose, creators[name]] for name, (kind, purpose, _) in MODEL.items()]
rows += [
    ["Optima_Product__mdt, Optima_Document_Requirement__mdt, Optima_Portal_Setting__mdt", "Custom metadata",
     "Portal catalog text, required documents per product, OTP / email / site settings", "Metadata"],
    ["Optima_Copilot_Pending__c, Optima_Copilot_Setting__c", "Custom", "Slack Copilot confirmations and the Slack signing secret",
     "OptimaCopilotService"],
    ["Task, ContentDocument, ContentDocumentLink", "Standard", "Officer follow-ups; uploaded files and their link to the application",
     "Officers; portal uploads"],
    ["5 platform events: Optima_Customer_Request__e, Optima_Route_Request__e, Optima_OTP_Email__e, Optima_Slack_Message__e, "
     "Optima_Copilot_Request__e", "Platform event",
     "Hand work from the website guest user (or Slack) to an internal user: lead conversion, routing, OTP email, Slack posts, Copilot",
     "Triggers"],
]
d.table(["Object", "Kind", "What it holds", "Created by"], rows, [4.6, 2.4, 7.4, 3.2])

# ---------------------------------------------------------------- field reference
d.h1("7. Field reference")
d.para("Every field the PoC uses, by object. Standard fields are listed only where the code uses them. "
       "**new** = added on 22 October 2026.")
for name, (kind, purpose, fields) in MODEL.items():
    d.h2(f"{name}  ·  {KIND[kind][0]}")
    d.para(purpose, after=4)
    d.table(["Field", "Type", "Key", "Notes"],
            [[f"`{f}`" if "," not in f and " " not in f else f, t, k, "**new**" if n == "new" else n] for f, t, k, n in fields],
            [6.2, 4.4, 1.2, 5.8], size=8.5)

# ---------------------------------------------------------------- comparison
d.h1("8. Compared with the build guide (section 5.2)")
d.table(["Guide object", "Status", "Notes"], [
    ["Lead + custom fields", "Done", "All guide fields exist since 22 Oct. The DUI field is `DUI_Number__c`."],
    ["Person Account, Opportunity", "Done", "Created by lead conversion on submission. Stage names are English "
     "(Application Submitted … Closed Won / Lost), not the guide's Spanish stages."],
    ["ApplicationForm, Applicant, ApplicationFormProduct", "Done", "One product line per application."],
    ["DocumentChecklistItem", "Done", "Statuses New / Pending / Accepted / Rejected; linked to the product's document list."],
    ["PartyIncome", "In progress", "Monthly income only; no business sales figure."],
    ["Product_Policy, SSF_Category_Rule, Approval_Tier, Mock_Verification", "Done",
     "Added 22 Oct. Not yet read by the credit engine, verifications or Slack routing."],
    ["Credit_Decision__c", "Optional", "Replaced by Application_Review__c, which has no reason code, conditions or channel fields."],
    ["Credit fields (Risk_Grade, Net_Surplus, Recommended_Amount, Installment, TEA, Deviation)", "In progress",
     "Credit_Grade, Credit_Category, Repayment_Capacity and Approved_Amount exist on ApplicationForm. "
     "Surplus, recommended amount, installment, TEA and deviation do not."],
    ["Verification fields on ApplicationForm", "Planned", "DUI_Verification, Bureau_Result, SSF_Category, AML_Result, Verified_At."],
    ["PartyExpense, PartyFinancialLiability, PartyFinancialAsset, Collateral", "Planned",
     "Needed for the net surplus (business costs, household expenses, debts) and for the guarantor."],
    ["Repayment_Schedule_Line__c", "Planned", "LoanScheduleService already calculates the lines; the object to store them does not exist."],
    ["FinancialAccount, FinancialAccountParty", "Done",
     "Added 22 Oct: Demo_Data, Application_Form, Days_Past_Due, Balance, Payments_Made; Type value Time Deposit (DPF). "
     "22 customers from Optima_PoC_Fictitious_Applicants.xlsx, 46 mocked core accounts (scripts/apex/seed_customer_360.apex)."],
    ["Non_Financial_Enrollment__c", "Done", "Added 22 Oct: workshops, business advisory, digital payments (12 seeded)."],
    ["Campaign, CampaignMember", "Planned", "Feria campaign hierarchy and member statuses."],
], [5.6, 2.4, 9.6], status_col=1)
d.callout("Status colours: Done = built and deployed; In progress = partly built; Planned = not built yet; "
          "Optional = covered another way.", fill="F1F0F6", lead="")

d.h1("9. What to add next")
d.steps([
    "**Expenses and debts (P0):** PartyExpense and PartyFinancialLiability (or fields on the application) so the credit engine can "
    "compute María's $580 net surplus.",
    "**Credit result fields (P0):** Net_Surplus, Installment, Capacity_Ratio, Recommended_Amount, Deviation and TEA, written by the "
    "credit engine from Product_Policy__mdt.",
    "**Verification fields (P1):** DUI, bureau, SSF category and AML results from Mock_Verification__mdt, all labelled simulado.",
    "**Repayment_Schedule_Line__c (P2):** master-detail to the application, filled by LoanScheduleService.",
    "**Campaigns (P1):** the Feria campaign hierarchy, so leads and conversions report by campaign.",
])

d.h1("10. Change log")
d.table(["Version", "Date", "Change"], [
    ["1.0", "22 Oct 2026", "First version: model read from force-app after the 22 Oct deployment (lead fields, demo flag, "
     "policy metadata, Optima_PoC permission set)."],
], [2, 3, 12.6])

d.save(out)
