"""Measured data for the Groq Whisper vs Slack transcript evidence report (all real, from optimapartnerorg / Optima LOS Slack).

CLIPS: Slack message timestamps from conversations.history of the OptiLoan Agent DM (D0CA4SZE7HT), read 6 Nov 2026.
BENCH: fresh re-run on 6 Nov 2026 12:19 IST of every clip through files.info -> download (Slack_Files) -> Groq
       whisper-large-v3-turbo, timed in Apex with System.currentTimeMillis().
"""
import datetime

IST = datetime.timezone(datetime.timedelta(hours=5, minutes=30))

# (phase, clip ts, clip length s, first bot reply ts or None, answer ts or None, outcome)
CLIPS = [
    ("P1", 1793786678.193449, 2.36, 1793786679.775909, None, "Wrong reply: “Couldn't make out” (Slack text not ready)"),
    ("P1", 1793787060.556359, 3.26, None, None, "No reply (retries hit the 5 chained-job limit)"),
    ("P1", 1793787865.939829, 2.54, None, 1793788053.612009, "Answered “What's on my plate?”"),
    ("P1", 1793862508.067289, 2.42, 1793862510.427759, 1793862572.966519, "Wait message, then answered"),
    ("P2", 1793863406.930599, 3.32, None, 1793863429.231419, "Answered (first clip after deploy)"),
    ("P2", 1793863931.964909, 7.40, None, 1793863935.087789, "Answered"),
    ("P2", 1793864090.551499, 3.92, None, 1793864094.648539, "Answered"),
    ("P2", 1793864110.578739, 5.30, None, 1793864114.586479, "Answered: AF-00000006 status"),
    ("P2", 1793864134.792139, 5.96, None, 1793864138.943969, "Answered: AF-00000006 summary"),
    ("P2", 1793888838.950749, 6.44, None, 1793888860.048729, "Answered (first clip after 7 h idle)"),
    ("P2", 1793888898.616739, 4.52, None, 1793888903.136679, "Answered: summary"),
    ("P2", 1793888986.908679, 4.52, None, 1793888990.107829, "Answered: documents complete?"),
    ("P2", 1793889053.315759, 4.46, None, 1793889056.404129, "Answered: awaiting review"),
]
TYPED = (1793783509.772689, 1793783514.172069)  # typed "can you give pending applications"

# file id, length s, size bytes, Slack status (6 Nov), Slack text, Groq text, files.info ms, download ms, Groq ms
BENCH = [
    ("F0CEU63KRH7", 5.00, 46350, "complete", ", hey, can you give me pending applications?", "Hey, can you give me pending applications?", 94, 165, 217),
    ("F0CEQJVN2VC", 2.24, 21087, "complete", "Pending applications?", "Pending applications?", 59, 137, 162),
    ("F0CFM4RQL48", 2.36, 22180, "complete", "What's on my plate?", "What's on my plate?", 67, 125, 204),
    ("F0CFM6BS9C0", 3.26, 30351, "complete", "What's on my plate?", "What's on my plate?", 66, 141, 171),
    ("F0CFM9J7LU8", 2.54, 23823, "complete", "What's on my plate?", "What's on my plate?", 64, 152, 200),
    ("F0CEN146K2B", 2.42, 22914, "complete", "Hey hello. Hi there.", "Hey hello, hi there", 64, 150, 142),
    ("F0CEN48CM8X", 3.32, 30971, "none", None, "Um, hey, what's on my plate? I love the 34, 30 plus people.", 69, 146, 161),
    ("F0CF1JA0U5C", 7.40, 68139, "none", None, "hey can you give me the status of application number AF00012", 60, 165, 282),
    ("F0CF1JVJNHL", 3.92, 36586, "none", None, "Can you give the status of obligation number 006?", 57, 156, 188),
    ("F0CF1JXGZQW", 5.30, 49180, "none", None, "Can you give the status of application number AF0006?", 55, 170, 160),
    ("F0CEXB6DY11", 5.96, 55041, "none", None, "Can you give the full summary of application number AF0006?", 60, 155, 154),
    ("F0CG1ELQTPA", 6.44, 59083, "none", None, "Hey, can you give full summary of application number AF0006?", 63, 148, 227),
    ("F0CF1QN0GNR", 4.52, 41874, "none", None, "Hey, can you give full summary of application number AF006?", 68, 137, 259),
    ("F0CF91B9H5X", 4.52, 41729, "none", None, "Is the documentation is complete for AF006?", 133, 145, 201),
    ("F0CF55XHHTQ", 4.46, 41516, "none", None, "Show me the applications which are awaiting for review.", 63, 141, 170),
]


def when(ts):
    return datetime.datetime.fromtimestamp(ts, IST).strftime("%d %b %H:%M")


def median(xs):
    xs = sorted(xs)
    n = len(xs)
    return xs[n // 2] if n % 2 else (xs[n // 2 - 1] + xs[n // 2]) / 2


def answer_s(c):
    return None if c[4] is None else c[4] - c[1]


def first_reply_s(c):
    t = c[3] or c[4]
    return None if t is None else t - c[1]


TYPED_S = TYPED[1] - TYPED[0]
P1 = [c for c in CLIPS if c[0] == "P1"]
P2 = [c for c in CLIPS if c[0] == "P2"]
P2_ANS = [answer_s(c) for c in P2]
P2_MEDIAN = median(P2_ANS)
MED_INFO = median([b[6] for b in BENCH])
MED_DL = median([b[7] for b in BENCH])
MED_GROQ = median([b[8] for b in BENCH])
