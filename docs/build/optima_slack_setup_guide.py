"""Builds the step-by-step setup guide for the Optima Slack integration and Optima Copilot.

Usage:  python docs/build/optima_slack_setup_guide.py <output.docx>
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from optima_docx import OptimaDoc, WIDTH  # noqa: E402

out = sys.argv[1]
W = WIDTH
EVENTS_URL = "https://ksquaresolutions.my.site.com/OptimaPoCvforcesite/services/apexrest/slack/events"
INTERACT_URL = "https://ksquaresolutions.my.site.com/OptimaPoCvforcesite/services/apexrest/slack/interact"

d = OptimaDoc("Optima · Slack Integration and Optima Copilot · Setup Guide · v1.1")
d.title("OPTIMA DIGITAL LOAN ORIGINATION", "Slack + Optima Copilot · Setup Guide",
        "Version 1.1 · 21 October 2026 · Author: Mahesh Cheegiti · Every step to rebuild the Slack app, the Salesforce connection, "
        "notifications, Optima Copilot, the Slack buttons and the Home tab in a new org")

d.h1("0. How to use this guide")
d.bullets([
    "Do the parts **in order**. Each part ends with a check; don't move on until it passes.",
    "Values in `this font` are typed exactly. Replace anything in <angle brackets> with your own value.",
    "**Never** paste the Slack bot token (xoxb-…) or the Signing Secret into chat, Slack channels, email or the repository.",
    "Org used in this guide: `newOrg` (ksquaresolutions.my.salesforce.com), admin `mahesh.cheegiti@optima.poc`, site `OptimaPoC`.",
])
d.table(["Part", "What you set up", "Time"], [
    ("A", "Prerequisites", "5 min"),
    ("B", "Slack app: create, scopes, install, token, name", "15 min"),
    ("C", "Salesforce ↔ Slack connection (External + Named Credential, access)", "15 min"),
    ("D", "Deploy the Optima metadata", "15 min"),
    ("E", "Notifications: channel, scheduled jobs, website relay", "10 min"),
    ("F", "Einstein AI for Copilot", "5 min"),
    ("G", "Public endpoints on the Optima site (guest user)", "10 min"),
    ("H", "Signing Secret in Salesforce", "3 min"),
    ("I", "Slack: Event Subscriptions, Socket Mode off, Interactivity, App Home", "10 min"),
    ("J", "People: users, permission sets, email match", "10 min"),
    ("K", "Test everything", "20 min"),
    ("L", "Troubleshooting (every problem we hit)", "—"),
    ("M", "Maintenance: deploys, token rotation, logs", "—"),
], [1.2, 13.4, W - 14.6], size=9)

# ------------------------------------------------------------------ A
d.h1("A. Prerequisites")
d.table(["Need", "Detail"], [
    ("Salesforce org", "FSC + Digital Lending, with the Optima application (ApplicationForm, Optima pages, LoanReviewService) deployed."),
    ("Experience site", "The Optima applicant website (`OptimaPoC`) is published and active; it has a guest user."),
    ("Slack workspace", "You are a workspace admin, or can install apps (workspace: Optima LOS)."),
    ("Tools", "Salesforce CLI (`sf`), VS Code, the project folder `optimapoc`, logged in: `sf org login web --alias newOrg`."),
    ("Einstein", "Einstein generative AI available in the org (used by Copilot; Phase 1 notifications work without it)."),
], [3.4, W - 3.4], size=9)

# ------------------------------------------------------------------ B
d.page_break()
d.h1("B. Create the Slack app")
d.h2("B.1 Create")
d.steps([
    "Open **https://api.slack.com/apps** and sign in to the workspace.",
    "Click **Create New App** → **From scratch**.",
    "App Name: `Optima Copilot` (ours was first called Optima Loan Notifications and renamed later). Workspace: **Optima LOS**. Click **Create App**.",
])
d.h2("B.2 Bot token scopes")
d.steps([
    "Left menu → **OAuth & Permissions** → scroll to **Scopes** → **Bot Token Scopes**.",
    "Click **Add an OAuth Scope** and add each scope below.",
])
d.table(["Scope", "Why", "Added in"], [
    ("chat:write", "Post channel messages, DMs, replies; update posts", "Phase 1"),
    ("users:read", "Read Slack members", "Phase 1"),
    ("users:read.email", "Match Slack members and Salesforce users by email", "Phase 1"),
    ("im:write", "Open DMs with people", "Phase 1"),
    ("app_mentions:read", "Receive @Optima Copilot mentions", "Copilot"),
    ("im:history", "Receive DMs sent to Copilot", "Copilot (added automatically with the message.im event)"),
], [3.4, 9.0, W - 12.4], size=9)
d.h2("B.3 Install and copy the bot token")
d.steps([
    "Same page, top: **Install to Optima LOS** → **Allow**.",
    "Copy the **Bot User OAuth Token** (starts with `xoxb-`). Keep it in a password manager; you need it in Part C.",
    "Every time you add scopes or events, Slack shows a yellow banner: click **reinstall your app** → **Allow**. The token normally stays the same; if it changes, update Part C.3.",
])
d.h2("B.4 Name, icon, DM tab")
d.steps([
    "Left menu → **App Home** → **App Display Name** → **Edit**: Display Name `Optima Copilot`, Default username `optima_copilot` → **Save**.",
    "Same page → **Show Tabs** → switch **Messages Tab** on and tick **Allow users to send Slash commands and messages from the messages tab**.",
    "Optional: **Basic Information** → **Display Information** → upload the Optima icon and a background colour.",
])
d.h2("B.5 Add the bot to the review channel")
d.steps([
    "In Slack, create (or open) the private channel `#optima-loan-review`.",
    "In the channel type `/invite @Optima Copilot` and press Enter.",
    "Open the channel details → copy the **Channel ID** at the bottom (ours: `C0CADS14Y3W`). It is set in SlackNotificationService (CHANNELS map, key LOAN_REVIEW).",
])
d.callout("Slack app ready, token copied, bot in the channel.", fill="E6F3D6", lead="Check: ")

# ------------------------------------------------------------------ C
d.page_break()
d.h1("C. Connect Salesforce to Slack")
d.para("Salesforce calls Slack through a Named Credential, so the token is never in code. The metadata for C.1 and C.2 is in the "
       "repository with a placeholder token; you can deploy it (Part D) and only edit the token, or create it by hand as below.")
d.h2("C.1 External Credential (holds the token)")
d.steps([
    "Setup → Quick Find `Named Credentials` → tab **External Credentials** → **New**.",
    "Label `Slack Bot Credential`, Name `Slack_Bot_Credential`, Authentication Protocol **Custom** → **Save**.",
    "Section **Principals** → **New**: Parameter Name `SlackBotToken`, Identity Type **Named Principal**, Sequence 1 → **Save**.",
    "Section **Custom Headers** → **New**: Name `Authorization`, Value `Bearer <your xoxb- token>`, Sequence 1 → **Save**.",
])
d.h2("C.2 Named Credential (the address)")
d.steps([
    "Setup → **Named Credentials** → tab **Named Credentials** → **New**.",
    "Label `Slack_API`, Name `Slack_API`, URL `https://slack.com`, External Credential **Slack Bot Credential**.",
    "Tick **Generate Authorization Header** and leave **Enabled for Callouts** on → **Save**.",
])
d.h2("C.3 Give users access to the credential")
d.para("Only users given principal access may use the token. All Slack callouts run as internal users (never the site guest).")
d.steps([
    "Setup → **Permission Sets** → open **Optima Loan Agent Access** (in the repo: `Optima_Loan_Agent_Access`).",
    "**External Credential Principal Access** → **Edit** → move `Slack_Bot_Credential - SlackBotToken` to Enabled → **Save**.",
    "Assign this permission set to **mahesh.cheegiti@optima.poc** (the integration user that runs the relays) and to every officer and manager.",
])
d.h2("C.4 Check")
d.para("Developer Console → Debug → Open Execute Anonymous Window, run:")
d.code("HttpRequest r = new HttpRequest();\nr.setEndpoint('callout:Slack_API/api/auth.test');\nr.setMethod('POST');\n"
       "HttpResponse res = new Http().send(r);\nSystem.debug(res.getHeader('x-oauth-scopes') + ' ' + res.getBody());")
d.callout("The log shows your scopes and `\"ok\":true` with `\"user\":\"optima_copilot\"`. `invalid_auth` means the token or header is wrong.",
          fill="E6F3D6", lead="Check: ")

# ------------------------------------------------------------------ D
d.page_break()
d.h1("D. Deploy the Optima metadata")
d.h2("D.1 What gets deployed")
d.table(["Type", "Components", "Purpose"], [
    ("Apex (notifications)", "SlackNotificationService, ApplicationFormSlackNotifier, OptimaSlackDm, OptimaSlackDigest, OptimaMoreInfoNotifier, OptimaRouting", "Phase 1 posts, DMs, digest, applicant email"),
    ("Apex (Copilot)", "OptimaSlackEventsResource, OptimaCopilotService, OptimaActor", "Chat endpoint and bot"),
    ("Apex (buttons)", "OptimaSlackInteractResource, OptimaSlackActions", "Interactivity endpoint, pop-ups, post updates"),
    ("Apex (Home tab)", "OptimaSlackHome (+ refresh call in OptimaApplicationFormTrigger)", "Home dashboards and auto-refresh"),
    ("Apex (shared)", "LoanReviewService, LoanAgentService, OptimaHomeController, GetMyWorkQueueAction", "Decisions, lookups, work queue"),
    ("Triggers", "OptimaApplicationFormTrigger, OptimaDocumentChecklistTrigger, OptimaSlackMessageTrigger, OptimaCopilotRequestTrigger", "Loan events and relays"),
    ("Platform events", "Optima_Slack_Message__e, Optima_Copilot_Request__e (field Payload__c)", "Hand work from the guest user to an internal user"),
    ("Subscriber configs", "OptimaSlackMessageTriggerConfig, OptimaCopilotRequestTriggerConfig (run as mahesh.cheegiti@optima.poc; batch size 5 for Copilot)", "Which user runs the relay triggers"),
    ("Objects", "Optima_Copilot_Pending__c (Slack_User_Id__c unique ext. id, Action__c, Application__c, Detail__c, Amount__c, Expires__c)", "Pending confirmations and posts to rewrite"),
    ("Custom setting", "Optima_Copilot_Setting__c (hierarchy, **Public**, field Signing_Secret__c)", "Slack Signing Secret"),
    ("Credentials", "Slack_API (Named Credential), Slack_Bot_Credential (External Credential, placeholder token)", "Part C"),
    ("Permission sets", "Optima_Portal_Guest, Optima_Loan_Officer, Optima_Loan_Manager, Optima_Loan_Agent_Access (incl. Create on Optima_Copilot_Request__e for Home refresh)", "Guest endpoints, roles, credential access"),
], [3.0, 8.6, W - 11.6], size=8)
d.h2("D.2 Pause scheduled jobs first")
d.para("Salesforce refuses to deploy classes used by scheduled jobs (“This schedulable class has jobs pending”). "
       "Run this in Execute Anonymous before deploying:")
d.code("for (CronTrigger ct : [SELECT Id FROM CronTrigger WHERE CronJobDetail.Name LIKE 'Optima Omni router%'\n"
       "        OR CronJobDetail.Name = 'Optima Slack morning digest']) {\n    System.abortJob(ct.Id);\n}")
d.h2("D.3 Deploy")
d.code("sf project deploy start --target-org newOrg --source-dir force-app --test-level RunLocalTests --wait 30")
d.h2("D.4 Restart the scheduled jobs")
d.code("OptimaOmniRouter.scheduleEveryTenMinutes();\nOptimaSlackDigest.scheduleDaily(8);   // 08:00 in the running user's time zone")
d.callout("Deploy succeeds with all tests passing; Setup → Scheduled Jobs shows 6 × “Optima Omni router” and “Optima Slack morning digest”.",
          fill="E6F3D6", lead="Check: ")
d.callout("The deploy does not grant field access on new objects to anyone. The Copilot code reads its own tables in system mode, "
          "so no profile changes are needed; give admins field access only if you want to look at the records.", lead="Note: ")

# ------------------------------------------------------------------ E
d.h1("E. Notifications (Phase 1)")
d.steps([
    "Check the Channel ID in SlackNotificationService (`'LOAN_REVIEW' => 'C0CADS14Y3W'`) matches your channel (B.5).",
    "Check both subscriber configurations run as an internal user who has **Optima Loan Agent Access** (C.3): "
    "Setup → Platform Events → Optima Slack Message / Optima Copilot Request → **Subscriptions** → the trigger shows Running and the user.",
    "Check Optima_Portal_Setting (custom metadata) → Default → **Site Base URL** is the live website address (used in applicant emails).",
    "Submit a test application on the website → a “New application” post appears in the channel.",
])

# ------------------------------------------------------------------ F
d.h1("F. Einstein AI for Copilot")
d.steps([
    "Setup → Quick Find `Einstein Setup` → switch **Turn on Einstein** on (accept the terms).",
    "Setup → **Agentforce Agents** / Einstein Copilot settings: enabled in our org (`EinsteinCopilot.settings`: enableEinsteinGptCopilot = true).",
    "Assign the permission set **CopilotSalesforceUser** to the integration user mahesh.cheegiti@optima.poc (the user that runs Copilot).",
    "Check with Execute Anonymous (expects `{\"intent\":\"my_queue\"}`):",
])
d.code("aiplatform.ModelsAPI.createChatGenerations_Request req = new aiplatform.ModelsAPI.createChatGenerations_Request();\n"
       "req.modelName = 'sfdc_ai__DefaultGPT4OmniMini';\n"
       "aiplatform.ModelsAPI_ChatGenerationsRequest body = new aiplatform.ModelsAPI_ChatGenerationsRequest();\n"
       "aiplatform.ModelsAPI_ChatMessageRequest m = new aiplatform.ModelsAPI_ChatMessageRequest();\n"
       "m.role = 'user';\nm.content = 'Reply with exactly: {\"intent\":\"my_queue\"}';\n"
       "body.messages = new List<aiplatform.ModelsAPI_ChatMessageRequest>{ m };\nreq.body = body;\n"
       "System.debug(new aiplatform.ModelsAPI().createChatGenerations(req).Code200.generationDetails.generations[0].content);")
d.callout("Agentforce's Employee Agent for Slack needs a separate licence that the trial org doesn't have. That is why Copilot is a custom bot using the Models API.",
          fill="E3F2FB", lead="Why not Agentforce in Slack? ")

# ------------------------------------------------------------------ G
d.page_break()
d.h1("G. Public endpoints on the Optima site")
d.h2("G.1 Guest user permissions")
d.steps([
    "Setup → **Users** → find **Optima Poc Site Guest User** (or Experience Builder → Settings → General → Guest User Profile).",
    "**Permission Set Assignments** → **Edit Assignments** → add **Optima Portal Guest** → **Save**.",
    "This permission set gives Apex class access to `OptimaSlackEventsResource` and `OptimaSlackInteractResource`, "
    "and **Create + Read** on `Optima_Copilot_Request__e`, `Optima_Slack_Message__e` and `Optima_Route_Request__e`.",
])
d.callout("Without Create on the platform event, the guest's publish fails silently (API 68 runs DML and publishes in user mode). "
          "The guest must never get access to the Slack credential.", lead="Important: ")
d.h2("G.2 Find the endpoint address")
d.para("Apex REST does **not** work on the normal site address (`/OptimaPoC/services/apexrest/…` returns 501 “URL No Longer Exists”). "
       "It works on the site's **vforcesite** prefix:")
d.table(["Endpoint", "URL"], [
    ("Events (chat)", f"`{EVENTS_URL}`"),
    ("Interactivity (buttons)", f"`{INTERACT_URL}`"),
], [3.6, W - 3.6], size=8.5)
d.h2("G.3 Check")
d.code(f"curl -X POST -H \"Content-Type: application/json\" -d \"{{}}\" {EVENTS_URL}")
d.callout("HTTP **401** with `{\"ok\":false}` = the endpoint is live and refusing unsigned calls (correct). 404 / 501 = wrong URL or no class access.",
          fill="E6F3D6", lead="Check: ")

# ------------------------------------------------------------------ H
d.h1("H. Signing Secret in Salesforce")
d.steps([
    "Slack app → **Basic Information** → **App Credentials** → **Signing Secret** → **Show** → **Copy**. "
    "(Not the Client Secret and not the Verification Token.)",
    "Salesforce Setup → Quick Find `Custom Settings` → **Optima Copilot Setting** → **Manage**.",
    "Click the **New** button at the top (organisation-level default value).",
    "Paste into **Signing Secret** → **Save**.",
])
d.callout("The setting is Public because trial orgs can't create Protected custom settings. Only admins can see it in Setup.", lead="Note: ")
d.callout("Do H before I: Slack verifies the Request URL immediately, and our endpoint checks the signature even for that first request.",
          lead="Order matters: ")

# ------------------------------------------------------------------ I
d.page_break()
d.h1("I. Slack: events, Socket Mode, interactivity")
d.h2("I.1 Turn Socket Mode OFF")
d.steps([
    "Slack app → **Socket Mode** (under Settings) → switch **Enable Socket Mode** **off** → confirm.",
])
d.callout("This cost us an hour: with Socket Mode on, Slack still shows the Request URL as Verified but sends events over a socket "
          "instead, so Salesforce never receives them. The Event Subscriptions page then says “Socket Mode is enabled. You won't need to specify a Request URL.”",
          fill="FBE4E4", lead="Must be off: ")
d.h2("I.2 Event Subscriptions (chat)")
d.steps([
    "Slack app → **Event Subscriptions** → switch **Enable Events** on.",
    f"Request URL: `{EVENTS_URL}` → wait for **Verified ✓**.",
    "Open **Subscribe to bot events** → **Add Bot User Event** → add `app_mention`, `message.im` and `app_home_opened` (Home tab). "
    "(Not under “Subscribe to events on behalf of users”.)",
    "Click **Save Changes** at the bottom of the page.",
    "Reinstall when the yellow banner appears (**reinstall your app** → **Allow**).",
])
d.h2("I.3 Interactivity (buttons and pop-ups)")
d.steps([
    "Slack app → **Interactivity & Shortcuts** → switch **Interactivity** on.",
    f"Request URL: `{INTERACT_URL}` → **Save Changes**.",
])
d.h2("I.4 App Home")
d.steps([
    "Slack app → **App Home** → **Messages Tab** on, **Allow users to send Slash commands and messages from the messages tab** ticked (B.4).",
    "Same page → **Home Tab** → switch **on** (Phase 3 dashboard). Without it, Slack shows only Messages and About.",
    "In the Slack desktop app press **Ctrl+R** so the app picks up the new name and the message box.",
])
d.callout("Slack app → OAuth & Permissions shows all six scopes; Event Subscriptions shows Verified with two bot events and no Socket Mode message.",
          fill="E6F3D6", lead="Check: ")

# ------------------------------------------------------------------ J
d.h1("J. People")
d.table(["Person", "Salesforce permission sets", "Slack"], [
    ("Loan officers (Mahesh, Arnav, Bhanu)", "Optima Loan Officer · Optima Loan Agent Access · Optima Omni Channel", "Member of the workspace and #optima-loan-review"),
    ("Loan managers (Jayapratap, Khateeja)", "Optima Loan Manager · Optima Loan Agent Access · Optima Omni Channel", "Member of the workspace and #optima-loan-review"),
    ("Integration user (mahesh.cheegiti@optima.poc)", "Optima Loan Agent Access · CopilotSalesforceUser · System Administrator profile", "Runs the relays (subscriber configurations)"),
    ("Site guest user", "Optima Portal Guest only", "—"),
], [5.0, 7.4, W - 12.4], size=8.5)
d.steps([
    "For each person, the **Email** on their Salesforce user must be exactly the email of their Slack profile. This is how DMs, Copilot and buttons know who they are.",
    "Check: Setup → Users → user → Email; Slack → profile → Contact information.",
])

# ------------------------------------------------------------------ K
d.page_break()
d.h1("K. Test everything")
d.table(["#", "Do", "Expect"], [
    ("1", "Website: submit an application", "Channel post “New application” with Assign to me + Open application"),
    ("2", "Click **Assign to me**", "Post shows “👤 Taken by <you>”; owner changed in Salesforce"),
    ("3", "DM Copilot: `help`", "Help text within ~5 seconds"),
    ("4", "`what's on my plate today?` · `¿qué tengo pendiente hoy?`", "Your queue (English / Spanish)"),
    ("5", "`status of AF-xx` · `what documents are missing on AF-xx?`", "Status with Open link · document list"),
    ("6", "`ask AF-xx for a clearer photo of the ID` → `yes`", "More Information Required; applicant email; Slack DM flow (Phase 1)"),
    ("7", "Applicant re-uploads and submits", "DMs “New document uploaded” and “Applicant sent the requested information” to the owner"),
    ("8", "Verify documents → `send AF-xx to the manager` → `yes`", "Pending Manager Approval; post with Approve / Reject"),
    ("9", "As a manager: **Approve**, change amount, submit", "Approved; post “✅ Approved by …”; Lead converted; DM to the officer"),
    ("10", "As an officer: click **Approve** on another post", "Pop-up: only loan managers can approve"),
    ("11", "In #optima-loan-review: `@Optima Copilot anything overdue?`", "Reply in a thread"),
    ("11b", "Slack → Apps → Optima Copilot → **Home** tab (officer, then manager)", "Officer: my work, unassigned with Assign to me; manager: approvals with Approve / Reject"),
    ("12", "Next morning 08:00", "Digest DM to each officer and manager"),
], [0.8, 8.2, W - 9.0], size=8.5)

# ------------------------------------------------------------------ L
d.h1("L. Troubleshooting")
d.table(["Symptom", "Cause", "Fix"], [
    ("Copilot never answers; Request URL is Verified", "Socket Mode is on", "I.1: turn Socket Mode off"),
    ("Copilot never answers; Socket Mode off", "Events not saved or app not reinstalled", "I.2 Save Changes, then reinstall; Ctrl+R in Slack"),
    ("Request URL won't verify", "Wrong Signing Secret, wrong URL, or guest lacks class access", "Re-copy the Signing Secret (H); use the vforcesite URL (G.2); G.1"),
    ("Button shows “app responded with 401”", "Form-encoded body re-encoded differently", "Fixed in OptimaSlackInteractResource (tries Slack's encodings); check the secret"),
    ("“Slack took too long to open the form”", "Pop-ups must open within 3 seconds of the click", "Click again; usually fine on the second try"),
    ("“couldn't match your Slack account”", "Slack email ≠ Salesforce email, or user inactive", "J: align the emails"),
    ("“Copilot is for loan officers and managers”", "No officer / manager permission set", "J: assign Optima Loan Officer / Manager"),
    ("Website-triggered Slack messages never arrive", "Guest can't use the token; relay event not allowed", "G.1: Optima Portal Guest (Create on the events); never give the guest the credential"),
    ("Deploy fails: “schedulable class has jobs pending”", "Scheduled jobs reference the classes", "D.2 → deploy → D.4"),
    ("“Protected custom setting” deploy error", "Trial orgs don't allow Protected", "Keep the setting Public"),
    ("“No such column … on Optima_Copilot_Pending__c” at runtime", "API 68 queries in user mode; no field access", "Code uses WITH SYSTEM_MODE (already fixed)"),
    ("No Home tab in Slack", "Home Tab switched off, or app_home_opened not subscribed", "I.4 Home Tab on; I.2 add app_home_opened; reinstall; Ctrl+R"),
    ("Home stays empty", "Event not delivered or Slack email not matched", "Click Messages and back to Home; check logs (L.1); J email match"),
    ("Apex REST 501 “URL No Longer Exists”", "Normal site path doesn't serve Apex REST", "Use /OptimaPoCvforcesite/services/apexrest/…"),
], [5.0, 5.2, W - 10.2], size=8)
d.h2("L.1 Seeing what happened (logs)")
d.steps([
    "Setup → **Debug Logs** → **New** → Traced Entity Type **User** → the **Optima Poc Site Guest User** (shows `/slack/events` and `/slack/interact` requests).",
    "Add a second trace flag for **mahesh.cheegiti@optima.poc** (shows Platform Event Trigger and QueueableHandler: the Copilot stages).",
    "Send a message or click; then open the newest logs. A guest log with no Platform Event Trigger after it = the request was refused or ignored.",
])

# ------------------------------------------------------------------ M
d.h1("M. Maintenance")
d.table(["Task", "How"], [
    ("Rotate the bot token", "Slack app → OAuth & Permissions → Rotate / reinstall → Setup → External Credentials → Slack Bot Credential → Custom Headers → Authorization = `Bearer <new token>`."),
    ("Rotate the Signing Secret", "Slack app → Basic Information → Regenerate → Custom Settings → Optima Copilot Setting → Edit the default."),
    ("Add a person", "Salesforce user with matching email + officer or manager permission sets (J); invite to the channel."),
    ("Change the channel", "Update the Channel ID in SlackNotificationService (CHANNELS) and redeploy (D.2–D.4)."),
    ("Deploy code changes", "Always pause and restart the scheduled jobs around the deploy (D.2, D.4)."),
    ("Rebuild these documents", "`python docs/build/optima_slack_setup_guide.py <out.docx>` · `optima_copilot_brd.py` · `optima_slack_doc.py`."),
], [3.8, W - 3.8], size=8.5)

d.save(out)
