"""Charts for the Groq Whisper vs Slack transcript evidence report (SVG -> PNG with headless Edge, like optima_flow_diagrams.py).

Usage:  python docs/build/optima_voice_evidence_diagrams.py <output_dir>
"""
import html
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import optima_flow_diagrams as fd  # noqa: E402
from optima_voice_evidence_data import (P1, P2, TYPED_S, P2_MEDIAN, MED_INFO, MED_DL, MED_GROQ,  # noqa: E402
                                        when, answer_s, first_reply_s)

INK, MUTED, GRID, SURF = "#2B2950", "#5A587A", "#E4E2EC", "#FFFFFF"
SLACK, GROQ, BASE = "#eb6834", "#2a78d6", "#8A889E"
FONT = "font-family:Calibri,Segoe UI,Arial,sans-serif"


def t(x, y, s, size=13, fill=INK, anchor="start", weight="normal"):
    return (f'<text x="{x}" y="{y}" font-size="{size}" fill="{fill}" text-anchor="{anchor}" '
            f'font-weight="{weight}" style="{FONT}">{html.escape(s)}</text>')


def bar(x, y, w, h, fill):
    """Bar with 4px rounded data end, square at the baseline."""
    r = min(4, w / 2, h / 2)
    if w <= 0:
        return ""
    return (f'<path d="M{x},{y} H{x + w - r} Q{x + w},{y} {x + w},{y + r} V{y + h - r} '
            f'Q{x + w},{y + h} {x + w - r},{y + h} H{x} Z" fill="{fill}"/>')


class Svg:
    def __init__(self, body, w, h):
        self.body, self.w, self.h = body, w, h

    def svg(self):
        return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{self.w}" height="{self.h}">'
                f'<rect width="100%" height="100%" fill="{SURF}"/>{self.body}</svg>', self.w, self.h)


def latency_chart():
    W, LEFT, PW, ROW = 900, 250, 520, 27
    xmax = 200
    sx = lambda v: LEFT + v / xmax * PW
    out = [t(16, 26, "Time from voice clip to answer, every real clip (seconds)", 17, weight="bold"),
           f'<rect x="{LEFT}" y="40" width="12" height="12" rx="2" fill="{SLACK}"/>',
           t(LEFT + 18, 51, "Phase 1 · Slack transcript", 12.5, MUTED),
           f'<rect x="{LEFT + 190}" y="40" width="12" height="12" rx="2" fill="{GROQ}"/>',
           t(LEFT + 208, 51, "Phase 2 · Groq Whisper", 12.5, MUTED),
           f'<line x1="{LEFT + 370}" y1="46" x2="{LEFT + 392}" y2="46" stroke="{BASE}" stroke-width="2" stroke-dasharray="4 3"/>',
           t(LEFT + 398, 51, f"typed question ({TYPED_S:.1f} s)", 12.5, MUTED)]
    y = 72
    rows = [("Phase 1 · Slack transcript (4 Nov – 5 Nov)", None)] + [(None, c) for c in P1] + \
           [("Phase 2 · Groq Whisper (5 Nov)", None)] + [(None, c) for c in P2]
    top = y
    body = []
    for head, c in rows:
        if head:
            body.append(t(16, y + 18, head, 13, INK, weight="bold"))
            y += ROW
            continue
        a = answer_s(c)
        body.append(t(28, y + 17, f"{when(c[1])} · {c[2]:.1f} s clip", 12.5, MUTED))
        col = SLACK if c[0] == "P1" else GROQ
        if a is None:
            first = first_reply_s(c)
            label = "no reply" if first is None else f"no answer (“couldn't make out” at {first:.1f} s)"
            body.append(t(sx(TYPED_S) + 8, y + 17, label, 12.5, "#C62828", weight="bold"))
        else:
            body.append(bar(LEFT, y + 5, max(sx(a) - LEFT, 2), ROW - 10, col))
            body.append(t(sx(a) + 6, y + 17, f"{a:.1f} s", 12.5, INK, weight="bold"))
        y += ROW
    grid = []
    for v in (0, 50, 100, 150, 200):
        grid.append(f'<line x1="{sx(v)}" y1="{top}" x2="{sx(v)}" y2="{y}" stroke="{GRID}" stroke-width="1"/>')
        grid.append(t(sx(v), y + 16, f"{v} s", 11.5, MUTED, "middle"))
    grid.append(f'<line x1="{sx(TYPED_S)}" y1="{top}" x2="{sx(TYPED_S)}" y2="{y}" stroke="{BASE}" stroke-width="2" stroke-dasharray="4 3"/>')
    return Svg("".join(out + grid + body), W, y + 30)


def breakdown_chart():
    W, LEFT, PW = 900, 16, 868
    total = P2_MEDIAN * 1000
    parts = [("Slack files.info", MED_INFO, "#7B3F98"), ("Clip download", MED_DL, "#1baf7a"),
             ("Groq Whisper", MED_GROQ, GROQ), ("Salesforce job, AI intent, Slack reply", total - MED_INFO - MED_DL - MED_GROQ, "#C9C7D6")]
    out = [t(16, 26, f"Where the {P2_MEDIAN:.1f} seconds go (median Phase 2 clip, milliseconds)", 17, weight="bold")]
    x = LEFT
    for i, (name, ms, col) in enumerate(parts):
        w = ms / total * PW
        out.append(f'<rect x="{x}" y="44" width="{max(w - 2, 1)}" height="34" fill="{col}" rx="{2 if i < 3 else 4}"/>')
        x += w
    # legend row below the bar
    x = LEFT
    for i, (name, ms, col) in enumerate(parts):
        label = f"{name}: {ms:,.0f} ms"
        out.append(f'<rect x="{x}" y="100" width="12" height="12" rx="2" fill="{col}"/>')
        out.append(t(x + 18, 111, label, 12.5, INK, weight="bold" if i == 2 else "normal"))
        x += 18 + len(label) * 6.6 + 26
    speech = MED_INFO + MED_DL + MED_GROQ
    out.append(t(16, 150, f"Getting the text (files.info + download + Groq) takes {speech / 1000:.1f} s of the {P2_MEDIAN:.1f} s. "
                          f"The rest is the same as for a typed question.", 13, MUTED))
    return Svg("".join(out), W, 166)


def timeline():
    W = 900
    out = [t(16, 26, "One voice clip, before and after (times from real clips)", 17, weight="bold")]

    def track(y, title, col, steps, note):
        o = [t(16, y, title, 14, col, weight="bold"), t(16, y + 18, note, 12, MUTED)]
        n = len(steps)
        bw, gap, x0 = 158, 20, 16
        for i, (when_s, text) in enumerate(steps):
            x = x0 + i * (bw + gap)
            o.append(f'<rect x="{x}" y="{y + 30}" width="{bw}" height="62" rx="8" fill="#FFFFFF" stroke="{col}" stroke-width="1.5"/>')
            o.append(t(x + bw / 2, y + 50, when_s, 14, col, "middle", "bold"))
            for j, line in enumerate(text.split("|")):
                o.append(t(x + bw / 2, y + 68 + j * 15, line, 12, INK, "middle"))
            if i < n - 1:
                ax = x + bw
                o.append(f'<path d="M{ax + 3},{y + 61} H{ax + gap - 4}" stroke="{MUTED}" stroke-width="1.5"/>'
                         f'<path d="M{ax + gap - 4},{y + 57} L{ax + gap},{y + 61} L{ax + gap - 4},{y + 65} Z" fill="{MUTED}"/>')
        return "".join(o)

    out.append(track(60, "Phase 1 · Slack transcript", SLACK, [
        ("0 s", "Officer sends|a voice clip"), ("2.4 s", "Asks Slack: status|“none”, sends wait msg"),
        ("+60 s", "Asks again|(up to 4 times)"), ("65 – 188 s", "Text finally there,|answer posted"),
        ("or never", "1 of 4 clips: no reply|1 of 4: wrong reply")],
        "Slack only shares its transcript with apps later; the org allows 5 chained jobs, so 4 retries at most."))
    out.append(track(200, "Phase 2 · Groq Whisper", GROQ, [
        ("0 s", "Officer sends|a voice clip"), (f"+{MED_INFO / 1000:.2f} s", "files.info: Slack text|“none” as usual"),
        (f"+{MED_DL / 1000:.2f} s", "Clip downloaded|(~40 KB)"), (f"+{MED_GROQ / 1000:.2f} s", "Groq Whisper|returns the text"),
        (f"≈ {P2_MEDIAN:.1f} s", "Answer posted with|Heard: “…” line")],
        "No wait message and no retries; Slack's transcript is used only if Groq fails."))
    return Svg("".join(out), W, 310)


fd.FLOWS = {"evidence_latency": latency_chart, "evidence_breakdown": breakdown_chart, "evidence_timeline": timeline}

if __name__ == "__main__":
    fd.render(sys.argv[1])
