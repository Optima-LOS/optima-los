"""Builds the OptiLoan Agent Voice Notes BRD (Phase 1 Slack transcript -> Phase 2 Groq Whisper).

Usage:  python docs/build/optima_voice_brd.py <docs_dir> <output.docx>
Images: <docs_dir>/build/diagrams/voice_notes/voice_flow_groq.png (optima_voice_diagrams.py),
        <docs_dir>/screenshots/slack_voice_note_answer.png
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from optima_docx import OptimaDoc, WIDTH, GREY  # noqa: E402

docs, out = sys.argv[1], sys.argv[2]
W = WIDTH
d = OptimaDoc("Optima Digital Loan Origination · OptiLoan Agent Voice Notes BRD · v1.1")
d.title("OPTIMA DIGITAL LOAN ORIGINATION", "OptiLoan Agent · Voice Notes BRD",
        "Version 1.1 · 5 November 2026 · Owner: Mahesh Cheegiti (Ksquare) · Org: optimapartnerorg · Slack: Optima LOS")

# ------------------------------------------------------------------ 1
d.h1("1. Purpose")
d.para("Loan officers and managers are often away from a keyboard. OptiLoan Agent now accepts a **Slack voice clip** "
       "as well as typed text: the officer records a question, and OptiLoan Agent answers in text with the same rules as a typed question. "
       "This BRD covers the feature and how much faster it became when speech-to-text moved from Slack's own transcript "
       "(Phase 1) to Groq Whisper (Phase 2).")

# ------------------------------------------------------------------ 2
d.h1("2. Improvement at a Glance")
d.para("With Groq Whisper, a voice question is now answered in **about 4 seconds, as fast as a typed question** (4.4 s), "
       "down from **about 3 minutes** with Slack's transcript, and every clip was answered. Times are measured from Slack's "
       "own message timestamps in optimapartnerorg on 4 and 5 November 2026 (section 2.1).")
d.table(["Measure", "Before (typing only)", "Phase 1 · Slack transcript", "Phase 2 · Groq Whisper"], [
    ("Ask by voice", "No", "Yes", "Yes"),
    ("Clip to text", "—", "1–3 minutes (Slack shares the transcript with apps late)", "**0.2 seconds**"),
    ("Clip to answer", "4.4 s for a typed question", "**188 s** (first build) and **65 s** (checks every minute)", "**4.1 s** typical (3.1–4.2 s on 4 of 5 clips; one 22 s)"),
    ("Compared with typing", "—", "15 to 43 times slower", "**The same**"),
    ("Clips answered", "—", "**2 of 4** (50%)", "**5 of 5** (100%)"),
    ("While waiting", "—", "“Got your voice note, I'll answer in a moment...”", "No wait message needed"),
    ("Cost", "—", "Free", "Free (Groq free tier)"),
], [3.0, 2.8, 5.0, W - 10.8], size=8.5)
d.callout("Clip to answer went from 188 seconds to about 4 seconds, **about 45 times faster** (16 times faster than the improved "
          "Phase 1 at 65 s). Clip to text went from 1–3 minutes to 0.2 seconds. Every clip got an answer, against half in Phase 1.",
          fill="E6F3D6", lead="Result: ")

d.h2("2.1 Test log")
d.table(["Clip (IST)", "Length", "Version", "Clip to answer", "What happened"], [
    ("4 Nov 15:34", "2.4 s", "Phase 1, first build", "1.6 s", "“Couldn't make out”: Slack's transcript not ready yet"),
    ("4 Nov 15:41", "3.3 s", "Phase 1, first build", "No reply", "Retries hit the org limit of 5 chained jobs"),
    ("4 Nov 15:54", "2.5 s", "Phase 1, retries", "188 s", "“What's on my plate?” answered"),
    ("5 Nov 12:38", "2.4 s", "Phase 1, checks every minute", "65 s", "Wait message after 2.4 s, then the answer"),
    ("5 Nov 12:53", "3.3 s", "Phase 2, Groq", "22 s", "Text in 2 s; a one-off 22 s delay inside Salesforce"),
    ("5 Nov 13:02", "7.4 s", "Phase 2, Groq", "3.1 s", "Answered: AF-00000012 not found (data, not voice)"),
    ("5 Nov 13:04", "3.9 s", "Phase 2, Groq", "4.1 s", "Answered: AF-00000012 not found (data, not voice)"),
    ("5 Nov 13:05", "5.3 s", "Phase 2, Groq", "4.0 s", "“Status of application AF0006” → AF-00000006 status"),
    ("5 Nov 13:05", "6.0 s", "Phase 2, Groq", "4.2 s", "AF-00000006 summary card"),
    ("4 Nov 14:41", "typed", "Baseline", "4.4 s", "“can you give pending applications”"),
], [2.4, 1.4, 3.6, 2.4, W - 9.8], size=8.5)
d.para("AF-00000006 is an old test record with no status or amounts, so its answers show blanks; the voice part worked. "
       "On the 12:53 clip Whisper added words from background noise (“I love the 34, 30 plus people”); the Heard line makes this visible.",
       color=GREY, size=8.5)

d.page_break()
d.image(os.path.join(docs, "screenshots", "slack_voice_note_answer.png"),
        "Figure 1 · Phase 1 (4 November): the answer came 188 seconds after the clip", width=12.5)
d.image(os.path.join(docs, "screenshots", "slack_voice_groq_summary.png"),
        "Figure 2 · Phase 2 (5 November): status and summary of AF-00000006 by voice, about 4 seconds each. "
        "The summary card's Heard line was added after this test.", width=13)

# ------------------------------------------------------------------ 3
d.h1("3. Scope")
d.table(["In scope (delivered)", "Out of scope"], [
    ("Voice clips in the OptiLoan Agent DM or with an @mention in a channel", "Live voice conversation in a huddle or call (Slack does not let apps join calls)"),
    ("Every question and decision OptiLoan Agent handles in text, by voice", "Spoken (audio) replies from OptiLoan Agent"),
    ("“Heard” line on every voice answer", "Storing the audio or transcript in Salesforce"),
    ("Groq Whisper transcription with Slack's transcript as fallback", "Voice on the Optima website or in Salesforce"),
], [W / 2, W / 2], size=8.5)

d.h1("4. Users")
d.para("The same people as OptiLoan Agent: **loan officers** (Optima_Loan_Officer) and **loan managers** (Optima_Loan_Manager), "
       "matched from Slack to Salesforce by email. A voice clip gets exactly the answers and decisions the same person would get by typing.")

# ------------------------------------------------------------------ 5
d.h1("5. Business Requirements")
d.table(["ID", "Requirement", "How it is met", "Status"], [
    ("BR-V01", "Officers and managers can ask OptiLoan Agent by voice instead of typing.", "Slack voice clips (file_share with audio) are accepted in the DM and with @mentions.", "Done"),
    ("BR-V02", "The answer arrives within seconds.", "Groq Whisper turns the clip into text in about 0.2 s; answers in about 4 s, as fast as typing.", "Done"),
    ("BR-V03", "The user can see what OptiLoan Agent understood.", "Every voice reply, including warnings and summary cards, starts with “Heard: …”.", "Done"),
    ("BR-V04", "Voice follows the same rules as text.", "The text goes through the normal OptiLoan Agent flow: user match, permissions, yes/no confirmation for decisions.", "Done"),
    ("BR-V05", "English and Spanish.", "Whisper detects the language; Spanish replies as for typed Spanish.", "To test"),
    ("BR-V06", "A speech service problem must not lose the question.", "If Groq fails, OptiLoan Agent uses Slack's transcript and checks every minute for up to 4 minutes.", "Done"),
    ("BR-V07", "No new licence or paid service for the PoC.", "Groq free tier; Slack transcript is free.", "Done"),
    ("BR-V08", "Secrets stay out of code.", "Groq key in the Optima Copilot Setting (Setup); Slack token in the Slack_Bot_Credential external credential.", "Done"),
], [1.5, 4.8, W - 8.6, 2.3], size=8.5, status_col=3)

# ------------------------------------------------------------------ 6
d.h1("6. Solution Flow")
d.image(os.path.join(docs, "build", "diagrams", "voice_notes", "voice_flow_groq.png"),
        "Figure 3 · Voice clip to answer (Phase 2): Groq Whisper first, Slack's transcript as fallback", width=9)
d.table(["Component", "Role"], [
    ("OptimaSlackEventsResource", "Slack Events endpoint: signature check; lets through file_share messages that carry an audio or video clip"),
    ("OptimaCopilotService.Understand", "Gets the text for the clip, then hands it to the normal OptiLoan Agent flow; retries each minute only when no text is available"),
    ("OptimaVoiceTranscriber", "Slack's transcript if ready; otherwise downloads the clip and calls Groq Whisper (whisper-large-v3-turbo)"),
    ("Slack_Files (named credential)", "Downloads the clip from files.slack.com with the existing Slack bot credential"),
    ("Groq_API (remote site)", "Allows calls to api.groq.com"),
    ("Optima_Copilot_Setting__c.Groq_Api_Key__c", "Groq API key (organisation default); blank = Phase 1 behaviour"),
], [5.4, W - 5.4], size=8.5)

# ------------------------------------------------------------------ 7
d.h1("7. Configuration")
d.table(["Item", "Where", "Status"], [
    ("Slack bot scope files:read", "api.slack.com → OptiLoan Agent → OAuth & Permissions; reinstall the app", "Done"),
    ("Groq API key", "console.groq.com → API Keys; pasted in Setup → Custom Settings → Optima Copilot Setting → Groq API Key (new org only)", "Done"),
    ("Apex, named credential, remote site, field", "Deployed to optimapartnerorg; 24 tests pass (Heard line on all replies: 5 November)", "Done"),
], [4.4, W - 6.6, 2.2], size=8.5, status_col=2)
d.callout("The Optima Slack morning digest scheduled job blocks deploys of OptimaCopilotService: abort it, deploy, then run "
          "`OptimaSlackDigest.scheduleDaily(8);`.", lead="Deploying: ")

# ------------------------------------------------------------------ 8
d.h1("8. Security and Data")
d.table(["Topic", "Detail"], [
    ("What leaves Salesforce", "The audio clip goes to Groq to be transcribed; the text goes to the Einstein Models API as for typed questions."),
    ("What is stored", "Nothing new: the clip stays in Slack; the transcript is used for the answer and not saved."),
    ("Keys", "Groq key only in the custom setting; Slack token only in Slack_Bot_Credential. Neither is in code or the repository."),
    ("Production", "Groq's free tier is for the PoC. For the client, review Groq's data terms or move to a paid plan or OpenAI / Azure under a company agreement."),
], [3.6, W - 3.6], size=8.5)

d.h1("9. Limits")
d.table(["Limit", "Value"], [
    ("Groq free tier", "20 requests a minute, 2,000 a day, 28,800 audio seconds a day; each clip counts as at least 10 seconds, so about 2,800 short clips a day"),
    ("Clip size", "Up to 25 MB on the free tier (a 30-second clip is about 0.1 MB)"),
    ("Fallback wait", "Up to 4 minutes (the org allows 5 chained background jobs)"),
], [3.6, W - 3.6], size=8.5)
d.para("Groq limits are as published in November 2026 and can change.", color=GREY, size=8.5)

# ------------------------------------------------------------------ 10
d.h1("10. Error Handling")
d.table(["Situation", "What the user sees"], [
    ("Groq unavailable, over the limit or key missing", "Answer from Slack's transcript after 1–4 minutes, with “Got your voice note…” first"),
    ("Nothing usable after 4 minutes", "“I couldn't make out that voice note. Please try again or type your question.”"),
    ("Slack app missing the files:read scope", "“I can't read voice notes yet: the Optima Copilot Slack app needs the files:read scope.”"),
    ("A file that is not audio (PDF, image)", "Ignored, as before"),
], [6.0, W - 6.0], size=8.5)

d.h1("11. Acceptance Tests")
d.table(["#", "Test", "Expected", "Status"], [
    ("1", "DM a clip “What's on my plate?”", "Answer with Heard line; officer's queue", "Done"),
    ("2", "Same with Groq configured", "Answer in about 4 s; no wait message", "Done"),
    ("3", "Clip “Status of application AF0006”", "AF-00000006 status (4.0 s)", "Done"),
    ("4", "Clip asking for a summary of AF-00000006", "Summary card (4.2 s)", "Done"),
    ("5", "Clip about an application that does not exist", "“Not found” warning (3.1 s)", "Done"),
    ("6", "Repeat tests 4 and 5", "Heard line on the card and on the warning", "To test"),
    ("7", "Clip in Spanish “¿Qué tengo pendiente hoy?”", "Heard line in Spanish; Spanish reply", "To test"),
    ("8", "Clip “Reject AF-xx because income can't be verified” → “yes”", "Yes/no confirmation, then rejected as the officer", "To test"),
    ("9", "Blank the Groq key and send a clip", "Wait message, then the answer from Slack's transcript", "To test"),
    ("10", "Send a PDF to OptiLoan Agent", "No reply", "Done"),
], [0.8, 6.0, W - 9.0, 2.2], size=8.5, status_col=3)

d.h1("12. Next Steps")
d.bullets([
    "Run tests 6 to 9 (Heard line on cards and warnings, Spanish, a decision by voice, fallback).",
    "Check why AF-00000012 is not found in optimapartnerorg (data, not voice).",
    "Regenerate the Groq key (the current one was shared in a screenshot).",
    "Before the client goes live: choose the production speech service and agree its data terms.",
])

d.save(out)
