"""Builds the OptiLoan Agent voice notes document.

Usage:  python docs/build/optima_voice_notes_doc.py <docs_dir> <output.docx>
Images: <docs_dir>/build/diagrams/voice_notes/voice_flow.png, <docs_dir>/screenshots/slack_voice_note_answer.png
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from optima_docx import OptimaDoc, WIDTH  # noqa: E402

docs, out = sys.argv[1], sys.argv[2]
W = WIDTH
d = OptimaDoc("Optima Digital Loan Origination · OptiLoan Agent Voice Notes · v1.0")
d.title("OPTIMA DIGITAL LOAN ORIGINATION", "OptiLoan Agent: Voice Notes in Slack",
        "Version 1.0 · 4 November 2026 · Owner: Mahesh Cheegiti (Ksquare) · Org: optimapartnerorg")

# ------------------------------------------------------------------ 1
d.h1("1. Summary")
d.para("Loan officers and managers can now send OptiLoan Agent a Slack **voice clip** instead of typing. OptiLoan Agent answers in text "
       "within about 1 to 4 minutes. Live in optimapartnerorg since 4 November 2026 and tested end to end with the clip "
       "“What's on my plate?”.")
d.bullets([
    "OptiLoan Agent acknowledges the clip at once, then answers when Slack's transcript is ready.",
    "Each answer starts with what OptiLoan Agent heard, so the user can check it understood them.",
    "No new service or cost: OptiLoan Agent uses the transcript Slack already makes for every clip.",
    "Live, back-and-forth voice (talking to OptiLoan Agent in a huddle or call) is not possible: Slack does not let apps join calls.",
])
d.image(os.path.join(docs, "screenshots", "slack_voice_note_answer.png"),
        "Figure 1 · A voice clip in the OptiLoan Agent DM and OptiLoan Agent's answer with the Heard line", width=13)

# ------------------------------------------------------------------ 2
d.h1("2. How to Use It")
d.steps([
    "Open the direct message with **OptiLoan Agent** in Slack (or @mention it in a channel).",
    "Hold the microphone button in the message box and ask the question, e.g. “What's on my plate?” or “What is the status of AF-1042?”.",
    "Send the clip. OptiLoan Agent replies at once: “Got your voice note, I'll answer in a moment...”.",
    "Within about 1 to 4 minutes the answer arrives, starting with **Heard: “What's on my plate?”**.",
])
d.para("Anything OptiLoan Agent can answer in text works by voice too, including decisions such as approve or reject, which still ask "
       "for a yes / no confirmation. If no transcript is ready after about 4 minutes, OptiLoan Agent replies “I couldn't make out that "
       "voice note” and the user can type the question instead.")

# ------------------------------------------------------------------ 3
d.h1("3. How It Works")
d.image(os.path.join(docs, "build", "diagrams", "voice_notes", "voice_flow.png"),
        "Figure 2 · Voice clip flow: OptiLoan Agent re-checks Slack each minute until the transcript is ready")
d.table(["Component", "Role"], [
    ("OptimaSlackEventsResource", "Slack Events endpoint. Now lets through `file_share` messages that carry an audio or video clip; other files and edits are still ignored"),
    ("OptimaCopilotService.Understand", "Posts the acknowledgement, asks for the transcript, re-checks each minute (up to 4 times), then hands the text to the normal OptiLoan Agent flow"),
    ("OptimaVoiceTranscriber (new)", "Reads Slack's transcript from `files.info` (`transcription.status` / `preview.content`); reports Ready, Processing, Missing scope or Failed"),
    ("OptimaCopilotService.decide", "Adds the “Heard” line to the top of the answer"),
], [5.4, W - 5.4], size=8.5)
d.para("Voice answers use the same intents, permissions and confirmations as typed questions.", size=9)

# ------------------------------------------------------------------ 4
d.h1("4. Setup")
d.table(["Item", "Detail", "Status"], [
    ("Slack app scope", "Bot token scope `files:read` on the OptiLoan Agent app, then Reinstall to Workspace. Without it OptiLoan Agent replies that it needs files:read", "Done"),
    ("Slack events", "No change: clips arrive through the existing `message.im` and `app_mention` events", "Done"),
    ("Salesforce credential", "No change: `files.info` goes through the existing `Slack_API` named credential", "Done"),
    ("Apex", "New OptimaVoiceTranscriber (+ test); OptimaSlackEventsResource, OptimaCopilotService and their tests changed; 21 tests pass", "Done"),
], [3.6, W - 5.8, 2.2], size=8.5, status_col=2)
d.callout("The **Optima Slack morning digest** scheduled job blocks deploys of OptimaCopilotService. Abort it, deploy, then run "
          "`OptimaSlackDigest.scheduleDaily(8);`.", lead="Deploying: ")

# ------------------------------------------------------------------ 5
d.page_break()
d.h1("5. Limits and Known Behaviour")
d.para("The wait comes from Slack, not Salesforce: Slack shows the caption to the user at once, but shares it with bots only "
       "1 to 3 minutes later. Until then `files.info` returns `transcription.status = none`.")
d.table(["Topic", "Behaviour"], [
    ("Check schedule", "OptiLoan Agent asks Slack at about 0, 1, 2, 3 and 4 minutes after the clip and answers on the first check that has the text"),
    ("Org limit", "The org allows only 5 chained Apex jobs, so 4 minutes is the longest OptiLoan Agent can wait; after that it asks the user to retry or type"),
    ("Accuracy", "The text is Slack's auto-transcript. Application numbers spoken aloud (“A F one zero four two”) may be heard wrongly; the Heard line shows this"),
    ("Language", "Tested in English only (Slack reported locale en-US); Spanish clips still need a test"),
    ("Live voice", "Talking to OptiLoan Agent in a huddle or call is not possible; Slack has no API for apps to join calls"),
], [3.2, W - 3.2], size=8.5)

# ------------------------------------------------------------------ 6
d.h1("6. Next Step: Answers in About 5 Seconds")
d.para("To remove Slack's 1 to 3 minute delay, OptiLoan Agent would download the clip itself (an .m4a of about 40 KB) and send it to a "
       "speech-to-text service, keeping Slack's transcript as a fallback.")
d.table(["Option", "Setup", "Cost"], [
    ("OpenAI Whisper (recommended)", "OpenAI API key; one HTTPS call with the file; English and Spanish", "About $0.006 per audio minute"),
    ("Azure AI Speech", "Speech resource key and region; fits if Ksquare already uses Azure", "Per audio minute, Azure pricing"),
    ("Google Speech-to-Text", "Google Cloud project, service account, audio format handling", "Per audio minute, Google pricing"),
], [4.6, W - 9.0, 4.4], size=8.5)
d.callout("A decision on the provider and an API key, entered by hand in Salesforce Setup as an External Credential "
          "(never deployed). Estimated effort: half a day.", fill="E3F2FB", lead="Needed: ")

d.save(out)
