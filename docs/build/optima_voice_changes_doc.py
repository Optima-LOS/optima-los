"""Builds the change list for the voice work (Slack OptiLoan Agent + Opti website), 4-5 November 2026.

Usage:  python docs/build/optima_voice_changes_doc.py <output.docx>
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from optima_docx import OptimaDoc, WIDTH, GREY  # noqa: E402

out = sys.argv[1]
W = WIDTH
P = "force-app/main/default/"
d = OptimaDoc("Optima Digital Loan Origination · Voice Features Change List · v1.0")
d.title("OPTIMA DIGITAL LOAN ORIGINATION", "Voice Features · Change List",
        "Version 1.0 · 5 November 2026 · Owner: Khateeja K (Ksquare) · Org: optimapartnerorg · Branch: new-org (not yet committed)")

d.h1("1. Summary")
d.para("Every file added or changed for the two voice features, and the settings changed directly in the org. "
       "All code is deployed to optimapartnerorg; nothing is committed to git yet.")
d.table(["Feature", "What it does", "New files", "Changed files", "Org settings"], [
    ("Slack voice notes (OptiLoan Agent)", "Officers and managers send a voice clip; Groq Whisper turns it into text; the agent answers", "7", "4", "3"),
    ("Opti website voice", "Customers speak to Opti and hear its answers in the browser", "2 components", "3", "3"),
    ("Documents", "BRDs, guide, diagrams and their build scripts", "15", "—", "—"),
], [3.6, 6.2, 2.2, 2.4, W - 14.4], size=8.5)

# ------------------------------------------------------------------ 2
d.h1("2. Slack Voice Notes (OptiLoan Agent)")
d.h2("2.1 New files")
d.table(["File", "What it is"], [
    (P + "classes/OptimaVoiceTranscriber.cls", "Turns a Slack clip into text: Slack's transcript if ready, otherwise downloads the clip and calls Groq Whisper (whisper-large-v3-turbo)"),
    (P + "classes/OptimaVoiceTranscriberTest.cls", "Tests: Slack transcript, Groq success, Groq failure, no key, missing scope, non-audio files"),
    (P + "objects/Optima_Copilot_Setting__c/fields/Groq_Api_Key__c.field-meta.xml", "Groq API Key field on the Optima Copilot Setting (organisation default)"),
    (P + "namedCredentials/Slack_Files.namedCredential-meta.xml", "Named credential for files.slack.com, using the existing Slack_Bot_Credential, to download clips"),
    (P + "remoteSiteSettings/Groq_API.remoteSite-meta.xml", "Allows calls to https://api.groq.com"),
    ("(+ the two -meta.xml files of the classes)", "API version 68.0"),
], [8.4, W - 8.4], size=8)
d.h2("2.2 Changed files")
d.table(["File", "What changed"], [
    (P + "classes/OptimaSlackEventsResource.cls", "Lets through file_share messages that carry an audio or video clip; other files and edits still ignored"),
    (P + "classes/OptimaCopilotService.cls", "Gets the clip's text before understanding it; “Got your voice note” and per-minute retries when no text yet; "
     "“Heard: …” line on every voice reply, including warnings and summary cards (withHeard)"),
    (P + "classes/OptimaSlackEventsResourceTest.cls", "Test: voice clips handed on, PDFs and edits ignored"),
    (P + "classes/OptimaCopilotServiceTest.cls", "Tests: voice clip understood, wait message, give-up reply, missing scope, Heard line on warnings and cards"),
], [8.4, W - 8.4], size=8)
d.h2("2.3 Changed in the org (not in files)")
d.table(["Where", "Change"], [
    ("Slack app (api.slack.com)", "Bot token scope files:read added; app reinstalled"),
    ("Setup → Custom Settings → Optima Copilot Setting", "Groq API Key entered (organisation default). Never in git"),
    ("Debug log", "Temporary trace flag on Mahesh's user for testing (expired)"),
], [6.0, W - 6.0], size=8.5)

# ------------------------------------------------------------------ 3
d.page_break()
d.h1("3. Opti Website Voice")
d.h2("3.1 New files")
d.table(["File", "What it is"], [
    (P + "lwc/optimaVoiceMic/ (js, html, css, js-meta.xml)", "Mic button: browser speech recognition (en-US / es-SV), live text, sends the text into the Opti chat; "
     "docked beside the typing box and shown only while the chat is open"),
    (P + "lwc/optimaVoiceBubble/ (js, html, css, js-meta.xml)", "Custom Text Message Bubble for the chat window: Optima colours, clickable links, navy speaker button "
     "that reads Opti's replies aloud (English or Spanish voice)"),
], [8.4, W - 8.4], size=8)
d.h2("3.2 Changed files")
d.table(["File", "What changed"], [
    (P + "lwc/optimaFooter/optimaFooter.html", "Includes <c-optima-voice-mic> so the mic is on every main page"),
    (P + "digitalExperiences/site/Optima_Poc1/sfdc_cms__appPage/mainAppPage/content.json",
     "Head markup: bridge script (optimavoicesend → sendTextMessage → optimavoiceresult); isRelaxedCSPLevel false → true"),
    (P + "EmbeddedServiceConfig/MIAW_Channel.EmbeddedServiceConfig-meta.xml", "Custom UI component: Text Message Bubble = optimaVoiceBubble (synced from the org)"),
], [8.4, W - 8.4], size=8)
d.h2("3.3 Changed in the org (not in files)")
d.table(["Where", "Change"], [
    ("Setup → Embedded Service Deployments → MIAW_Channel", "Custom UI Components → Text Message Bubble = Optima Voice Message Bubble"),
    ("Optima Poc site", "Security: Strict CSP → Relaxed CSP (approved 5 November 2026); published"),
    ("Chat site ESW_MIAW_Channel_1759656140823", "Published so the new message bubble is live"),
], [6.0, W - 6.0], size=8.5)

# ------------------------------------------------------------------ 4
d.h1("4. Documents")
d.table(["File", "What it is"], [
    ("docs/Optima_OptiLoan_Agent_Voice_Notes_BRD.docx", "BRD for Slack voice notes, with before/after numbers and test log"),
    ("docs/Optima_OptiLoan_Agent_Voice_Notes.docx", "Short guide to Slack voice notes"),
    ("docs/Optima_Opti_Voice_BRD.docx", "BRD for the Opti website voice"),
    ("docs/Optima_Voice_Change_List.docx", "This document"),
    ("docs/build/optima_voice_brd.py · optima_voice_notes_doc.py · optima_opti_voice_brd.py · optima_voice_changes_doc.py", "Build scripts for the documents above"),
    ("docs/build/optima_voice_diagrams.py", "Draws the flow diagrams"),
    ("docs/build/diagrams/voice_notes/ (voice_flow.png, voice_flow_groq.png, opti_voice_flow.png)", "Flow diagrams"),
    ("docs/screenshots/ (slack_voice_note_answer.png, slack_voice_groq_summary.png, opti_voice_chat.png)", "Screenshots used in the documents"),
], [8.4, W - 8.4], size=8)

d.h1("5. Not Changed")
d.bullets([
    "Opti (Agentforce Service Agent Loan_Product_Assistance): no change to its topics, actions or instructions.",
    "The OptiLoan Agent's intents, permissions and decision rules: voice uses the same flow as typed questions.",
    "No external credentials or secrets in the repository: the Groq key is only in the org's custom setting.",
])
d.para("To roll back: remove the custom bubble from MIAW_Channel and publish; remove the mic from optimaFooter and publish the site; "
       "blank the Groq API Key to fall back to Slack's own transcript.", color=GREY, size=9)

d.save(out)
