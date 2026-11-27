"""Evidence report: why OptiLoan Agent uses Groq Whisper instead of Slack's own clip transcript.

Usage:  python docs/build/optima_voice_evidence_doc.py <docs_dir> <output.docx>
Images: <docs_dir>/build/diagrams/voice_evidence/*.png (optima_voice_evidence_diagrams.py),
        <docs_dir>/build/diagrams/voice_notes/voice_flow_groq.png, <docs_dir>/screenshots/slack_voice_*.png
Data:   optima_voice_evidence_data.py (real Slack timestamps and a Groq re-run of every clip)
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from optima_docx import OptimaDoc, WIDTH, GREY  # noqa: E402
from optima_voice_evidence_data import (BENCH, P1, P2, P2_ANS, P2_MEDIAN, TYPED_S, MED_INFO, MED_DL, MED_GROQ,  # noqa: E402
                                        when, answer_s, first_reply_s)

docs, out = sys.argv[1], sys.argv[2]
W = WIDTH
ev = os.path.join(docs, "build", "diagrams", "voice_evidence")
d = OptimaDoc("Optima Digital Loan Origination · Voice: Groq Whisper vs Slack Transcript · Evidence Report · v1.0")
d.title("OPTIMA DIGITAL LOAN ORIGINATION", "Groq Whisper vs Slack Transcript · Evidence Report",
        "Version 1.0 · 6 November 2026 · Owner: Mahesh Cheegiti (Ksquare) · Org: optimapartnerorg · Slack: Optima LOS · "
        "Companion to the OptiLoan Agent Voice Notes BRD v1.1")

p1_ans = [answer_s(c) for c in P1 if answer_s(c) is not None]
fast = sum(1 for a in P2_ANS if a <= 5)
slack_none = sum(1 for b in BENCH if b[3] == "none")
both = [b for b in BENCH if b[4]]
norm = lambda s: "".join(ch for ch in s.lower() if ch.isalnum() or ch == " ").split()
agree = sum(1 for b in both if norm(b[4]) == norm(b[5]))
groq_ms = [b[8] for b in BENCH]

# ------------------------------------------------------------------ 1
d.h1("1. Decision")
d.para("OptiLoan Agent turns Slack voice clips into text with **Groq Whisper** (whisper-large-v3-turbo). Slack's own clip "
       "transcript is kept only as a fallback. All figures below come from real clips sent to OptiLoan Agent in the Optima LOS "
       "Slack workspace on 4 and 5 November 2026 and a re-run of the same clips on 6 November.")
d.table(["Measure", "Slack transcript (Phase 1)", "Groq Whisper (Phase 2)"], [
    ("Clip to answer", f"**{min(p1_ans):.0f} s and {max(p1_ans):.0f} s** (the 2 clips answered)",
     f"**{P2_MEDIAN:.1f} s** median; {fast} of {len(P2)} clips under 5 s"),
    ("Clips answered correctly", f"**2 of {len(P1)}** (1 no reply, 1 “couldn't make out”)", f"**{len(P2)} of {len(P2)}**"),
    ("Speech-to-text time", "1–3 minutes, or never (no published timing)",
     f"**{MED_GROQ:.0f} ms** median ({min(groq_ms)}–{max(groq_ms)} ms, 15 clips)"),
    ("Transcript available to the bot", f"{slack_none} of {len(BENCH)} clips: still “none” 16–23 hours later", "15 of 15 clips"),
    ("Same words as the other service", "—", f"{agree} of {len(both)} clips identical to Slack's text"),
    ("Compared with a typed question", f"15 to 43 times slower than typing ({TYPED_S:.1f} s)", "Same as typing"),
    ("Cost", "Included in Slack", "US$0.04 per audio hour; free tier used for the PoC"),
], [4.2, 6.4, W - 10.6], size=8.5)
d.callout(f"With Groq, a voice question is answered as fast as a typed one ({P2_MEDIAN:.1f} s against {TYPED_S:.1f} s) and every "
          "clip is answered. With Slack's transcript, answers took 1 to 3 minutes and half the clips got none.",
          fill="E6F3D6", lead="Result: ")

# ------------------------------------------------------------------ 2
d.h1("2. Before and After, Measured")
d.image(os.path.join(ev, "evidence_latency.png"),
        "Figure 1 · Every voice clip sent to OptiLoan Agent, time from the clip to the answer (Slack message timestamps)", width=W)
d.image(os.path.join(ev, "evidence_timeline.png"), "Figure 2 · What happens to one clip, before and after", width=W)
d.para("The two Groq clips at 21–22 s were each the first clip after a long pause (after the deploy and after 7 hours idle). "
       "Groq took 0.2 s on both when re-run, so the extra time is in Salesforce's background job start-up, not in speech-to-text.",
       color=GREY, size=8.5)
d.image(os.path.join(ev, "evidence_breakdown.png"),
        "Figure 3 · Getting the text is about 0.4 s; the rest is the normal OptiLoan Agent answer path", width=W)

# ------------------------------------------------------------------ 3
d.page_break()
d.h1("3. Why Slack's Transcript Is Slow: Official Documentation and What We Saw")
d.table(["Source", "What it says", "What it means for OptiLoan Agent"], [
    ("Slack Help Center: Record audio and video clips in Slack",
     "“To include a transcript of your audio, click the Generate transcript icon.” Clips can be up to five minutes long.",
     "The transcript is made for people in the Slack app, on request. It is not promised to apps when the clip arrives."),
    ("Slack API docs: File object",
     "Lists `transcription` only as “Transcription data for audio/video files.” No status values, timing or guarantee are documented.",
     "There is no documented way to know when, or whether, the text will be there."),
    ("Our test: files.info when the clip arrives",
     "`\"transcription\": {\"status\": \"none\"}` on every clip at the moment OptiLoan Agent asks.",
     "Phase 1 had to wait and ask again every minute."),
    ("Our test: files.info on 6 November",
     f"{slack_none} of the {len(BENCH)} clips still show `\"status\": \"none\"`, 16–23 hours after they were sent.",
     "For these clips Slack never produced a transcript for the bot. Waiting longer would not have helped."),
    ("Org limit", "Salesforce allows 5 chained background jobs here, so at most 4 retries a minute apart.",
     "A clip whose text is not ready within about 4 minutes cannot be answered."),
], [4.2, 7.2, W - 11.4], size=8.5)
d.para("Raw Slack response for clip F0CF55XHHTQ (sent 5 Nov 20:00), read again on 6 Nov 12:19 IST:", size=9)
d.code('GET files.info?file=F0CF55XHHTQ\n"mimetype": "audio/mp4", "duration_ms": 4460,\n"transcription": { "status": "none" }')
d.para("Same request for a Phase 1 clip (F0CFM9J7LU8, 4 Nov 15:54) where Slack did finish, after about 3 minutes:", size=9)
d.code('"transcription": { "status": "complete", "locale": "en-US",\n  "preview": { "content": "What\'s on my plate?", "has_more": false } }')

# ------------------------------------------------------------------ 4
d.h1("4. Why Groq Whisper: Official Figures")
d.table(["Item", "Groq published value", "Measured in Optima"], [
    ("Model", "whisper-large-v3-turbo (OpenAI Whisper, multilingual)", "English clips; Spanish to test (BRD test 7)"),
    ("Speed", "216× real-time speed factor", f"{min(groq_ms)}–{max(groq_ms)} ms per clip from Salesforce, median {MED_GROQ:.0f} ms"),
    ("Accuracy", "12% word error rate (large-v3: 10.3%)", f"{agree} of {len(both)} clips identical to Slack's text"),
    ("Price", "US$0.04 per hour of audio; each request billed as at least 10 s", "About US$0.0001 per clip"),
    ("File types", "flac, mp3, mp4, mpeg, mpga, m4a, ogg, wav, webm", "Slack clips are audio/mp4, sent as they are"),
    ("File size", "25 MB (free tier), 100 MB (dev tier)", "Our clips: 21–68 KB"),
    ("Rate limit (Developer plan base)", "20 requests/min, 2,000/day, 28,800 audio s/day", "Enough for the PoC"),
], [3.6, 7.0, W - 10.6], size=8.5)

d.h2("4.1 Why Groq over the other options")
d.table(["Option", "Speed", "Cost", "Why not / why"], [
    ("Slack transcript", "1–3 min, or never", "Included", "Not documented for apps; half the clips failed (section 3). Kept as fallback."),
    ("**Groq Whisper**", f"**{MED_GROQ:.0f} ms**", "**US$0.04/hour; free tier**", "**Chosen:** fastest, simple REST call from Apex, no new licence."),
    ("OpenAI / Azure Whisper", "Seconds", "Paid account", "Same model family; a candidate for production under a company agreement."),
    ("Browser speech (Opti website)", "Live", "Free", "Works only in a web page; Slack clips are recorded files."),
], [3.6, 2.6, 3.6, W - 9.8], size=8.5)

d.h2("4.2 Cost at Optima's scale")
d.table(["Clips a day", "Billed audio (10 s minimum)", "Groq cost a month (30 days)"], [
    ("100", "17 minutes", "US$0.33"),
    ("500", "83 minutes", "US$1.67"),
    ("2,000", "5.6 hours", "US$6.67"),
], [4.0, 6.0, W - 10.0], size=8.5)
d.para("Clips under 10 seconds are billed as 10 seconds. Prices as published by Groq in November 2026.", color=GREY, size=8.5)

# ------------------------------------------------------------------ 5
d.page_break()
d.h1("5. Transcript Quality, Side by Side")
d.para(f"Every clip where Slack also has a transcript, re-run through Groq on 6 November. Words are identical in {agree} of {len(both)}; "
       "only punctuation differs.", size=9)
d.table(["Clip", "Slack transcript", "Groq Whisper"],
        [(f"{b[0]} · {b[1]:.1f} s", b[4].lstrip(", "), b[5]) for b in both], [3.6, 7.0, W - 10.6], size=8.5)
d.para("On the Phase 2 clips (no Slack text to compare), Groq made two visible mistakes: “I love the 34, 30 plus people” from background "
       "noise (5 Nov 12:53) and “obligation” for “application” (13:04). The **Heard: “…”** line on every reply lets the officer "
       "see this at once and ask again.", color=GREY, size=8.5)

# ------------------------------------------------------------------ 6
d.h1("6. Test Cases and Evidence")
d.table(["ID", "Test", "Expected", "Actual (real data)", "Status"], [
    ("EV-01", "Voice clip answered quickly (Groq)", "Under 5 s", f"{fast} of {len(P2)} clips in 3.1–4.5 s; median {P2_MEDIAN:.1f} s", "Done"),
    ("EV-02", "Same with Slack transcript (Phase 1)", "Baseline", f"{min(p1_ans):.0f} s and {max(p1_ans):.0f} s; 2 of {len(P1)} answered", "Done"),
    ("EV-03", "Groq speech-to-text time, 15 clips", "Under 1 s", f"{min(groq_ms)}–{max(groq_ms)} ms, median {MED_GROQ:.0f} ms", "Done"),
    ("EV-04", "Groq text matches Slack text", "Same words", f"{agree} of {len(both)} identical", "Done"),
    ("EV-05", "Slack transcript available to the bot", "Text, eventually", f"{slack_none} of {len(BENCH)} still “none” after 16–23 h", "Done"),
    ("EV-06", "Every clip answered (Groq)", "100%", f"{len(P2)} of {len(P2)}", "Done"),
    ("EV-07", "Voice as fast as typing", f"About {TYPED_S:.1f} s", f"{P2_MEDIAN:.1f} s median", "Done"),
    ("EV-08", "First clip after a long pause", "Under 5 s", "21–22 s (2 clips): Salesforce job start-up, Groq 0.2 s", "Watch"),
    ("EV-09", "Apex unit tests (Groq, fallback, Slack events)", "All pass",
     "26 of 26 pass in optimapartnerorg, 6 Nov (incl. waitsForSlackWhenGroqFails)", "Done"),
    ("EV-10", "Groq key blank: falls back to Slack", "Wait message, then answer", "Unit test passes; live check is BRD test 9", "Planned"),
], [1.3, 4.3, 2.6, W - 10.3, 2.1], size=8.5, status_col=4)

# ------------------------------------------------------------------ 7
d.h1("7. Screenshots")
d.image(os.path.join(docs, "screenshots", "slack_voice_note_answer.png"),
        "Figure 4 · Before (Phase 1, 4 Nov): clip at 3:54 PM, answer at 3:57 PM, 188 seconds later", width=12.5)
d.image(os.path.join(docs, "screenshots", "slack_voice_groq_summary.png"),
        "Figure 5 · After (Phase 2, 5 Nov): clip and answer in the same minute (1:05 PM), about 4 seconds each", width=13)
d.image(os.path.join(docs, "build", "diagrams", "voice_notes", "voice_flow_groq.png"),
        "Figure 6 · Phase 2 flow: Groq first, Slack's transcript as fallback", width=9)

# ------------------------------------------------------------------ A
d.page_break()
d.h1("Appendix A · Raw Data")
d.h3("A.1 Clip to answer (Slack timestamps, IST)")
rows = []
for c in P1 + P2:
    a, f = answer_s(c), first_reply_s(c)
    rows.append((when(c[1]), "Slack" if c[0] == "P1" else "Groq", f"{c[2]:.1f} s",
                 "—" if f is None else f"{f:.1f} s", "—" if a is None else f"**{a:.1f} s**", c[5]))
rows.append((when(1793783509.772689), "Typed", "—", f"{TYPED_S:.1f} s", f"**{TYPED_S:.1f} s**", "Typed “can you give pending applications”"))
d.table(["Clip sent", "Service", "Length", "First reply", "Answer", "Outcome"], rows, [2.4, 1.4, 1.4, 1.8, 1.8, W - 8.8], size=8)
d.h3("A.2 Groq re-run, 6 Nov 2026 12:19 IST (Apex timings, milliseconds)")
d.table(["Slack file", "Length", "Size", "Slack status", "files.info", "Download", "Groq"],
        [(b[0], f"{b[1]:.1f} s", f"{b[2] / 1024:.0f} KB", b[3], b[6], b[7], f"**{b[8]}**") for b in BENCH],
        [3.2, 1.8, 1.8, 2.6, 2.6, 2.6, W - 14.6], size=8)
d.para("How the data was collected: Slack `conversations.history` for the OptiLoan Agent DM gives each clip's and reply's timestamp; "
       "`files.info` gives Slack's transcript status; the Groq re-run downloads each clip with the Slack_Files credential and sends it "
       "to whisper-large-v3-turbo exactly as OptimaVoiceTranscriber does. All calls were read-only and ran in optimapartnerorg.",
       color=GREY, size=8.5)

d.h1("Appendix B · Sources")
d.table(["Source", "Link"], [
    ("Slack Help Center: Record audio and video clips in Slack", "https://slack.com/help/articles/4406235165587"),
    ("Slack API: File object", "https://docs.slack.dev/reference/objects/file-object"),
    ("Groq: Speech to Text (models, speed, price, limits)", "https://console.groq.com/docs/speech-to-text"),
    ("Groq: whisper-large-v3-turbo model card", "https://console.groq.com/docs/model/whisper-large-v3-turbo"),
    ("Groq: Rate limits", "https://console.groq.com/docs/rate-limits"),
    ("Groq: Pricing", "https://groq.com/pricing"),
    ("OptiLoan Agent Voice Notes BRD v1.1", "docs/Optima_OptiLoan_Agent_Voice_Notes_BRD.docx"),
], [7.0, W - 7.0], size=8.5)
d.para("Pages read on 6 November 2026; published values can change.", color=GREY, size=8.5)

d.save(out)
