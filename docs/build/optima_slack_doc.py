"""Builds docs/Optima_Slack_Integration.docx — the living document for the Slack work (all phases).

Usage:  python docs/build/optima_slack_doc.py <output.docx>
Update the PHASES / CHANGELOG data below as each phase moves forward, then rebuild.
"""
import sys
from docx import Document
from docx.enum.table import WD_TABLE_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH, WD_BREAK
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Cm, Pt, RGBColor

OUT = sys.argv[1] if len(sys.argv) > 1 else "Optima_Slack_Integration.docx"
NAVY = RGBColor(0x0A, 0x00, 0x45)
GREEN = RGBColor(0x4A, 0x7D, 0x0F)
GREY = RGBColor(0x5A, 0x58, 0x7A)
WIDTH = 17.6
STATUS_FILL = {"Done": "E6F3D6", "In progress": "E3F2FB", "Planned": "F1F0F6", "Blocked": "FBE4E4"}

# ------------------------------------------------------------------ content
VERSION = "1.2"
UPDATED = "21 October 2026"

PHASES = [
    ("Phase 1", "Notifications: channel buttons, personal DMs, morning digest, applicant information flow", "Done", "20 Oct 2026"),
    ("Phase 2", "Interactive Slack: Optima Copilot chat bot (EN/ES), Approve / Reject pop-ups and Assign to me on posts", "Done", "21 Oct 2026"),
    ("Phase 2b", "/optima slash commands and /optima customer (needs Customer 360)", "Planned", "After Customer 360"),
    ("Phase 3", "Slack App Home: personal dashboard in Optima Copilot (queue, approvals, buttons)", "Done", "21 Oct 2026"),
]

CHANGELOG = [
    ("20 Oct 2026", "1.0", "Phase 1 delivered and tested end to end."),
    ("21 Oct 2026", "1.1", "Phase 2 delivered: Optima Copilot (chat, EN/ES, confirmed decisions) and Slack buttons (Assign to me, Approve / Reject pop-ups). App renamed Optima Copilot. Companion documents: Optima Copilot BRD and Setup Guide."),
    ("21 Oct 2026", "1.2", "Phase 3 delivered: Optima Copilot Home tab for officers (my work, unassigned with Assign to me, tasks) and managers (approvals with Approve / Reject, team pipeline); refreshes on every status or owner change."),
]

# ------------------------------------------------------------------ document setup
doc = Document()
sec = doc.sections[0]
sec.page_width, sec.page_height = Cm(21), Cm(29.7)
sec.left_margin = sec.right_margin = Cm(1.7)
sec.top_margin = sec.bottom_margin = Cm(1.6)
base = doc.styles["Normal"]
base.font.name, base.font.size = "Calibri", Pt(10)
base.element.rPr.rFonts.set(qn("w:eastAsia"), "Calibri")
for name, size in (("Heading 1", 14), ("Heading 2", 11.5)):
    st = doc.styles[name]
    st.font.name, st.font.size, st.font.bold, st.font.color.rgb = "Calibri", Pt(size), True, NAVY
    st.element.rPr.rFonts.set(qn("w:eastAsia"), "Calibri")
    st.paragraph_format.space_before = Pt(10 if name == "Heading 1" else 6)
    st.paragraph_format.space_after = Pt(4)

footer = sec.footer.paragraphs[0]
footer.alignment = WD_ALIGN_PARAGRAPH.CENTER
fr = footer.add_run("Optima Digital Loan Origination · Slack Integration · v" + VERSION + " · page ")
fr.font.size, fr.font.color.rgb = Pt(8), GREY
for kind, text in (("begin", None), (None, "PAGE"), ("end", None)):
    run = footer.add_run()
    run.font.size, run.font.color.rgb = Pt(8), GREY
    if kind:
        el = OxmlElement("w:fldChar"); el.set(qn("w:fldCharType"), kind)
    else:
        el = OxmlElement("w:instrText"); el.set(qn("xml:space"), "preserve"); el.text = text
    run._r.append(el)


def shade(cell, fill):
    pr = cell._tc.get_or_add_tcPr()
    shd = OxmlElement("w:shd")
    shd.set(qn("w:val"), "clear"); shd.set(qn("w:color"), "auto"); shd.set(qn("w:fill"), fill)
    pr.append(shd)


def para(text="", bold=False, color=None, size=None, after=3, italic=False):
    p = doc.add_paragraph()
    p.paragraph_format.space_after = Pt(after)
    if text:
        r = p.add_run(text)
        r.bold, r.italic = bold, italic
        if color: r.font.color.rgb = color
        if size: r.font.size = Pt(size)
    return p


def bullets(items, style="List Bullet"):
    for lead, text in items:
        p = doc.add_paragraph(style=style)
        p.paragraph_format.space_after = Pt(1)
        if lead:
            p.add_run(lead).bold = True
        p.add_run(text)


def table(headers, rows, widths, size=9, status_col=None):
    t = doc.add_table(rows=1, cols=len(headers))
    t.style = "Table Grid"
    t.alignment = WD_TABLE_ALIGNMENT.CENTER
    for i, h in enumerate(headers):
        c = t.rows[0].cells[i]
        r = c.paragraphs[0].add_run(h)
        r.bold, r.font.size, r.font.color.rgb = True, Pt(size), RGBColor(0xFF, 0xFF, 0xFF)
        shade(c, "0A0045")
    for ri, row in enumerate(rows):
        cells = t.add_row().cells
        for i, v in enumerate(row):
            r = cells[i].paragraphs[0].add_run(str(v))
            r.font.size = Pt(size)
            if i == 0:
                r.bold = True
            if status_col is not None and i == status_col and v in STATUS_FILL:
                shade(cells[i], STATUS_FILL[v]); r.bold = True
            elif ri % 2 == 1:
                shade(cells[i], "F4F3FA")
    for row in t.rows:
        for i, w in enumerate(widths):
            row.cells[i].width = Cm(w)
    para(after=2)


def page_break():
    doc.add_paragraph().add_run().add_break(WD_BREAK.PAGE)


# ================================================================== title + status
para("OPTIMA DIGITAL LOAN ORIGINATION", bold=True, color=GREEN, size=9, after=0)
para("Slack Integration · Living Document", bold=True, color=NAVY, size=20, after=2)
para("Version " + VERSION + " · Updated " + UPDATED + " · Owner: Mahesh Cheegiti (Ksquare) · Org: ksquaresolutions (FSC + Digital Lending)",
     color=GREY, size=9, after=8)

doc.add_heading("1. Purpose", level=1)
para("The client asked to see Slack interaction for the account executive (loan officer) and the manager. "
     "This document tracks every Slack capability across phases: what is live, how it works, how to test it "
     "and what comes next. It is updated at the end of each phase.", after=4)

doc.add_heading("2. Phase Status", level=1)
table(["Phase", "Scope", "Status", "Date / timing"], [list(p) for p in PHASES], [2.0, 9.6, 2.4, 3.6], status_col=2)

doc.add_heading("3. Roles", level=1)
table(["Client term", "In Optima", "People (POC)"], [
    ("AE (account executive)", "Loan officer / business advisor: owns the customer and the application", "Mahesh Cheegiti, Arnav Gaddam, Bhanu Chandra"),
    ("Manager", "Loan manager: final approval", "Jayapratap Kothapalli, Khateeja K"),
], [3.6, 7.4, WIDTH - 11])

# ================================================================== phase 1
doc.add_heading("4. Phase 1 · Notifications (Done)", level=1)

doc.add_heading("4.1 Applicant flow for “More information required”", level=2)
bullets([
    ("Email to the applicant (EN/ES): ", "what Optima needs, documents to upload again with the reviewer's reason, and an Update my application button with a fresh secure link (valid 7 days)."),
    ("Website: ", "amber banner with the request; each rejected document shows “Reason: …”; the applicant removes, re-uploads and resubmits."),
    ("Resume page: ", "also accepts applications waiting for information (email code)."),
    ("Locked during manager review: ", "applicants cannot edit while the status is Pending Manager Approval."),
])

doc.add_heading("4.2 Ownership rules", level=2)
bullets([
    ("", "Whoever starts working a queued application (Start Review or Request more information) becomes its owner."),
    ("", "A resubmission returns to the person who asked for the information, not to the queue."),
])

doc.add_heading("4.3 Channel posts (#optima-loan-review)", level=2)
table(["Message", "Buttons"], [
    ("New / resubmitted application", "Assign to me · Open application"),
    ("Ready for manager approval", "Approve · Reject · Open application"),
    ("Approved · Rejected · More information required", "Open application"),
], [8.4, WIDTH - 8.4])
para("Since v1.1, Assign to me, Approve and Reject work inside Slack (section 5.2). Open application opens the record in Salesforce.", after=4)

doc.add_heading("4.4 Personal DMs", level=2)
table(["Event", "Who is messaged", "Notes"], [
    ("Assigned to you", "The new owner", "Only when someone else assigns it"),
    ("New document uploaded", "The application owner", "Uploads during review"),
    ("Applicant sent the requested information", "The application owner", "Resubmission after More information required"),
    ("Manager approved / rejected", "The officer who sent it for approval", "Includes amount or reason and who decided"),
], [5.6, 4.6, WIDTH - 10.2])
para("People are matched by the email on their Salesforce user (users.lookupByEmail). Nobody is messaged "
     "for their own action. Every DM has an Open application button.", after=4)

doc.add_heading("4.5 Morning digest (08:00 IST, daily)", level=2)
table(["Recipient", "Contents"], [
    ("Loan officers", "In your queue · Overdue (48h+) · Documents to verify · Waiting on applicants · Unassigned in Loan Review · Tasks due today"),
    ("Loan managers", "Approvals waiting (team) · Approvals with you · Tasks due today"),
], [3.6, WIDTH - 3.6])

page_break()
doc.add_heading("4.6 How it works", level=2)
table(["Component", "Role"], [
    ("ApplicationFormSlackNotifier", "Channel post on every status change, with buttons"),
    ("OptimaSlackDm", "Decides who gets which DM (application and document triggers)"),
    ("OptimaSlackDigest", "Builds the morning digest; scheduled daily"),
    ("SlackNotificationService", "Sends messages (channel or DM), looks up Slack users by email, relays website messages"),
    ("Optima_Slack_Message__e + OptimaSlackMessageTrigger", "Website (guest) messages are handed to an internal user who sends them"),
    ("OptimaMoreInfoNotifier", "Applicant email with a fresh link when information is requested"),
    ("OptimaRouting", "Queue routing and ownership rules"),
    ("OptimaDocumentChecklistTrigger", "Detects document uploads for the upload DM"),
], [6.4, WIDTH - 6.4], size=8.5)

doc.add_heading("4.7 Setup", level=2)
table(["Item", "Value"], [
    ("Slack app", "Optima Copilot, formerly Optima Loan Notifications (workspace: Optima LOS)"),
    ("Bot scopes", "chat:write, users:read, users:read.email, im:write, app_mentions:read, im:history"),
    ("Salesforce connection", "Named Credential Slack_API · External Credential Slack_Bot_Credential"),
    ("Channel", "#optima-loan-review (C0CADS14Y3W)"),
    ("Scheduled jobs", "Optima Slack morning digest (08:00 IST) · Optima Omni router every 10 minutes"),
    ("Website relay", "Platform event subscriber runs as mahesh.cheegiti@optima.poc"),
    ("Website address", "https://ksquaresolutions.my.site.com/OptimaPoC (portal settings)"),
], [4.4, WIDTH - 4.4], size=8.5)

doc.add_heading("4.8 How to test", level=2)
bullets([
    ("1. ", "Open an application you own (Submitted / Under Review). Verify Documents → reject one with a reason → Request more information."),
    ("2. ", "Applicant inbox: email with the request and an Update my application button."),
    ("3. ", "Website: amber banner and “Reason: …”. Remove and upload the document → DM “New document uploaded”."),
    ("4. ", "Submit → DM “Applicant sent the requested information” and channel post “Resubmitted”; owner stays you."),
    ("5. ", "Approve for Manager Review → a manager approves → DM “Manager approved”."),
    ("6. ", "Another user changes an application's owner to you → DM “Assigned to you”."),
], style="List Paragraph")

doc.add_heading("4.9 Issues found and fixed in Phase 1", level=2)
table(["Issue", "Fix"], [
    ("Website Remove failed on uploaded files", "Document lookup now loads the file reference"),
    ("Re-upload refused (one file per checklist item)", "Old file links are cleared before attaching the new file"),
    ("Re-upload refused (“Invalid sharing type I”)", "Files are attached with an explicit Viewer link"),
    ("Website-triggered Slack messages never arrived", "Guest has no Slack credential: messages relayed via platform event to an internal user"),
    ("Relay events silently dropped", "Guest user granted Create on the relay and route-request events; failures now logged"),
    ("Resubmission went back to the queue", "Ownership rules (4.2)"),
    ("Review-page status dots misaligned", "Dedicated dot styles; Rejected shown in red"),
], [6.6, WIDTH - 6.6], size=8.5)

# ================================================================== phase 2 / 3
doc.add_heading("5. Phase 2 · Interactive Slack (Done)", level=1)
para("Full detail: Optima Copilot BRD (flows, events, security) and the Setup Guide (every step and permission).", color=GREY, size=9, after=4)

doc.add_heading("5.1 Optima Copilot (chat)", level=2)
bullets([
    ("Where: ", "DM Optima Copilot, or @Optima Copilot in a channel (answer in a thread)."),
    ("Languages: ", "English and Spanish; the reply follows the language of the question."),
    ("Ask: ", "my queue / overdue, waiting for review, search by name, status, details, missing documents, next steps."),
    ("Do: ", "assign to me; send to manager; final approval (with amount); reject (reason); request information. Decisions need a “yes” within 10 minutes."),
    ("Who: ", "Slack email matched to the Salesforce user; officer / manager permissions checked; decisions recorded as that person."),
    ("AI: ", "Einstein Models API (sfdc_ai__DefaultGPT4OmniMini) reads the question; built custom because the Agentforce Employee Agent licence isn't available on the trial."),
])

doc.add_heading("5.2 Buttons on channel posts", level=2)
table(["Button", "Who", "Result"], [
    ("Assign to me", "Officers, managers", "Owner set to the clicker; post shows “Taken by <name>”"),
    ("Approve", "Managers", "Pop-up with amount (pre-filled) and comment → approved, Lead converted, post shows “Approved by <name> · $amount”"),
    ("Reject", "Managers", "Pop-up with required reason → rejected, post shows “Rejected by <name>”"),
], [3.0, 3.4, WIDTH - 6.4], size=9)
para("If the decision isn't possible (already decided, not a manager, documents not verified) the pop-up explains why; failures after submit are shown only to the clicker.", after=4)

doc.add_heading("5.3 Setup added in Phase 2", level=2)
table(["Item", "Value"], [
    ("Events Request URL", "https://ksquaresolutions.my.site.com/OptimaPoCvforcesite/services/apexrest/slack/events (app_mention, message.im)"),
    ("Interactivity Request URL", "https://ksquaresolutions.my.site.com/OptimaPoCvforcesite/services/apexrest/slack/interact"),
    ("Socket Mode", "Off (must be off, or events never reach Salesforce)"),
    ("Signing Secret", "Setup → Custom Settings → Optima Copilot Setting (organisation default)"),
    ("Relay", "Optima_Copilot_Request__e, subscriber runs as mahesh.cheegiti@optima.poc"),
], [4.4, WIDTH - 4.4], size=8.5)

doc.add_heading("5.4 Issues found and fixed in Phase 2", level=2)
table(["Issue", "Fix"], [
    ("Agentforce Employee Agent not licensed on the trial", "Custom bot on the Einstein Models API"),
    ("Apex REST 501 on the site address", "Use the /OptimaPoCvforcesite/ path"),
    ("Messages never arrived though the URL was Verified", "Socket Mode switched off"),
    ("Buttons: “app responded with 401”", "Signature check rebuilt for Slack's form encoding"),
    ("Protected custom setting not allowed on trial", "Setting made Public (admins only in Setup)"),
], [6.6, WIDTH - 6.6], size=8.5)

doc.add_heading("5.5 Still open in Phase 2", level=2)
bullets([
    ("/optima slash commands: ", "optional; chat already answers pipeline and status."),
    ("/optima customer: ", "after Customer 360 (loans, deposits, non-financial services)."),
])

doc.add_heading("6. Phase 3 · Slack App Home (Done)", level=1)
para("Slack \u2192 Apps \u2192 Optima Copilot \u2192 Home tab. A personal dashboard built from the same data as the Optima home page in Salesforce.", after=4)
table(["Who", "What they see", "Buttons"], [
    ("Loan officers", "Greeting \u00b7 my queue, overdue (48h+), documents to verify, decisions this week \u00b7 my applications with document progress, waiting time and next step \u00b7 waiting on applicants \u00b7 unassigned in Loan Review \u00b7 tasks due this week", "Open \u00b7 Assign to me \u00b7 Refresh"),
    ("Loan managers", "Approvals waiting and amount, approved this month \u00b7 each approval with who sent it, how long it has waited and the officer's comment \u00b7 team pipeline by stage", "Approve \u00b7 Reject \u00b7 Open \u00b7 Refresh"),
], [2.8, 10.4, WIDTH - 13.2], size=8.5)
bullets([
    ("Refresh: ", "on opening the tab, on the Refresh button, and for every officer and manager whenever an application changes status or owner (website, Salesforce or Slack)."),
    ("Decisions: ", "same pop-ups and rules as channel posts; problems arrive as a DM from Optima Copilot."),
    ("Setup: ", "App Home \u2192 Home Tab on; bot event app_home_opened; Optima_Copilot_Request__e create access for officers and managers (Optima Loan Agent Access)."),
])

doc.add_heading("7. Open Decisions", level=1)
table(["Decision", "Status"], [
    ("Is the AE the loan officer or a separate relationship advisor?", "Open (Wednesday review)"),
    ("Which Slack workspace and channels for the client demo?", "Open"),
    ("Who maintains the Slack app settings (scopes, interactivity)?", "Open"),
], [12.6, WIDTH - 12.6], size=9)

doc.add_heading("8. Change Log", level=1)
table(["Date", "Version", "Change"], [list(c) for c in CHANGELOG], [3.0, 2.0, WIDTH - 5.0], size=9)

doc.save(OUT)
print("saved", OUT)
