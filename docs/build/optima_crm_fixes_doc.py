"""Builds the Optima CRM fixes document: change owner, Lead → customer + Opportunity, customer page.

Usage:  python docs/build/optima_crm_fixes_doc.py <diagram_dir> <output.docx>
Diagram: sales_journey.png
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from optima_docx import OptimaDoc, WIDTH  # noqa: E402

img, out = sys.argv[1], sys.argv[2]
W = WIDTH
d = OptimaDoc("Optima Digital Loan Origination · Sales Journey and Customer Fixes · v1.0")
d.title("OPTIMA DIGITAL LOAN ORIGINATION", "Sales Journey and Customer Fixes",
        "Version 1.0 · 21 October 2026 · Owner: Mahesh Cheegiti (Ksquare) · Org: ksquaresolutions (FSC + Digital Lending)")

d.h1("1. Summary")
d.para("Four gaps found in the loan process were fixed before starting Customer 360:")
d.table(["#", "Problem", "What changed", "Status"], [
    ("1", "No way to change the owner of an application", "Change owner button and pop-up on the Optima application page", "Done"),
    ("2", "Applications had no Opportunity, so there was no sales pipeline", "An Opportunity is created on submission and follows the application to Won / Lost", "Done"),
    ("3", "The customer created on approval was a business account named after the company (“Bakery owner”), on the standard page", "Customers are Person Accounts named after the person, with an Optima-style customer page", "Done"),
    ("4", "Leads only converted on approval, and their status never moved", "Lead status follows the application; the Lead converts on submission; Optima Convert on the Lead page", "Done"),
], [0.8, 5.6, 8.0, W - 14.4], size=8.5, status_col=3)

d.image(os.path.join(img, "sales_journey.png"), "Figure 1 · The new sales journey")

# ------------------------------------------------------------------ 1
d.h1("2. Change Owner (fix 1)")
d.para("**Where:** Optima application page → header → **Change owner** (next to Edit). The current owner is now also shown in the header.")
d.steps([
    "Click **Change owner**. A pop-up lists the two queues (Loan Review, Manager Approval) and every active loan officer and loan manager, with their role.",
    "Pick the new owner (the current owner is greyed out) and optionally add a note, e.g. “Going on leave”.",
    "Click **Change owner**. The application moves, a toast confirms it, and the change appears in the review history as **Owner Changed** with the note.",
])
d.table(["Rule", "Detail"], [
    ("Who can", "Loan officers and loan managers (Loan_Officer_Review / Loan_Manager_Decision). Others don't see the button; the server refuses them too."),
    ("Who can receive", "Only the review queues and active officers / managers; anything else is refused."),
    ("When", "While the application is open (not Approved / Rejected)."),
    ("Notifications", "The new owner gets the existing Slack DM “Assigned to you”; everyone's Slack Home refreshes; the Opportunity owner follows (fix 2)."),
], [3.2, W - 3.2], size=8.5)

# ------------------------------------------------------------------ 2
d.page_break()
d.h1("3. Opportunity for Every Application (fix 2)")
d.h2("3.1 What an Opportunity is, and why")
d.para("In Salesforce an **Opportunity** is a deal in the sales pipeline. Advisor pipelines, forecasts and “won $X this month” "
       "reports are built on Opportunities. The Financial Services sales journey is **Lead → Opportunity → Application → loan**, "
       "and the application form has a standard Opportunity field for this link. The client's “FSC Sales Journey” demo needs it.")
d.h2("3.2 How it works now")
d.bullets([
    "**Created** when the application is submitted, together with the customer (fix 3).",
    "**Name:** “<applicant> – <product>”, e.g. “Raghav Juyal – Asset Acquisition Loan”. **Amount:** requested amount. **Close date:** 30 days out. **Lead source:** from the Lead (Web).",
    "**Linked both ways:** the application's Opportunity field, and the customer's Opportunities.",
    "**Owner** follows the application owner (when a person takes it or Change owner is used).",
])
d.table(["Application status", "Opportunity stage", "Probability", "Forecast"], [
    ("Submitted", "Application Submitted (new)", "30%", "Pipeline"),
    ("Under Review · More Information Required", "Under Review (new)", "50%", "Pipeline"),
    ("Pending Manager Approval", "Awaiting Approval (new)", "80%", "Best Case"),
    ("Approved", "Closed Won · amount = approved amount", "100%", "Closed"),
    ("Rejected", "Closed Lost · reason added to the description", "0%", "Omitted"),
], [5.2, 6.4, 2.4, W - 14.0], size=8.5)
d.para("The three new stages were added to the org's Opportunity stage list; the standard stages are unchanged.", size=9)

# ------------------------------------------------------------------ 3
d.h1("4. Customer = Person Account, Optima Page (fix 3)")
d.h2("4.1 What was wrong")
d.bullets([
    "Lead conversion created a **business account** (record type Household) named after the Lead's company, so customer Raghav Juyal became “Bakery owner”; the person was only a contact.",
    "The account opened on the standard Salesforce page.",
])
d.h2("4.2 What happens now")
d.bullets([
    "The customer is a **Person Account** named after the person. The business is kept as **Business Name** on the customer (a separate business account comes with Customer 360).",
    "Details copied from the application (blank values never overwrite):",
])
d.table(["Customer field", "From the application"], [
    ("Name, Email, Mobile / Phone, Date of birth", "Applicant name, email, phone, birth date"),
    ("Mailing address", "Address line, municipality, department, country El Salvador"),
    ("Title (occupation)", "Occupation"),
    ("Business Name · Employment Type · Monthly Income · Years in Business · Preferred Language", "New customer fields, from the same applicant fields"),
    ("Identity documents (DUI, NIT)", "Linked on approval, shown masked (••••1234)"),
], [7.6, W - 7.6], size=8.5)
d.bullets([
    "**Returning customer:** the same email finds the existing Person Account; the new Lead is merged into it and the new application gets its own Opportunity.",
    "**Owner (advisor):** follows the officer who takes the application, until someone assigns the customer by hand.",
])
d.h2("4.3 Optima customer page")
d.para("Opens for every Account in every app (desktop), in the same style as the application and lead pages:")
d.table(["Area", "Content"], [
    ("Header", "Initials, name, Customer / Prospect badge (Customer once a loan is approved), ✓ ID verified, business · city · customer since · advisor, Edit"),
    ("Numbers", "Total approved · Applications · In review · Open pipeline"),
    ("Profile", "Email, mobile, date of birth, occupation, address, language, advisor"),
    ("Business", "Business name, employment type, years in business, monthly income"),
    ("Identity documents", "DUI / NIT masked, issuing authority, Verified"),
    ("Loan applications", "Every application with product, amount, status chip; click to open"),
    ("Opportunities", "Every Opportunity with amount, close date, owner and stage; click to open"),
    ("Tabs below", "Activity, Related, Chatter (standard)"),
], [3.4, W - 3.4], size=8.5)
d.para("**Edit** opens the Optima edit pop-up in four sections: Contact, Personal, Business, Address.", size=9)

# ------------------------------------------------------------------ 4
d.page_break()
d.h1("5. Leads (fix 4)")
d.table(["Moment", "Lead"], [
    ("Website registration", "Lead created, source Web, status **New** (an existing open Lead with the same email is reused)"),
    ("Applicant fills in the form (In Progress)", "Status **Contacted**. A status set by hand (Nurturing, Unqualified) is never overwritten"),
    ("Application submitted", "**Converted** (status Qualified) into the customer (Person Account) + Opportunity"),
    ("Rejected while still a Lead (older applications)", "Unqualified (unchanged behaviour)"),
], [5.6, W - 5.6], size=8.5)
d.bullets([
    "**Lead page → Convert** now uses the same Optima conversion: Person Account (named after the person), plus an Opportunity for the Lead's latest application, then opens the customer page.",
    "The Lead page journey now reads: Registered → Email verified → Application started → Submitted → **Customer and opportunity** → Approved · opportunity won / Rejected · opportunity lost.",
])

d.h1("6. Data Fixed in the Org")
d.table(["Record", "Before", "After"], [
    ("Customer “Bakery owner”", "Business account (Household), person only a contact", "Person Account **Raghav Juyal**, Business Name “Bakery owner”"),
    ("AF-00000013 (Approved)", "No Opportunity", "“Raghav Juyal – Asset Acquisition Loan” · Closed Won · $8,400"),
    ("AF-00000012 (Submitted)", "No Opportunity", "“Dinesh Kumar Gupta – Home Improvement Loan” · Application Submitted · $12,000"),
], [4.2, 5.4, W - 9.6], size=8.5)
d.callout("AF-00000012 (Dinesh Kumar Gupta) and AF-00000013 (Raghav Juyal) were registered with the **same email**, so the system "
          "treats them as one customer and both sit on Raghav Juyal's customer page. For the demo, register different people with different emails.",
          lead="Test data: ")
d.callout("AF-00000006 to AF-00000011 are old test records without a status or Lead; they were left untouched. Delete them if they "
          "clutter the demo pipeline.", lead="Not changed: ")

# ------------------------------------------------------------------ 5
d.h1("7. How It Works (technical)")
d.table(["Component", "Role"], [
    ("OptimaCustomerService", "Lead → Person Account + Opportunity (ensureCustomer), Opportunity stage / owner sync, Lead status sync, Lead page convert"),
    ("Optima_Customer_Request__e + OptimaCustomerRequestTrigger", "On submission the application trigger publishes the request; the subscriber converts as the integration user (mahesh.cheegiti@optima.poc)"),
    ("OptimaApplicationFormTrigger", "Calls OptimaCustomerService.handle after every save (never blocks the save)"),
    ("LoanReviewService.finalApprove", "Makes sure the customer exists (older applications), links ID documents; otherwise hands it to the integration user"),
    ("OptimaApplicationRecordController", "getOwnerOptions, changeOwner (+ Owner Changed history entry)"),
    ("OptimaAccountRecordController + optimaAccountRecord + Optima_Account_Page", "The Optima customer page (desktop View override on Account)"),
    ("OptimaLeadRecordController.convertToCustomer", "Optima Convert on the Lead page"),
    ("Account fields", "Business_Name__c, Employment_Type__c, Monthly_Income__c, Years_In_Business__c, Preferred_Language__c (editable via Optima Loan Agent Access)"),
    ("Opportunity stages", "Application Submitted, Under Review, Awaiting Approval (StandardValueSet OpportunityStage)"),
], [6.4, W - 6.4], size=8.5)
d.callout("A Lead conversion needs the running user to have a default Person Account record type. Officers and managers don't, "
          "so conversion always runs as the integration user (relay event). The Person Account is created with its record type first "
          "and the Lead is merged into it.", fill="E3F2FB", lead="Why a relay? ")

d.h1("8. How to Test")
d.table(["#", "Do", "Expect"], [
    ("1", "Website: register a new person (new email) and start an application", "Lead status New, then Contacted"),
    ("2", "Submit the application", "Within seconds: Lead converted; Person Account named after the person; Opportunity at Application Submitted, linked on the application"),
    ("3", "Open the customer (application → Account, or from the Lead)", "Optima customer page: Prospect badge, profile, business, application, opportunity"),
    ("4", "Application page → **Change owner** → pick an officer", "Owner changes; history shows Owner Changed; Opportunity owner and the officer's Slack DM follow"),
    ("5", "Start Review, then send to the manager", "Opportunity: Under Review, then Awaiting Approval"),
    ("6", "Manager approves (Salesforce or Slack)", "Opportunity Closed Won with the approved amount; customer badge Customer, ✓ ID verified, total approved"),
    ("7", "Another application, rejected", "Opportunity Closed Lost with the reason"),
    ("8", "Lead page → Convert on a Lead without an application", "Person Account named after the person, opened directly"),
], [0.8, 7.0, W - 7.8], size=8.5)

d.h1("9. Next")
d.para("**Customer 360**, built on this page: loans booked as Financial Accounts, savings (deposits), non-financial services and a timeline, "
       "plus “show customer …” in Optima Copilot.", after=4)

d.save(out)
