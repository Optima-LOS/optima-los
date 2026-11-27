"""Builds the Optima Copilot (Slack bot) BRD.

Usage:  python docs/build/optima_copilot_brd.py <diagram_dir> <output.docx>
Diagrams: architecture.png, chat_flow.png, confirm_states.png, button_flow.png
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from optima_docx import OptimaDoc, WIDTH, GREY  # noqa: E402

img, out = sys.argv[1], sys.argv[2]
W = WIDTH
d = OptimaDoc("Optima Digital Loan Origination · Optima Copilot (Slack) BRD · v1.1")

d.title("OPTIMA DIGITAL LOAN ORIGINATION", "Optima Copilot · Slack Assistant BRD",
        "Version 1.1 · 21 October 2026 · Owner: Mahesh Cheegiti (Ksquare) · Org: ksquaresolutions (FSC + Digital Lending) · Slack: Optima LOS")

# ------------------------------------------------------------------ 1
d.h1("1. Purpose")
d.para("The client asked to see how the account executive (loan officer) and the manager work with loans **from Slack**. "
       "Optima Copilot is a Slack assistant that answers questions about loan applications in plain English or Spanish, "
       "and lets officers and managers make review decisions (send to manager, approve, reject, request information, "
       "assign) from a chat or from buttons on the Slack posts, with the same rules as the Salesforce record page.")
d.callout("Salesforce's own Agentforce Employee Agent for Slack needs a licence that is not available on the trial org. "
          "Optima Copilot is a custom bot built on the existing Slack app and the Einstein Models API, so it works without that licence.",
          fill="E3F2FB", lead="Why custom? ")

d.h1("2. Scope")
d.table(["In scope (delivered)", "Out of scope (later phases)"], [
    ("Chat with Optima Copilot by DM or @mention in a channel", "/optima slash commands (chat already covers them)"),
    ("Questions: my queue, overdue, waiting for review, search, status, details, documents, next steps", "/optima customer: needs Customer 360 (loans, deposits, services)"),
    ("Decisions by chat with a yes/no confirmation", "Slack App Home dashboard (Phase 3)"),
    ("Buttons on posts: Assign to me, Approve and Reject with pop-ups", "Documents or identity numbers in Slack (never, by design)"),
    ("Home tab dashboard for officers and managers (Phase 3)", ""),
    ("English and Spanish replies", ""),
], [W / 2, W / 2])

d.h1("3. Users and Roles")
d.table(["Role", "People (POC)", "Salesforce permission", "Can do in Slack"], [
    ("Loan officer (AE)", "Mahesh Cheegiti, Arnav Gaddam, Bhanu Chandra", "Optima_Loan_Officer (Loan_Officer_Review)",
     "Ask anything · assign to me · send to manager · reject / request info at officer stage"),
    ("Loan manager", "Jayapratap Kothapalli, Khateeja K", "Optima_Loan_Manager (Loan_Manager_Decision)",
     "Ask anything · final approval (with amount) · reject / request info at manager stage"),
    ("Anyone else", "—", "—", "Told that Copilot is for loan officers and managers"),
], [2.8, 4.2, 4.4, W - 11.4], size=8.5)
d.para("A Slack member is matched to a Salesforce user by **email** (Slack profile email = Salesforce user email). "
       "Every decision is recorded under that person, never under a system user.", after=4)

# ------------------------------------------------------------------ 4
d.h1("4. Business Requirements")
d.table(["ID", "Requirement", "How it is met"], [
    ("BR-01", "Officers and managers can ask about their work in natural language, in English or Spanish.", "Einstein Models API reads the message into an intent; replies translated when the user wrote Spanish."),
    ("BR-02", "Answers only show data the person may see; no ID numbers, contact details or documents in Slack.", "Lookups use the loan assistant services, which exclude identity, contact and income data."),
    ("BR-03", "Decisions follow the same rules as the record page.", "All decisions go through LoanReviewService: stage, permission and verified-document checks, history, Lead conversion."),
    ("BR-04", "No decision happens by accident.", "Chat decisions need an explicit “yes” within 10 minutes; buttons open a pop-up to submit."),
    ("BR-05", "The decision is recorded as the person who made it.", "OptimaActor sets reviewer fields, review history and owner to the matched user."),
    ("BR-06", "Managers can approve or reject from the channel post.", "Approve / Reject buttons with pop-ups (amount and comment, or reason)."),
    ("BR-07", "Officers can take new applications from the channel.", "Assign to me button; the post shows who took it."),
    ("BR-08", "Everyone sees the outcome in the channel.", "The post rewrites itself (buttons removed, “Approved by …”), plus the usual status post."),
    ("BR-10", "Each person has a live dashboard of their loan work in Slack.", "Home tab: officers' queue, unassigned and tasks; managers' approvals and pipeline; refreshed on every status or owner change."),
    ("BR-09", "Only Slack can call the bot.", "Every request is verified with the Slack Signing Secret and must be under 5 minutes old."),
], [1.4, 7.4, W - 8.8], size=8.5)

# ------------------------------------------------------------------ 5
d.page_break()
d.h1("5. Architecture")
d.image(os.path.join(img, "architecture.png"), "Figure 1 · Slack → public endpoint (guest) → relay event → internal-user services → Slack")
d.table(["Layer", "Component", "Responsibility"], [
    ("Slack", "Slack app “Optima Copilot” (bot optima_copilot)", "Delivers messages (Events API) and clicks (Interactivity) to Salesforce; shows replies, pop-ups and posts."),
    ("Entry", "OptimaSlackEventsResource · /slack/events", "Signature check, url_verification challenge, ignore retries / bot messages, relay DMs and mentions."),
    ("Entry", "OptimaSlackInteractResource · /slack/interact", "Signature check, amount validation in the pop-up, relay clicks and submissions."),
    ("Relay", "Optima_Copilot_Request__e + OptimaCopilotRequestTrigger", "Moves the request from the site guest user to the internal user (subscriber configuration)."),
    ("Chat", "OptimaCopilotService", "Understand (user match + AI intent) → Decide (answers, confirmations, decisions) → Reply."),
    ("Buttons", "OptimaSlackActions", "Interact (pop-ups) → Decide (decision as clicker) → PostUpdate (rewrite post / private warning)."),
    ("Rules", "LoanReviewService · OptimaActor", "Decision rules and audit; who the decision is recorded for."),
    ("Data", "LoanAgentService · OptimaHomeController · GetMyWorkQueueAction", "Application lookups, the person's work queue and next steps."),
    ("State", "Optima_Copilot_Pending__c", "Chat decisions waiting for “yes”, and posts waiting to be rewritten after a pop-up."),
    ("Config", "Optima_Copilot_Setting__c", "Slack Signing Secret (organisation default)."),
], [1.8, 6.0, W - 7.8], size=8.5)

# ------------------------------------------------------------------ 6
d.h1("6. Chat Flow")
d.image(os.path.join(img, "chat_flow.png"), "Figure 2 · One message in three stages")
d.h2("6.1 What people can ask")
d.table(["Intent", "Example (EN / ES)", "Reply"], [
    ("my_queue", "What's on my plate today? · ¿Qué tengo pendiente hoy?", "My applications with documents verified and next step, waiting on applicants, unassigned counts, tasks due"),
    ("my_queue (overdue)", "Anything overdue?", "Only my applications waiting more than 48 hours"),
    ("team_pending", "What is waiting for review?", "All Submitted / Under Review / Pending Manager Approval"),
    ("search", "Find applications for Maria", "Matches by applicant name or product"),
    ("status", "Status of AF-12", "Status, stage and a link to open it in Salesforce"),
    ("details", "Tell me about AF-12", "Applicant, product, amount, term, reviewers, comments"),
    ("documents", "What's missing on AF-12?", "Required documents not uploaded or rejected"),
    ("next_steps", "What's next on AF-12?", "The next action for that status"),
    ("assign_to_me", "Assign AF-12 to me", "Owner changed immediately"),
    ("help / chitchat", "Hi · What can you do?", "Short greeting plus examples"),
], [2.8, 5.8, W - 8.6], size=8.5)
d.para("Application numbers can be typed loosely: “AF-12”, “af 0012” and “AF-00000012” are the same application.", color=GREY, size=9)

d.h2("6.2 Decisions by chat")
d.image(os.path.join(img, "confirm_states.png"), "Figure 3 · Proposal → confirmation → decision")
d.table(["Intent", "Example", "Who", "Stage required", "Extra input"], [
    ("send_to_manager", "Send AF-12 to the manager", "Officer", "Submitted / Under Review", "Optional comment; all required documents verified"),
    ("final_approve", "Approve AF-12 for $8,000", "Manager", "Pending Manager Approval", "Amount (default: requested); documents verified"),
    ("reject", "Reject AF-12 because income can't be verified", "Officer or manager (by stage)", "Officer or manager stage", "Reason is required (Copilot asks if missing)"),
    ("request_info", "Ask AF-12 for a clearer ID photo", "Officer or manager (by stage)", "Officer or manager stage", "What to send is required; applicant gets the email with a link"),
], [2.6, 4.2, 3.0, 3.2, W - 13.0], size=8.5)

# ------------------------------------------------------------------ 7
d.page_break()
d.h1("7. Button Flow (Channel Posts)")
d.image(os.path.join(img, "button_flow.png"), "Figure 4 · Click → pop-up → decision → post updates")
d.table(["Post", "Buttons", "Result"], [
    ("New application submitted", "Assign to me · Open application", "“👤 Taken by <name>”; application owned by the clicker"),
    ("Ready for manager approval", "Approve · Reject · Open application", "Pop-up; then “✅ Approved by <name> · $amount” or “❌ Rejected by <name>” with the reason"),
    ("Approved / Rejected / More information required / Resubmitted", "Open application", "Opens the record in Salesforce"),
], [5.0, 4.6, W - 9.6], size=8.5)
d.h2("7.1 When the pop-up refuses")
d.bullets([
    "The application is no longer Pending Manager Approval (someone already decided) → “nothing to decide here”.",
    "The clicker is not a loan manager → “Only loan managers can approve or reject …”.",
    "Approve, but required documents are not verified → the list of documents still open.",
    "The amount typed is not a number → error under the amount field; the pop-up stays open.",
    "Anything fails after submitting → a private message (only the clicker sees it); the post keeps its buttons.",
])

# ------------------------------------------------------------------ 8
d.h1("8. Events Catalogue")
d.h2("8.1 From Slack to Salesforce")
d.table(["Slack event / payload", "Endpoint", "When", "What Salesforce does"], [
    ("url_verification", "/slack/events", "When the Request URL is saved in Slack", "Returns the challenge (after the signature check)"),
    ("event_callback · message.im", "/slack/events", "Someone writes in the Copilot DM", "Relays to Copilot; ignores bot messages, edits and retries"),
    ("event_callback · app_mention", "/slack/events", "@Optima Copilot in a channel it is in", "Relays to Copilot; reply goes into a thread"),
    ("event_callback · app_home_opened", "/slack/events", "Someone opens the Home tab", "Publishes that person's Home"),
    ("block_actions · optima_home_refresh", "/slack/interact", "Refresh clicked on Home", "Publishes the clicker's Home again"),
    ("block_actions · optima_assign", "/slack/interact", "Assign to me clicked", "Relays; owner changed as the clicker; post updated"),
    ("block_actions · optima_approve / optima_reject", "/slack/interact", "Approve / Reject clicked", "Relays; checks rules and opens the pop-up"),
    ("block_actions · optima_link_*", "/slack/interact", "Open application clicked", "Nothing (link opens in the browser)"),
    ("view_submission · optima_approve / optima_reject", "/slack/interact", "Pop-up submitted", "Checks the amount; relays; decision as the clicker"),
], [4.6, 2.4, 4.0, W - 11.0], size=8.5)

d.h2("8.2 Inside Salesforce (Optima_Copilot_Request__e kinds)")
d.table(["Kind", "Published by", "Handled by", "Next step"], [
    ("(raw Slack event)", "OptimaSlackEventsResource (guest)", "OptimaCopilotService.Understand", "Publishes “decide”"),
    ("decide", "Understand (internal user)", "OptimaCopilotService.decide", "Enqueues Reply"),
    ("interaction", "OptimaSlackInteractResource (guest)", "OptimaSlackActions.Interact", "Opens pop-up or publishes “slack_action”"),
    ("slack_action", "Interact (internal user)", "OptimaSlackActions.decide", "Enqueues PostUpdate"),
    ("app_home_opened (raw)", "OptimaSlackEventsResource (guest)", "OptimaSlackHome.Publish(slack user)", "views.publish for that person"),
    ("home_refresh", "ApplicationForm trigger (any user, incl. website)", "OptimaSlackHome.Publish(all)", "views.publish for every officer and manager"),
], [3.0, 4.6, 4.6, W - 12.2], size=8.5)

d.h2("8.3 From Salesforce to Slack (Web API via Named Credential Slack_API)")
d.table(["Slack method", "Used for"], [
    ("users.info", "Slack member → email → Salesforce user"),
    ("users.lookupByEmail", "Salesforce user → Slack member, for DMs (Phase 1)"),
    ("chat.postMessage", "Copilot replies, channel posts, DMs, digest"),
    ("views.open", "Approve / Reject pop-ups"),
    ("chat.update", "Rewrite a post after a decision"),
    ("chat.postEphemeral", "Private warnings to the person who clicked"),
    ("views.publish", "Home tab dashboards (Phase 3)"),
], [4.6, W - 4.6], size=8.5)

d.h2("8.4 Loan events that post to Slack (Phase 1, unchanged)")
d.table(["Loan event", "Channel post", "DM"], [
    ("Application submitted", "New application (Assign to me)", "—"),
    ("Application assigned by someone else", "—", "New owner"),
    ("Document uploaded during review", "—", "Application owner"),
    ("Applicant resubmitted after More information required", "Resubmitted", "Application owner"),
    ("Sent to manager", "Ready for manager approval (Approve / Reject)", "—"),
    ("Approved / Rejected", "Approved / Rejected", "Officer who sent it to the manager"),
    ("More information requested", "More information required", "— (applicant gets an email)"),
    ("Every morning 08:00 IST", "—", "Digest to each officer and manager"),
], [6.4, 6.0, W - 12.4], size=8.5)

# ------------------------------------------------------------------ 9
d.page_break()
d.h1("9. Security and Data")
d.table(["Control", "Detail"], [
    ("Request signature", "HMAC-SHA256 of v0:timestamp:body with the Signing Secret; must equal X-Slack-Signature; older than 5 minutes is refused (replay protection)."),
    ("Guest user is minimal", "The site guest only runs the two endpoints and publishes the relay event. It has no Slack token and no access to loan data."),
    ("Slack token", "Stored only in the External Credential Slack_Bot_Credential; used by the internal subscriber user; never in code or the repository."),
    ("Signing Secret", "Stored in the Optima_Copilot_Setting__c organisation default; entered in Setup, never committed or shared in Slack."),
    ("Who acts", "Slack email → active internal Salesforce user. Unknown people get no data."),
    ("Permissions", "Officer / manager custom permissions checked for the matched user before every decision."),
    ("Data in Slack", "Status, applicant name, product, amounts, document names and statuses only. Never DUI/NIT, contact details, income or files."),
    ("AI", "Einstein Models API (Salesforce trust layer). Only the message text is sent for intent and translation."),
], [3.6, W - 3.6], size=8.5)

d.h1("10. Non-functional")
d.table(["Area", "Expectation"], [
    ("Response time", "Chat answers in about 3–6 seconds; pop-ups open in 1–2 seconds; posts update a few seconds after submit."),
    ("Slack time limit", "Endpoints answer Slack within 3 seconds; all work happens afterwards in background jobs."),
    ("AI usage", "One Einstein request per question; one more for a Spanish reply. “yes” / “no” use none. Consumes Einstein credits."),
    ("Limits", "Relay subscriber batch size 5; Slack messages trimmed to 3,900 characters; pending confirmations expire after 10 minutes."),
    ("Availability", "Depends on the Optima site, Slack, and Einstein availability. Failures are logged and the user gets a short message."),
], [3.6, W - 3.6], size=8.5)

d.h1("11. Error Handling")
d.table(["Situation", "What the user sees"], [
    ("Slack account not matched to Salesforce", "“I couldn't match your Slack account to an Optima Salesforce user …”"),
    ("No officer / manager permission", "“Optima Copilot is for loan officers and loan managers …”"),
    ("Application not found or no number given", "“Which application? Include its number …” / “No loan application … was found”"),
    ("Rule blocks a decision", "“⚠ <reason>” (e.g. documents not verified); nothing is saved"),
    ("AI unavailable or unclear message", "Help text with examples"),
    ("Slack too slow to open a pop-up", "Private message: click the button again"),
], [6.0, W - 6.0], size=8.5)

d.h1("12. Acceptance Tests")
d.table(["#", "Test", "Expected"], [
    ("1", "DM “help”", "Help text with examples"),
    ("2", "“What's on my plate today?” as an officer", "Own queue, overdue, tasks"),
    ("3", "“¿qué tengo pendiente hoy?”", "Same, in Spanish"),
    ("4", "“reject AF-xx” without a reason", "Copilot asks for the reason"),
    ("5", "“ask AF-xx for a clearer ID photo” → “yes”", "Status More Information Required; applicant email sent; history shows the officer"),
    ("6", "Officer: “approve AF-xx”", "“Only loan managers can give final approval.”"),
    ("7", "Click Assign to me on a new post", "Post shows “Taken by …”; owner changed"),
    ("8", "Manager clicks Approve, edits amount, submits", "Approved with that amount; post rewritten; Lead converted"),
    ("9", "Officer clicks Approve", "Pop-up explains only managers can approve"),
    ("10", "Unsigned request to either endpoint", "HTTP 401"),
    ("11", "Officer opens the Home tab", "My work, unassigned with Assign to me, tasks"),
    ("12", "Manager approves from Home", "Item leaves the approvals list after the refresh; everyone's Home updated"),
], [0.8, 7.6, W - 8.4], size=8.5)

d.h1("13. Home Tab (Phase 3)")
d.para("Slack → Apps → Optima Copilot → **Home**. Built by OptimaSlackHome from the same data as the Optima home page.", after=3)
d.table(["Who", "Sections", "Buttons"], [
    ("Loan officer", "Greeting and numbers (queue, overdue 48h+, documents to verify, decisions this week) · my applications with document progress, waiting time and next step · waiting on applicants · unassigned in Loan Review · tasks due", "Open · Assign to me · Refresh"),
    ("Loan manager", "Approvals waiting and amount · approved this month · each approval with sender, waiting time and officer comment · team pipeline", "Approve · Reject · Open · Refresh"),
], [2.6, 11.0, W - 13.6], size=8.5)
d.bullets([
    "**When it refreshes:** when the person opens the tab, on Refresh, and for every officer and manager when any application changes status or owner.",
    "**Decisions from Home:** same pop-ups and rules as channel posts; the Home refresh removes the item; problems arrive as a DM.",
    "**Limits:** up to 8 items per list (“+ n more in Salesforce”), 100 blocks per Home view (Slack limit).",
])

d.save(out)
