"""Builds the Opti Website Voice BRD (speak to Opti and hear its answers on the Optima website).

Usage:  python docs/build/optima_opti_voice_brd.py <docs_dir> <output.docx>
Images: <docs_dir>/build/diagrams/voice_notes/opti_voice_flow.png (optima_voice_diagrams.py),
        <docs_dir>/screenshots/opti_voice_chat.png
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from optima_docx import OptimaDoc, WIDTH, GREY  # noqa: E402

docs, out = sys.argv[1], sys.argv[2]
W = WIDTH
d = OptimaDoc("Optima Digital Loan Origination · Opti Website Voice BRD · v1.0")
d.title("OPTIMA DIGITAL LOAN ORIGINATION", "Opti · Website Voice BRD",
        "Version 1.0 · 5 November 2026 · Owner: Khateeja K (Ksquare) · Org: optimapartnerorg · Site: Optima Poc")

# ------------------------------------------------------------------ 1
d.h1("1. Purpose")
d.para("Opti is Optima's Agentforce assistant on the website. Customers could only type to it. This BRD covers letting "
       "customers **ask Opti by voice** and **hear its answers read aloud**, in English or Spanish, with no new licence and no cost. "
       "Opti itself is unchanged: voice is a new way to give it text and to listen to its replies.")

d.h1("2. At a Glance")
d.table(["Measure", "Before", "Now"], [
    ("Ask Opti", "Type only", "Type **or speak** (mic beside the typing box)"),
    ("Hear Opti's answer", "No", "**Yes**: speaker button on every Opti reply"),
    ("Languages", "English, Spanish (typed)", "English and Spanish, spoken and read aloud"),
    ("Speech to text", "—", "In the browser, live as the customer speaks"),
    ("Cost and licences", "—", "**None**: the browser's own speech features"),
    ("Change to Opti (Agentforce)", "—", "**None**: Opti receives the same text as when typed"),
], [4.0, 4.6, W - 8.6], size=8.5)
d.image(os.path.join(docs, "screenshots", "opti_voice_chat.png"),
        "Figure 1 · The Opti chat: the mic docked beside the typing box and the speaker button on Opti's reply", width=9)

# ------------------------------------------------------------------ 3
d.h1("3. Scope")
d.table(["In scope (delivered)", "Out of scope"], [
    ("Mic beside the chat's typing box, shown only while the chat is open", "A mic inside the chat's typing area (Salesforce does not allow changing it)"),
    ("Speech to text in the browser, English (en-US) and Spanish (es-SV)", "Firefox (no built-in speech recognition); a Groq fallback is a next step"),
    ("Spoken question sent into the Opti chat as the customer", "Opti speaking automatically without a click"),
    ("Read-aloud button on Opti's replies", "Natural cloud voices (paid services)"),
    ("Opti's message bubbles redrawn in the Optima colours", "Agentforce Voice (Salesforce's licensed voice product)"),
], [W / 2, W / 2], size=8.5)

d.h1("4. Users")
d.para("**Website visitors and applicants** using Opti on the Optima website (guest users), on a computer or a phone, "
       "in Chrome, Edge or Safari. Nothing changes for people who prefer to type.")

# ------------------------------------------------------------------ 5
d.h1("5. Business Requirements")
d.table(["ID", "Requirement", "How it is met", "Status"], [
    ("BR-O01", "Customers can ask Opti by voice.", "Mic beside the typing box; the browser turns speech into text and it is sent into the chat.", "Done"),
    ("BR-O02", "Customers see what was understood before Opti answers.", "The words appear live above the mic, then as the customer's message in the chat.", "Done"),
    ("BR-O03", "Customers can listen to Opti's answers.", "Speaker button on each Opti reply; reads it with the browser's voice, without links or formatting.", "Done"),
    ("BR-O04", "English and Spanish.", "The mic listens in the site's language (EN/ES switch); Spanish replies are read with a Spanish voice. On a phone, Spanish speech was taken as English (section 8).", "In progress"),
    ("BR-O05", "Voice must not change what Opti does.", "Opti receives plain text through the standard chat, exactly as when typed.", "Done"),
    ("BR-O06", "The mic must not get in the way.", "Shown only while the chat is open, docked to the chat window; hidden when it is minimised or closed.", "Done"),
    ("BR-O07", "No new licence or cost.", "Browser speech recognition and speech synthesis; no Salesforce or third-party service.", "Done"),
], [1.5, 4.6, W - 8.4, 2.3], size=8.5, status_col=3)

# ------------------------------------------------------------------ 6
d.h1("6. Solution Flow")
d.image(os.path.join(docs, "build", "diagrams", "voice_notes", "opti_voice_flow.png"),
        "Figure 2 · Speaking to Opti and hearing its answer", width=9)
d.table(["Component", "Where", "Role"], [
    ("optimaVoiceMic (LWC, new)", "Optima website, inside the footer on every main page",
     "Mic button: browser speech recognition, live text, docking beside the chat, EN/ES"),
    ("Bridge script (site head markup)", "Optima website, outside Lightning Web Security",
     "Receives the text and calls the chat's sendTextMessage, retrying while the chat opens"),
    ("optimaVoiceBubble (LWC, new)", "Inside the Opti chat window (custom Text Message Bubble)",
     "Draws each message in the Optima colours with clickable links; speaker button on Opti's replies"),
    ("MIAW_Channel (Embedded Service Deployment)", "Setup", "Uses optimaVoiceBubble for text messages"),
    ("Opti (Loan_Product_Assistance)", "Agentforce Service Agent", "Unchanged; answers the text as usual"),
], [4.6, 5.0, W - 9.6], size=8.5)

# ------------------------------------------------------------------ 7
d.h1("7. Browser Support")
d.table(["Browser", "Speak to Opti", "Hear Opti"], [
    ("Chrome, Edge (computer and Android)", "Yes", "Yes"),
    ("Safari (Mac, iPhone)", "Yes", "Yes"),
    ("Firefox", "No (mic hidden)", "Yes"),
], [6.0, (W - 6.0) / 2, (W - 6.0) / 2], size=8.5)
d.para("Voices are the device's own and vary between devices.", color=GREY, size=8.5)

d.h1("8. Next Steps")
d.steps([
    "**Browser support:** add a **Groq Whisper fallback** so customers on browsers without speech recognition "
    "(Firefox) can also speak to Opti. It reuses the Groq transcriber already built for Slack.",
    "**Spanish taken as English:** on a phone, Spanish speech was turned into English text, because the mic listens in "
    "one language taken from the site's EN/ES switch. Solution: **(A)** an EN · ES switcher on the mic, or "
    "**(B)** automatic language detection (Groq Whisper detects English or Spanish by itself).",
    "**Auto-read:** an option to read Opti's answers aloud automatically, for customers who prefer listening.",
])

d.save(out)
