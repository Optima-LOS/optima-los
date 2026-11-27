"""Swimlane flowcharts for the Optima Loan Application Journey BRD.

Draws each flow as SVG and screenshots it with headless Edge (no Python imaging libraries needed).
Usage:  python docs/build/optima_flow_diagrams.py <output_dir>

Node text: lines separated by "|"; a line starting with "~" is a small status note.
"""
import html
import os
import subprocess
import sys
import tempfile

EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"

LANES = {  # key: (title, header colour, lane tint)
    "A": ("Applicant", "#1565C0", "#EEF5FC"),
    "S": ("Optima (automatic)", "#5A587A", "#F5F4F9"),
    "O": ("Loan Officer", "#4A7D0F", "#F1F7EA"),
    "M": ("Loan Manager", "#B7791F", "#FFF8EC"),
    "K": ("Slack", "#7B3F98", "#F6EEF9"),
}
LW, PAD, HEAD, RH = 210, 14, 40, 96
NODE_W, DIA_W, DIA_H = 188, 150, 76
INK, NOTE, NOTIFY = "#2B2950", "#2E6B0A", "#7B3F98"


class Flow:
    def __init__(self, lanes, rows):
        self.lanes, self.rows = lanes, rows
        self.nodes, self.edges = {}, []

    def node(self, nid, lane, row, text, kind="step"):
        self.nodes[nid] = dict(lane=lane, row=row, text=text.split("|"), kind=kind)

    def edge(self, a, b, label="", route="auto", notify=False, out=None, into=None, off=0):
        self.edges.append(dict(a=a, b=b, label=label, route=route, notify=notify, out=out, into=into, off=off))

    # ---------- geometry
    def _box(self, n):
        cx = PAD + self.lanes.index(n["lane"]) * LW + LW / 2
        cy = HEAD + 10 + n["row"] * RH + RH / 2
        if n["kind"] == "decision":
            return cx, cy, DIA_W, DIA_H
        return cx, cy, NODE_W, 24 + 15.5 * len(n["text"])

    def _port(self, nid, side):
        cx, cy, w, h = self._box(self.nodes[nid])
        return {"top": (cx, cy - h / 2), "bottom": (cx, cy + h / 2),
                "left": (cx - w / 2, cy), "right": (cx + w / 2, cy)}[side]

    def _route(self, e):
        A, B = self.nodes[e["a"]], self.nodes[e["b"]]
        ax, ay, _, _ = self._box(A)
        bx, by, _, _ = self._box(B)
        r = e["route"]
        horiz = "right" if bx > ax else "left"
        back = "left" if horiz == "right" else "right"
        if r == "auto":
            r = "v" if abs(ax - bx) < 1 else ("h" if A["row"] == B["row"] else "hv")
        if r == "v":
            return [self._port(e["a"], e["out"] or "bottom"), self._port(e["b"], e["into"] or "top")]
        if r == "h":
            return [self._port(e["a"], e["out"] or horiz), self._port(e["b"], e["into"] or back)]
        if r == "hv":  # across from the side, then down/up into the target
            p = self._port(e["a"], e["out"] or horiz)
            q = self._port(e["b"], e["into"] or ("top" if by > ay else "bottom"))
            return [p, (q[0], p[1]), q]
        if r == "vh":  # down/up from the source, then across into the target's side
            p = self._port(e["a"], e["out"] or ("bottom" if by > ay else "top"))
            q = self._port(e["b"], e["into"] or back)
            return [p, (p[0], q[1]), q]
        if r == "vhv":  # down, across at mid-height, down into the target's top
            p, q = self._port(e["a"], "bottom"), self._port(e["b"], "top")
            my = (p[1] + q[1]) / 2
            return [p, (p[0], my), (q[0], my), q]
        if r == "loop":  # out of a side, along a channel offset from the lane edge, back in the same side
            side = e["out"] or "right"
            p, q = self._port(e["a"], side), self._port(e["b"], e["into"] or side)
            x = (max(p[0], q[0]) if side == "right" else min(p[0], q[0])) + e["off"]
            return [p, (x, p[1]), (x, q[1]), q]
        raise ValueError(r)

    # ---------- drawing
    def svg(self):
        width = PAD * 2 + LW * len(self.lanes)
        height = HEAD + 10 + self.rows * RH + 12
        o = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}" '
             f'font-family="Segoe UI, Calibri, Arial" >',
             '<defs>'
             f'<marker id="ar" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" fill="{INK}"/></marker>'
             f'<marker id="an" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" fill="{NOTIFY}"/></marker>'
             '<filter id="sh" x="-10%" y="-10%" width="120%" height="130%"><feDropShadow dx="0" dy="1.2" stdDeviation="1.4" flood-color="#000" flood-opacity="0.13"/></filter>'
             '</defs>',
             f'<rect width="{width}" height="{height}" fill="#FFFFFF"/>']
        for i, k in enumerate(self.lanes):
            title, head, tint = LANES[k]
            x = PAD + i * LW
            o.append(f'<rect x="{x + 3}" y="{HEAD + 4}" width="{LW - 6}" height="{height - HEAD - 10}" rx="10" fill="{tint}"/>')
            o.append(f'<rect x="{x + 3}" y="6" width="{LW - 6}" height="{HEAD - 8}" rx="8" fill="{head}"/>')
            o.append(f'<text x="{x + LW / 2}" y="{6 + (HEAD - 8) / 2 + 5}" text-anchor="middle" font-size="14" '
                     f'font-weight="700" fill="#FFFFFF">{html.escape(title)}</text>')
        for e in self.edges:
            pts = self._route(e)
            colour, mark = (NOTIFY, "an") if e["notify"] else (INK, "ar")
            dash = ' stroke-dasharray="6 4"' if e["notify"] else ""
            d = " ".join(f"{'M' if i == 0 else 'L'}{x:.1f},{y:.1f}" for i, (x, y) in enumerate(pts))
            o.append(f'<path d="{d}" fill="none" stroke="{colour}" stroke-width="1.7"{dash} '
                     f'stroke-linejoin="round" marker-end="url(#{mark})"/>')
            if e["label"]:
                (x1, y1), (x2, y2) = pts[0], pts[1]
                lx, ly = (x1 + x2) / 2, (y1 + y2) / 2
                if abs(y1 - y2) < 1:          # horizontal first segment: label above it
                    ly -= 9
                else:                          # vertical first segment: label beside it
                    lx += 9
                anchor = "middle" if abs(y1 - y2) < 1 else "start"
                lines = e["label"].split("|")
                tw = max(len(s) for s in lines) * 6.6 + 10
                bx = lx - tw / 2 if anchor == "middle" else lx - 3
                by = ly - 12 - (len(lines) - 1) * 13
                o.append(f'<rect x="{bx:.1f}" y="{by:.1f}" width="{tw:.1f}" height="{len(lines) * 13 + 5}" rx="4" '
                         f'fill="#FFFFFF" stroke="{colour}" stroke-width="0.8"/>')
                for j, s in enumerate(lines):
                    o.append(f'<text x="{lx if anchor == "middle" else lx + 2:.1f}" y="{by + 12 + j * 13:.1f}" '
                             f'text-anchor="{anchor}" font-size="11.5" font-weight="600" fill="{colour}">{html.escape(s)}</text>')
        for nid, n in self.nodes.items():
            o.extend(self._draw_node(n))
        o.append("</svg>")
        return "\n".join(o), width, height

    def _draw_node(self, n):
        cx, cy, w, h = self._box(n)
        _, head, _ = LANES[n["lane"]]
        kind, o = n["kind"], []
        fill, stroke, rx = "#FFFFFF", head, 9
        if kind == "start":
            fill, rx = "#FFFFFF", h / 2
        elif kind == "good":
            fill, stroke, rx = "#DCEFC6", "#4A7D0F", h / 2
        elif kind == "bad":
            fill, stroke, rx = "#FBE4E4", "#C62828", h / 2
        elif kind == "link":
            fill = "#FFFFFF"
        if kind == "decision":
            pts = f"{cx},{cy - h / 2} {cx + w / 2},{cy} {cx},{cy + h / 2} {cx - w / 2},{cy}"
            o.append(f'<polygon points="{pts}" fill="#FFFDF2" stroke="{head}" stroke-width="2" filter="url(#sh)"/>')
        else:
            dash = ' stroke-dasharray="5 3"' if kind == "link" else ""
            o.append(f'<rect x="{cx - w / 2}" y="{cy - h / 2}" width="{w}" height="{h}" rx="{rx}" fill="{fill}" '
                     f'stroke="{stroke}" stroke-width="{2.2 if kind in ("start", "good", "bad") else 1.6}"{dash} filter="url(#sh)"/>')
        lines = n["text"]
        sizes = [11 if s.startswith("~") else 12.8 for s in lines]
        total = sum(s + 3 for s in sizes) - 3
        y = cy - total / 2
        for s, sz in zip(lines, sizes):
            y += sz
            note = s.startswith("~")
            colour = NOTE if note else ("#8A1F1F" if kind == "bad" else INK)
            weight = "600" if (note or kind in ("decision", "start", "good", "bad")) else "500"
            style = ' font-style="italic"' if note and kind != "good" else ""
            o.append(f'<text x="{cx}" y="{y:.1f}" text-anchor="middle" font-size="{sz}" font-weight="{weight}" '
                     f'fill="{colour}"{style}>{html.escape(s.lstrip("~"))}</text>')
            y += 3
        return o


# ======================================================================= flows
def overview():
    f = Flow(["A", "S", "O", "M", "K"], 11)
    f.node("a0", "A", 0, "Applies on the|Optima portal|~micro-entrepreneur", "start")
    f.node("s1", "S", 1, "Creates Lead and Application|Emails a link to the form|~Status: Registered")
    f.node("a2", "A", 2, "Fills details, uploads KYC,|gives consent and submits")
    f.node("s3", "S", 3, "Converts Lead, creates|Opportunity, sends to queue|~Submitted · Application Submitted")
    f.node("k3", "K", 3, "New application posted|~officers can 'Assign to me'")
    f.node("o4", "O", 4, "Accepts the application|~Under Review")
    f.node("o5", "O", 5, "Documents|Verification?", "decision")
    f.node("a5", "A", 5, "Corrects details and|resubmits the application")
    f.node("o6", "O", 6, "Credit risk|level?", "decision")
    f.node("s6", "S", 6, "Application Rejected|~Opportunity: Closed Lost", "bad")
    f.node("o7", "O", 7, "Approve for Manager Review|~Manager Approval ·|~Awaiting Approval")
    f.node("k7", "K", 7, "Waiting for manager")
    f.node("m8", "M", 8, "Assigns to self, opens|Manager Decision and|approves with comments")
    f.node("s9", "S", 9, "Loan Approved|~Opportunity: Closed Won", "good")
    f.node("k9", "K", 9, "Loan approved")
    f.node("a10", "A", 10, "Receives approval email|with Sanction Letter", "good")
    f.edge("a0", "s1"); f.edge("s1", "a2"); f.edge("a2", "s3")
    f.edge("s3", "k3", notify=True, route="h")
    f.edge("s3", "o4", route="vhv")
    f.edge("k3", "o4", label="Assign to me", route="vh")
    f.edge("o4", "o5")
    f.edge("o5", "a5", label="No – more info|requested", route="h")
    f.edge("a5", "o4", label="Resubmitted", route="vh", out="top", into="left")
    f.edge("o5", "o6", label="Yes")
    f.edge("o6", "s6", label="High", route="h")
    f.edge("o6", "o7", label="Low / Medium")
    f.edge("o7", "k7", notify=True, route="h")
    f.edge("o7", "m8", route="vh")
    f.edge("m8", "s9", route="vhv")
    f.edge("s9", "k9", notify=True, route="h")
    f.edge("s9", "a10", route="hv")
    return f


def apply_submit():
    f = Flow(["A", "S"], 9)
    f.node("a0", "A", 0, "Applies on the|Optima portal|~as a micro-entrepreneur", "start")
    f.node("s1", "S", 1, "Creates a Lead and|an Application|~Application: Registered")
    f.node("s2", "S", 2, "Emails the applicant|a link to the form")
    f.node("a3", "A", 3, "Opens the form|~now, or later from the email link")
    f.node("a4", "A", 4, "Fills all the details|on the first tab")
    f.node("a5", "A", 5, "Uploads the|KYC documents")
    f.node("a6", "A", 6, "Gives consent and clicks|Submit Application")
    f.node("s7", "S", 7, "Converts the Lead and|creates an Opportunity|~Application: Submitted|~Opportunity: Application Submitted")
    f.node("s8", "S", 8, "Sends the application to|the Loan Review Queue", "good")
    f.edge("a0", "s1"); f.edge("s1", "s2"); f.edge("s2", "a3")
    f.edge("a3", "a4"); f.edge("a4", "a5"); f.edge("a5", "a6"); f.edge("a6", "s7"); f.edge("s7", "s8")
    return f


def assignment():
    f = Flow(["S", "O", "K"], 5)
    f.node("s0", "S", 0, "Application waiting in|the Loan Review Queue", "start")
    f.node("s1", "S", 1, "Offers it to a loan|officer who is online")
    f.node("k1", "K", 1, "Posted in the Loan Review|channel with 'Assign to me'")
    f.node("o2", "O", 2, "Accepted within|2 minutes?", "decision")
    f.node("o3", "O", 3, "Officer now owns|the application")
    f.node("s4", "S", 4, "Application and Opportunity|~both move to Under Review", "good")
    f.edge("s0", "s1")
    f.edge("s0", "k1", notify=True, route="hv")
    f.edge("s1", "o2", route="hv")
    f.edge("o2", "s1", label="No – offer to|next officer", route="hv")
    f.edge("o2", "o3", label="Yes")
    f.edge("k1", "o3", label="Officer clicks|Assign to me", route="vh")
    f.edge("o3", "s4", route="hv")
    return f


def officer_review():
    f = Flow(["S", "O", "K"], 7)
    f.node("o0", "O", 0, "Application is|Under Review", "start")
    f.node("o1", "O", 1, "Clicks Verify Documents and|checks every document")
    f.node("o2", "O", 2, "Documents|Verification?", "decision")
    f.node("s2", "S", 2, "Request more information|~see flow 4A", "link")
    f.node("o3", "O", 3, "Checks the party credit|profile (credit report)|~against the BRE rules")
    f.node("o4", "O", 4, "Risk level?", "decision")
    f.node("s4", "S", 4, "Reject Application|~Rejected · Closed Lost", "bad")
    f.node("o5", "O", 5, "Clicks Approve for|Manager Review")
    f.node("s6", "S", 6, "Moves to Manager Approval|~Opportunity: Awaiting Approval", "good")
    f.node("k6", "K", 6, "Channel notified:|waiting for manager")
    f.edge("o0", "o1"); f.edge("o1", "o2")
    f.edge("o2", "s2", label="No", route="h")
    f.edge("o2", "o3", label="Yes")
    f.edge("o3", "o4")
    f.edge("o4", "s4", label="High", route="h")
    f.edge("o4", "o5", label="Low / Medium")
    f.edge("o5", "s6", route="hv")
    f.edge("o5", "k6", notify=True, route="hv")
    return f


def more_info():
    f = Flow(["A", "S", "O", "K"], 7)
    f.node("o0", "O", 0, "A document or detail is|missing or incorrect", "start")
    f.node("o1", "O", 1, "Clicks Reject|~reasons filled in from the|~unticked checklist items")
    f.node("o2", "O", 2, "Adds any extra reasons, clicks|Request More Information")
    f.node("s3", "S", 3, "Emails the applicant|with all the reasons")
    f.node("k3", "K", 3, "Channel notified:|more information requested")
    f.node("a4", "A", 4, "Clicks Update|My Application")
    f.node("a5", "A", 5, "Makes the corrections|and resubmits")
    f.node("k5", "K", 5, "Resubmission posted, and|officer gets a DM with|the updated documents")
    f.node("o6", "O", 6, "Continues the review|~back to flow 4", "good")
    f.edge("o0", "o1"); f.edge("o1", "o2")
    f.edge("o2", "s3", route="hv")
    f.edge("o2", "k3", notify=True, route="hv")
    f.edge("s3", "a4", route="hv")
    f.edge("a4", "a5")
    f.edge("a5", "k5", notify=True, route="h")
    f.edge("k5", "o6", route="vh")
    return f


def manager():
    f = Flow(["A", "S", "M", "K"], 7)
    f.node("s0", "S", 0, "Application in|Manager Approval", "start")
    f.node("k0", "K", 0, "Channel notified:|waiting for manager")
    f.node("m1", "M", 1, "Assigns the application|to themselves")
    f.node("m2", "M", 2, "Clicks Manager Decision")
    f.node("m3", "M", 3, "Approves the loan|and adds comments")
    f.node("s4", "S", 4, "Application: Approved|~Opportunity: Closed Won", "good")
    f.node("k4", "K", 4, "Channel notified:|loan approved")
    f.node("s5", "S", 5, "Sanction Letter created and|saved in Related Files")
    f.node("a6", "A", 6, "Receives the approval email|with the Sanction Letter", "good")
    f.edge("s0", "k0", notify=True, route="h")
    f.edge("s0", "m1", route="vh")
    f.edge("m1", "m2"); f.edge("m2", "m3")
    f.edge("m3", "s4", route="hv")
    f.edge("s4", "k4", notify=True, route="h")
    f.edge("s4", "s5")
    f.edge("s5", "a6", route="hv")
    return f


FLOWS = {"overview": overview, "apply_submit": apply_submit, "assignment": assignment,
         "officer_review": officer_review, "more_info": more_info, "manager": manager}


def render(out_dir):
    out_dir = os.path.abspath(out_dir)
    os.makedirs(out_dir, exist_ok=True)
    profile = tempfile.mkdtemp(prefix="edge-")
    for name, build in FLOWS.items():
        svg, w, h = build().svg()
        page = os.path.join(profile, name + ".html")
        with open(page, "w", encoding="utf-8") as fh:
            fh.write(f'<!doctype html><html><body style="margin:0;background:#fff">{svg}</body></html>')
        png = os.path.join(out_dir, name + ".png")
        subprocess.run([EDGE, "--headless=new", "--disable-gpu", "--hide-scrollbars", f"--user-data-dir={profile}",
                        "--force-device-scale-factor=2", f"--window-size={w},{h}", f"--screenshot={png}",
                        "file:///" + os.path.abspath(page).replace("\\", "/")],
                       check=True, capture_output=True, timeout=90)
        print("drew", png, w, h)


if __name__ == "__main__":
    render(sys.argv[1])
