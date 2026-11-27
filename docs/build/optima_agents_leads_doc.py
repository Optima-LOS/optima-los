"""One name for the voice agents, and creating leads from Slack (OptiAsistente).

Usage:  python docs/build/optima_agents_leads_doc.py <docs_dir> <output.docx>
Images: <docs_dir>/build/diagrams/agents_leads/agents_named.png and slack_lead_flow.png (optima_agents_leads_diagrams.py)
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from optima_docx import OptimaDoc, WIDTH, GREY  # noqa: E402

docs, out = sys.argv[1], sys.argv[2]
W = WIDTH
img = os.path.join(docs, "build", "diagrams", "agents_leads")
d = OptimaDoc("Optima Digital Loan Origination · Voice Agents: One Name and Slack Leads · v1.0")
d.title("OPTIMA DIGITAL LOAN ORIGINATION", "Voice Agents · One Name and Slack Lead Creation",
        "Version 1.0 · 16 November 2026 · Owner: Mahesh Cheegiti (Ksquare) · Org: optimapartnerorg")

# ------------------------------------------------------------------ 1
d.h1("1. Summary")
d.para("Two enhancements from Valentin's feedback on the voice demo: one name across the voice agents, and creating leads "
       "from Slack by text or voice.")
d.table(["Enhancement", "Where it stands", "Status", "Owner"], [
    ("One name for the three agents",
     "The website chat is renamed from OptiVoice to **Olivia**, the name the phone line already uses. The Slack agent "
     "(OptiAsistente) is still to be agreed.", "In progress", "Mahesh"),
    ("Create leads from Slack",
     "Built and deployed 11 November 2026. Officers create a lead by typing or with a voice note, in English or Spanish; "
     "the agent asks for anything missing, confirms, then registers the customer exactly like the website.", "Done", "Mahesh"),
], [4.2, W - 9.2, 2.6, 2.4], size=9, status_col=2)

# ------------------------------------------------------------------ 2
d.h1("2. One Name for the Voice Agents")
d.para("Customers met three names: **OptiVoice** on the website, **Olivia** on the phone and **OptiAsistente** in Slack. The "
       "website chat and the phone line are the same Agentforce agent (the phone reaches it through the Agent API), so on "
       "12 November the website agent was renamed **Olivia**. Customers now hear and read the same name and greeting on both. "
       "OptiAsistente is a separate assistant for Optima staff, built in Apex with the Einstein Models API.")
d.image(os.path.join(img, "agents_named.png"),
        "Figure 1 · The three channels after the rename: website and phone are one agent, Olivia", width=12)
d.table(["Channel", "Name", "Runs on", "Used by"], [
    ("Website chat", "**Olivia** (was OptiVoice)", "Agentforce agent Loan_Product_Assistance", "Customers"),
    ("Phone, +1 (737) 250-8034", "**Olivia**", "The same Agentforce agent, through the Agent API (Twilio line)", "Customers"),
    ("Slack DM or @mention", "**OptiAsistente**", "Apex (OptimaCopilotService) + Einstein Models API", "Loan officers and managers"),
], [4.2, 3.6, W - 11.8, 4.0], size=9)

d.h2("2.1 What changed on 12 November")
d.bullets([
    "Agent name, description and instructions: Olivia introduces herself as “Olivia, Optima's virtual assistant” "
    "(Spanish: “Soy Olivia, tu asistente virtual de Optima”), the same wording as on the phone.",
    "Welcome message in both languages: “Hi! I'm Olivia, Optima's virtual assistant…” / “¡Hola! Soy Olivia…”.",
    "The About Optima topic and the website microphone (“Ask Olivia by voice”, “Pregúntale a Olivia por voz”).",
    "Checked on the live site: the chat header reads Olivia, and “Who are you?” is answered “Hi! I'm Olivia…”.",
])
d.para("Salesforce does not change an active agent, so the agent was switched off for about a minute while the change was "
       "deployed, then switched back on. Teammates' changes from the same day were pulled first and kept.", color=GREY, size=9)

d.h2("2.2 To agree")
d.table(["Decision", "Options", "Suggestion"], [
    ("Name of the Slack agent", "Keep OptiAsistente (a staff tool, not seen by customers) or rename it Olivia",
     "Rename to Olivia for one brand; it is a label change in the Slack app and the agent's replies"),
    ("Look", "One avatar and colours for chat, phone materials and the Slack app icon",
     "Use the Olivia robot avatar and Optima navy and green everywhere"),
    ("Greeting", "The same first sentence in every channel",
     "“Hi! I'm Olivia, Optima's virtual assistant” / “¡Hola! Soy Olivia, tu asistente virtual de Optima”"),
], [3.8, 6.6, W - 10.4], size=9)

# ------------------------------------------------------------------ 3
d.h1("3. Create Leads from Slack")
d.para("Loan officers can create a lead in Slack instead of the website form: typed or as a voice note, in English or "
       "Spanish. The agent keeps the details between messages, asks for what is missing, checks each answer, and shows "
       "everything for confirmation. On “yes” it runs **the website's own registration code**, so the customer gets the "
       "same records and the same email with the link to finish the application online.")
d.image(os.path.join(img, "slack_lead_flow.png"), "Figure 2 · Creating a lead from Slack, end to end", width=W)

d.h2("3.1 How it works")
d.steps([
    "The officer writes or says, for example, “Create a lead for María López, working capital loan”. A voice note is "
    "turned into text first, and the reply starts with Heard: “…”.",
    "The Einstein model reads the request and any details in it: name, email, mobile, product, amount and term.",
    "The agent keeps a draft and checks each detail. If anything required is missing, it asks for it, two items at a time.",
    "The officer answers in the next message, for example “maria@example.com, 7000 1234”. The model sees the draft, so "
    "a message that is only an email or a number is understood as an answer.",
    "Once the required details are there, the agent asks once for the amount and term (the officer can say “skip”).",
    "It shows the summary and asks whether the customer agreed to Optima's privacy notice. The officer replies "
    "**yes**, says what to change, or **cancel**.",
    "On yes, the website's registration creates the Lead, the application, the applicant and the document checklist, "
    "and emails the customer the secure link. The officer gets the application number and a link to open it in Salesforce.",
])

d.h2("3.2 Example")
d.table(["Who", "Message"], [
    ("Officer", "Create a lead for María López, working capital loan"),
    ("OptiAsistente", "Got it: María López, Working Capital Loan. What's the customer's email and mobile number?"),
    ("Officer", "maria.lopez@example.com, 7000 1234"),
    ("OptiAsistente", "How much does María want to borrow, and over how many months? It also shows the product's amount "
     "and term limits. Say skip if you don't know yet."),
    ("Officer", "3000 for 12 months"),
    ("OptiAsistente", "New lead, please check: name, email, mobile +503 7000-1234, product, $3,000.00 over 12 months, "
     "emails in Spanish. Did María agree to Optima's privacy notice? Reply yes, tell me what to change, or cancel."),
    ("Officer", "yes"),
    ("OptiAsistente", "Lead and application AF-000000xx created for María López. María got an email at "
     "maria.lopez@example.com with the link to finish the application. Open AF-000000xx in Salesforce"),
], [3.0, W - 3.0], size=9)

d.h2("3.3 Rules")
d.table(["Rule", "Detail"], [
    ("Required", "Full name, email, mobile and product, the same as the website. Privacy consent is confirmed before anything is saved."),
    ("Optional", "Amount and term, asked once; the customer can add them on the website."),
    ("Checks", "Valid email; Salvadoran mobile (8 digits starting with 2, 6 or 7); one of the website's active products, "
               "in English or Spanish; amount and term within the product's limits. A wrong detail is explained and asked again."),
    ("Language", "Replies follow the language of the officer's latest sentence. A message that is only data keeps the "
                 "conversation's language. The customer's emails and website default to Spanish unless the officer says otherwise."),
    ("What is created", "Lead (source Slack), application (status Registered, channel Slack), primary applicant and document "
                        "checklist; the email with the secure link. The officer owns the application and the new lead."),
    ("Existing customer", "If the email belongs to a customer, a new application is started on their customer record "
                          "instead of a new lead, as on the website."),
    ("Who can use it", "Loan officers."),
    ("Draft", "Kept for 30 minutes; other questions in between are answered and the draft stays. Nothing is saved until "
              "the officer says yes; cancel removes the draft."),
], [3.4, W - 3.4], size=9)

d.h2("3.4 Testing")
d.bullets([
    "7 automated tests for the lead flow, and all 82 related tests (agent, website registration, emails) pass; "
    "the new code has 91% test coverage.",
    "Tested live in Slack on 11 November: lead and application AF-00000064 created for María López, with the email sent.",
    "Fixed the same day: a message like “Create a lead for María López” was answered in Spanish because of the name. "
    "The language is now decided from the sentence's own words.",
])

d.h2("3.5 Components")
d.table(["Component", "Change"], [
    ("OptimaCopilotLeads (new Apex class)", "The conversation: draft, checks, questions, summary, and the registration"),
    ("OptimaCopilotService", "New request types (create lead, details, skip); gives the model the draft; language from the sentence; help text"),
    ("OptimaPortalService", "Registration accepts the source and channel (website still Web / Website); lists the website's active products"),
    ("ApplicationForm.Channel__c", "New value: Slack"),
    ("OptimaCopilotLeadsTest (new)", "Tests for the whole flow, checks, skip and cancel, existing customers and language"),
], [5.6, W - 5.6], size=9)

d.save(out)
