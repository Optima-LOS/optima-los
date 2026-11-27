"""Diagrams for the Optima Digital Lending Gap Analysis document.

Draws each diagram as SVG and screenshots it with headless Edge (same approach as optima_data_model_diagrams.py).
Usage:  python docs/build/optima_lending_gap_diagrams.py <output_dir>
"""
import html
import os
import subprocess
import sys
import tempfile

EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
INK, MUTED, LINE, NAVY = "#2B2950", "#6B6F80", "#8A8FA8", "#0A0045"
COL = {  # kind: (header / border colour, body tint, tag)
    "std": ("#1565C0", "#F2F7FD", "In use"),
    "add": ("#4A7D0F", "#F3F8EC", "To add"),
    "custom": ("#B7791F", "#FFF9EF", "Custom"),
    "mock": ("#5A587A", "#F5F4F9", "Mocked"),
    "chan": ("#1565C0", "#F2F7FD", ""),
    "logic": ("#5A587A", "#F5F4F9", ""),
    "slack": ("#7B3F98", "#F6EEF9", ""),
    "later": ("#7B3F98", "#FFFFFF", "Later"),
    "stop": ("#C62828", "#FBE4E4", ""),
}
W = 1100


def esc(s):
    return html.escape(s)


class Svg:
    def __init__(self, height):
        self.h, self.o = height, []

    def add(self, s):
        self.o.append(s)

    def text(self, x, y, s, size=12, weight=400, fill=INK, anchor="start", italic=False):
        st = ' font-style="italic"' if italic else ""
        self.add(f'<text x="{x}" y="{y}" font-size="{size}" font-weight="{weight}" fill="{fill}" '
                 f'text-anchor="{anchor}"{st}>{esc(s)}</text>')

    def band(self, x, y, w, h, label, accent=None):
        stroke = accent or "#D9D8E6"
        sw = 2 if accent else 1
        fill = "#F6FAF0" if accent else "#F8F8FC"
        self.add(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="12" fill="{fill}" stroke="{stroke}" stroke-width="{sw}"/>')
        self.text(x + 14, y + 22, label, 13.5, 700, NAVY)

    def card(self, x, y, w, h, title, lines=(), kind="std", tag=None, dashed=False):
        head, tint, default_tag = COL[kind]
        tag = default_tag if tag is None else tag
        dash = ' stroke-dasharray="6 4"' if dashed else ""
        self.add(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="9" fill="{tint}" stroke="{head}" '
                 f'stroke-width="1.6"{dash} filter="url(#sh)"/>')
        if dashed:
            self.text(x + 12, y + 21, title, 13, 700, head)
        else:
            self.add(f'<path d="M{x},{y + 9} a9,9 0 0 1 9,-9 h{w - 18} a9,9 0 0 1 9,9 v21 h-{w} z" fill="{head}"/>')
            self.text(x + 12, y + 20, title, 13, 700, "#FFFFFF")
            if tag:
                self.text(x + w - 10, y + 19, tag, 10.5, 400, "#FFFFFF", "end")
        for i, s in enumerate(lines):
            self.text(x + 12, y + 48 + 17 * i, s, 12, 400, INK)

    def arrow(self, pts, label="", colour=LINE, dashed=False, side="right"):
        d = " ".join(f"{'M' if i == 0 else 'L'}{x},{y}" for i, (x, y) in enumerate(pts))
        dash = ' stroke-dasharray="6 4"' if dashed else ""
        self.add(f'<path d="{d}" fill="none" stroke="{colour}" stroke-width="1.7"{dash} stroke-linejoin="round" '
                 f'marker-end="url(#ar)"/>')
        if label:
            (x1, y1), (x2, y2) = pts[0], pts[1]
            if side == "right":
                self.text(x1 + 10, (y1 + y2) / 2 + 4, label, 11.5, 600, MUTED)
            else:
                self.text((x1 + x2) / 2, y1 - 7, label, 11.5, 600, MUTED, "middle")

    def line(self, x1, y1, x2, y2, dashed=False):
        dash = ' stroke-dasharray="4 4"' if dashed else ""
        self.add(f'<path d="M{x1},{y1} L{x2},{y2}" stroke="{LINE}" stroke-width="1.4"{dash}/>')

    def chip(self, x, cy, label, kind):
        head, tint, _ = COL[kind]
        w = len(label) * 6.9 + 20
        self.add(f'<rect x="{x}" y="{cy - 13}" width="{w:.0f}" height="26" rx="13" fill="{tint}" stroke="{head}" stroke-width="1.4"/>')
        self.text(x + w / 2, cy + 4, label, 12, 600, head, "middle")
        return x + w + 8

    def svg(self):
        head = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{self.h}" viewBox="0 0 {W} {self.h}" '
                f'font-family="Segoe UI, Calibri, Arial">'
                '<defs>'
                f'<marker id="ar" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse">'
                f'<path d="M0,0 L10,5 L0,10 z" fill="{LINE}"/></marker>'
                '<filter id="sh" x="-10%" y="-10%" width="120%" height="130%"><feDropShadow dx="0" dy="1.2" stdDeviation="1.4" '
                'flood-color="#000" flood-opacity="0.12"/></filter>'
                f'</defs><rect width="{W}" height="{self.h}" fill="#FFFFFF"/>')
        return head + "".join(self.o) + "</svg>", W, self.h

    def legend(self, y, items):
        x = 34
        for label, kind in items:
            head, tint, _ = COL[kind]
            self.add(f'<rect x="{x}" y="{y - 11}" width="16" height="16" rx="4" fill="{tint}" stroke="{head}" stroke-width="1.6"/>')
            self.text(x + 24, y + 2, label, 12, 400, MUTED)
            x += 24 + len(label) * 6.6 + 34


X4 = (34, 297, 560, 823)   # four cards in a 1060 band
W4 = 243
X3 = (34, 384, 734)        # three cards
W3 = 330


def current():
    s = Svg(540)
    s.band(20, 10, 1060, 126, "Channels")
    s.card(X4[0], 42, W4, 80, "Customer portal", ["Experience Cloud, ES / EN", "apply, upload, track"], "chan")
    s.card(X4[1], 42, W4, 80, "LOS console", ["Loan Officer and Manager", "review, verify, approve"], "chan")
    s.card(X4[2], 42, W4, 80, "Slack", ["Optima Copilot, digests", "approve from Slack"], "slack")
    s.card(X4[3], 42, W4, 80, "Opti (Agentforce)", ["product assistant", "on the portal"], "chan")
    for x in X4:
        s.arrow([(x + W4 / 2, 136), (x + W4 / 2, 170)])
    s.band(20, 172, 1060, 126, "Salesforce platform logic")
    s.card(X4[0], 204, W4, 80, "Apex services", ["portal, review, Slack,", "agent actions"], "logic")
    s.card(X4[1], 204, W4, 80, "Business Rules Engine", ["Optima_Credit_Grade", "approval tiers"], "logic")
    s.card(X4[2], 204, W4, 80, "Omni-Channel", ["routes applications", "to loan officers"], "logic")
    s.card(X4[3], 204, W4, 80, "Events and jobs", ["Slack messages, OTP email", "7 scheduled jobs"], "logic")
    s.arrow([(550, 298), (550, 332)])
    s.band(20, 334, 1060, 146, "Data")
    s.card(X3[0], 366, W3, 100, "Standard objects (11)", ["Account, Lead, Opportunity", "ApplicationForm, Applicant",
                                                         "DocumentChecklistItem, FinancialAccount"], "std")
    s.card(X3[1], 366, W3, 100, "Custom fields (the gap)", ["income, employment, address", "credit grade, consent, balances",
                                                           "on Applicant and ApplicationForm"], "custom")
    s.card(X3[2], 366, W3, 100, "Mock sources", ["Mock_Verification__mdt", "bureau, AML, RNPN results", "seeded demo data"], "mock")
    s.arrow([(734, 416), (716, 416)])
    s.text(34, 508, "Mock bureau, AML and RNPN results are written onto custom fields, so FSC components and standard report "
                    "types cannot see them.", 12, 400, MUTED, italic=True)
    return s


def data_model():
    s = Svg(790)
    s.card(X3[0], 10, W3, 64, "Household, business", ["AccountContactRelation, PartyRoleRelation"], "add")
    s.card(X3[1], 10, W3, 64, "Customer", ["Person Account"], "std")
    s.card(X3[2], 10, W3, 64, "Consent", ["AuthorizationFormConsent"], "add")
    s.line(X3[0] + W3, 42, X3[1], 42)
    s.line(X3[1] + W3, 42, X3[2], 42)
    s.arrow([(550, 74), (550, 106)], "has one financial profile")
    s.band(20, 108, 1060, 264, "Financial profile (Party Profile)")
    rows = [
        [("PersonEmployment", "employer, occupation, years", "add"), ("PartyIncome", "monthly income", "std"),
         ("PartyExpense", "household and business expenses", "add")],
        [("PartyCreditProfile", "bureau score, active credits", "add"), ("PartyFinancialLiability", "each debt, payment, arrears", "add"),
         ("PartyFinancialAsset", "savings, property, vehicles", "add")],
        [("PartyScreeningSummary", "AML screening result", "add"), ("PartyIdentityVerification", "RNPN identity check", "add"),
         ("IdentityDocument", "DUI and NIT", "std")],
    ]
    for r, row in enumerate(rows):
        for c, (t, l, k) in enumerate(row):
            s.card(X3[c], 140 + 78 * r, W3, 64, t, [l], k)
    s.arrow([(550, 372), (550, 404)], "applies for credit")
    s.band(20, 406, 1060, 186, "Application")
    rows = [
        [("ApplicationForm", "the application, status", "std"), ("ApplicationFormProduct", "product, amount, term", "std"),
         ("ApplicationFormEvaluation", "credit grade, review decisions", "add")],
        [("Applicant", "primary applicant", "std"), ("ApplicantApplicantRelation", "co-borrower, guarantor", "add"),
         ("DocumentChecklistItem", "required documents, uploads", "std")],
    ]
    for r, row in enumerate(rows):
        for c, (t, l, k) in enumerate(row):
            s.card(X3[c], 438 + 78 * r, W3, 64, t, [l], k)
    s.arrow([(550, 592), (550, 624)], "approved loan is booked")
    s.band(20, 626, 1060, 110, "Booked loan (servicing)")
    for c, (t, l, k) in enumerate([("FinancialAccount", "the loan account", "std"),
                                   ("FinancialAccountParty", "borrower and guarantor roles", "std"),
                                   ("FinancialAccountBalance", "plus Transaction, Fee, Statement", "add")]):
        s.card(X3[c], 658, W3, 64, t, [l], k)
    s.legend(764, [("In use today", "std"), ("Standard object to add", "add")])
    return s


def flow():
    s = Svg(706)
    steps = [(10, "1", "Lead captured", [("Lead", "std")]),
             (88, "2", "Register customer", [("Person Account", "std"), ("Applicant", "std"), ("PersonEmployment", "add"),
                                             ("PartyIncome", "std"), ("PartyExpense", "add")]),
             (166, "3", "Apply and upload", [("ApplicationForm", "std"), ("ApplicationFormProduct", "std"),
                                            ("DocumentChecklistItem", "std"), ("AuthorizationFormConsent", "add")]),
             (244, "4", "Verify (mock sources)", [("PartyCreditProfile", "add"), ("PartyScreeningSummary", "add"),
                                                  ("PartyIdentityVerification", "add")]),
             (322, "5", "Credit grade (BRE)", [("ApplicationFormEvaluation", "add")]),
             (512, "6", "Book the loan", [("FinancialAccount", "std"), ("FinancialAccountParty", "std"),
                                         ("FinancialAccountBalance", "add"), ("FinancialAccountTransaction", "add")]),
             (590, "7", "Service and act", [("FinancialAccountTransaction", "add"), ("ActionPlan", "add")])]
    for y, n, name, chips in steps:
        s.add(f'<rect x="40" y="{y}" width="280" height="52" rx="9" fill="#FFFFFF" stroke="{NAVY}" stroke-width="1.6" filter="url(#sh)"/>')
        s.add(f'<circle cx="64" cy="{y + 26}" r="12" fill="#4A7D0F"/>')
        s.text(64, y + 30, n, 12, 700, "#FFFFFF", "middle")
        s.text(86, y + 31, name, 13.5, 700, NAVY)
        s.line(320, y + 26, 356, y + 26, dashed=True)
        x = 360
        for label, kind in chips:
            x = s.chip(x, y + 26, label, kind)
    s.add(f'<text x="568" y="352" font-size="12" fill="{MUTED}" font-style="italic">'
          'from the Optima_Credit_Grade expression set; one more row per review</text>')
    s.add(f'<text x="676" y="620" font-size="12" fill="{MUTED}" font-style="italic">'
          'arrears alerts, cross-sell, reports, Opti</text>')
    for y1, y2 in ((62, 88), (140, 166), (218, 244), (296, 322), (374, 398), (480, 512), (564, 590)):
        s.arrow([(180, y1), (180, y2)])
    s.add(f'<polygon points="90,440 180,400 270,440 180,480" fill="#FFF8EC" stroke="#B7791F" stroke-width="1.6" filter="url(#sh)"/>')
    s.text(180, 438, "Officer and", 12, 700, INK, "middle")
    s.text(180, 453, "manager decide", 12, 700, INK, "middle")
    s.arrow([(90, 440), (18, 440), (18, 192), (38, 192)])
    s.text(22, 430, "more info", 11.5, 600, MUTED)
    s.arrow([(270, 440), (356, 440)], "reject", side="above")
    s.card(360, 425, 330, 30, "Customer notified, closed", [], "stop", tag="")
    s.text(192, 500, "approve (by tier)", 11.5, 600, MUTED)
    s.legend(680, [("Standard object in use today", "std"), ("Standard object to add", "add")])
    return s


def architecture():
    s = Svg(800)
    s.band(20, 10, 1060, 110, "Users")
    for x, t, l in zip(X4, ("Branch loan officers", "Managers, Head Office", "Risk, Marketing", "Customers"),
                       ("LOS console", "dashboards, approvals", "read only, segments", "portal, Opti agent")):
        s.card(x, 42, W4, 64, t, [l], "chan")
    for x in X4:
        s.arrow([(x + W4 / 2, 120), (x + W4 / 2, 154)])
    s.band(20, 156, 1060, 126, "Engagement and action")
    s.card(X4[0], 188, W4, 80, "Customer 360", ["one page per customer", "relationships, offers"], "logic")
    s.card(X4[1], 188, W4, 80, "Rules and actions", ["BRE, flows, alerts", "Action Plans"], "logic")
    s.card(X4[2], 188, W4, 80, "Reports and dashboards", ["one set per role", "export by permission"], "logic")
    s.card(X4[3], 188, W4, 80, "Opti and Slack", ["questions over the data", "approvals, digests"], "slack")
    for x in X4:
        s.arrow([(x + W4 / 2, 282), (x + W4 / 2, 316)])
    s.add(f'<rect x="20" y="318" width="1060" height="52" rx="12" fill="{NAVY}"/>')
    s.text(550, 349, "Access layer:  role hierarchy  ·  sharing by branch  ·  field security  ·  export permission",
           14, 700, "#FFFFFF", "middle")
    s.arrow([(550, 370), (550, 404)])
    s.band(20, 406, 1060, 110, "FSC standard data model (single source of truth)", accent="#4A7D0F")
    for x, t, l in zip(X4, ("Party Profile", "Application", "Financial Account", "Consent"),
                       ("income, credit, AML", "form, applicants, grade", "loans, balances, payments", "authorization forms")):
        s.card(x, 438, W4, 64, t, [l], "add", tag="")
    s.card(20, 552, 690, 80, "Integration layer", ["upsert by external ID (Apex REST, Platform Events)",
                                                  "integration log: what arrived, when, from which system"], "logic")
    s.card(730, 552, 350, 80, "Later: MuleSoft, Data Cloud", ["for production volume, not in the PoC"], "later", dashed=True)
    s.arrow([(365, 552), (365, 518)])
    s.band(20, 668, 1060, 98, "Source systems (mocked in the PoC)")
    for i, t in enumerate(("Core banking", "Credit bureau", "AML list", "RNPN", "Spreadsheets")):
        x = 34 + i * 209
        s.add(f'<rect x="{x}" y="700" width="193" height="50" rx="9" fill="#F5F4F9" stroke="#5A587A" stroke-width="1.6" filter="url(#sh)"/>')
        s.text(x + 96.5, 730, t, 13, 700, "#5A587A", "middle")
    s.arrow([(365, 668), (365, 634)])
    return s


DIAGRAMS = {"lg_current": current, "lg_data_model": data_model, "lg_flow": flow, "lg_architecture": architecture}


def render(out_dir):
    out_dir = os.path.abspath(out_dir)
    os.makedirs(out_dir, exist_ok=True)
    profile = tempfile.mkdtemp(prefix="edge-")
    for name, build in DIAGRAMS.items():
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
