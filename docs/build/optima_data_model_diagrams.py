"""Entity-relationship diagrams for the Optima PoC Data Model document.

Draws each diagram as SVG and screenshots it with headless Edge (same approach as optima_flow_diagrams.py).
Usage:  python docs/build/optima_data_model_diagrams.py <output_dir>

MODEL is the single source for both the diagrams and the field tables in optima_data_model_doc.py.
It was read from force-app on the new-org branch (every Lookup / MasterDetail field), 22 Oct 2026.
"""
import html
import os
import subprocess
import sys
import tempfile

EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
INK, MUTED, LINE = "#2B2950", "#6B6F80", "#8A8FA8"
KIND = {  # kind: (label, header fill, body tint)
    "std": ("Standard", "#1565C0", "#F2F7FD"),
    "custom": ("Custom", "#B7791F", "#FFF9EF"),
    "mdt": ("Custom metadata", "#4A7D0F", "#F3F8EC"),
    "file": ("Standard (files)", "#5A587A", "#F5F4F9"),
}
NEW = "#2E7D32"

# object: (kind, one-line purpose, [(field, type, key, note)])  key: PK / FK / UK / MD / "" ; note "new" = added 22 Oct
MODEL = {
    "Lead": ("std", "The prospect, registered on the portal (call center and Slack later).", [
        ("Id", "Id", "PK", ""), ("Latest_Application__c", "Lookup(ApplicationForm)", "FK", "Most recent application"),
        ("ConvertedAccountId", "Lookup(Account)", "FK", "Set when the Lead converts"),
        ("DUI_Number__c", "Text", "UK", "DUI 00000000-0"), ("FirstName, LastName", "Name", "", ""),
        ("Email, Phone, MobilePhone", "Email / Phone", "", ""), ("Company, Title, Address", "Text / Address", "", "Synced from the applicant"),
        ("Status", "Picklist", "", "New, Contacted, … Unqualified"), ("LeadSource", "Picklist", "", ""),
        ("Product_Interest__c", "Text", "", "Product chosen on the portal"), ("Preferred_Language__c", "Picklist", "", "es / en"),
        ("Source_System__c", "Picklist", "", "new"), ("Business_Type__c", "Text(80)", "", "new"),
        ("Years_In_Business__c", "Number(4,1)", "", "new"), ("Est_Monthly_Sales__c", "Currency", "", "new"),
        ("Requested_Amount__c", "Currency", "", "new"), ("Prequal_Result__c", "Picklist", "", "new"),
        ("Inactive_Reason__c", "Picklist", "", "new"), ("Lead_Score__c", "Formula(Number)", "", "new"),
        ("Demo_Data__c", "Checkbox", "", "new"),
    ]),
    "Account": ("std", "The customer (Person Account), created by converting the Lead on submission.", [
        ("Id", "Id", "PK", ""), ("DUI_Number__c", "Text (external id)", "UK", ""),
        ("PersonContactId", "Lookup(Contact)", "FK", ""), ("FirstName, LastName", "Name", "", ""),
        ("PersonEmail, PersonMobilePhone", "Email / Phone", "", "Customer match key on email"),
        ("PersonBirthdate", "Date", "", ""), ("PersonMailingAddress", "Address", "", ""),
        ("Business_Name__c", "Text", "", ""), ("Employment_Type__c", "Picklist", "", ""),
        ("Monthly_Income__c", "Currency", "", ""), ("Years_In_Business__c", "Number", "", ""),
        ("Preferred_Language__c", "Picklist", "", ""), ("OwnerId", "Lookup(User)", "FK", ""),
        ("Demo_Data__c", "Checkbox", "", "new"),
    ]),
    "Opportunity": ("std", "The loan deal; its stage follows the application status.", [
        ("Id", "Id", "PK", ""), ("AccountId", "Lookup(Account)", "FK", ""), ("Name", "Text", "", "<person> – <product>"),
        ("StageName", "Picklist", "", "Application Submitted → Closed Won/Lost"), ("Amount", "Currency", "", "Approved amount on win"),
        ("CloseDate", "Date", "", ""), ("LeadSource", "Picklist", "", ""), ("OwnerId", "Lookup(User)", "FK", "= application owner"),
    ]),
    "IdentityDocument": ("std", "DUI and NIT on the customer, created at final approval.", [
        ("Id", "Id", "PK", ""), ("RelatedLegalEntityId", "Lookup(Account)", "FK", ""), ("Name", "Text", "", "The DUI or NIT number"),
        ("IdDocumentType", "Picklist", "", ""), ("IssuingAuthority", "Text", "", "RNPN (DUI) / Hacienda (NIT)"),
    ]),
    "ApplicationForm": ("std", "The loan application: product, amounts, status, credit grade, review stamps.", [
        ("Id", "Id", "PK", ""), ("Name", "Auto number", "UK", "AF-000xxxxx"),
        ("Lead__c / LeadId", "Lookup(Lead)", "FK", ""), ("AccountId", "Lookup(Account)", "FK", "The customer"),
        ("OpportunityId", "Lookup(Opportunity)", "FK", ""), ("Product__c", "Lookup(Product2)", "FK", ""),
        ("Primary_Applicant__c", "Lookup(Applicant)", "FK", ""), ("OwnerId", "Lookup(User/Queue)", "FK", "Omni-Channel / queues"),
        ("Officer_Reviewed_By__c", "Lookup(User)", "FK", ""), ("Manager_Reviewed_By__c", "Lookup(User)", "FK", ""),
        ("Credit_Grade_Fetched_By__c", "Lookup(User)", "FK", ""),
        ("Product_Code__c", "Text", "", "Product key, e.g. Loan_Working_Capital"), ("Product_Name__c, Product_Type__c", "Text", "", ""),
        ("Loan_Purpose__c", "Text", "", ""), ("Requested_Amount__c", "Currency", "", ""), ("Term_Months__c", "Number", "", ""),
        ("Initial_Deposit__c", "Currency", "", ""), ("Approved_Amount__c", "Currency", "", ""),
        ("Status__c", "Picklist", "", "Registered → … → Approved / Rejected"), ("Current_Step__c", "Text", "", "Portal step"),
        ("Registration_Date__c, Submitted_Date__c", "Date/Time", "", ""),
        ("Credit_Grade__c, Credit_Category__c", "Text", "", "Grade A–D, bureau category"),
        ("Repayment_Capacity__c", "Percent", "", ""), ("Credit_Grade_Outcome__c", "Text", "", "Eligible / Refer / Decline"),
        ("Credit_Grade_Fetched_Date__c", "Date/Time", "", ""),
        ("Officer_Comments__c, Officer_Reviewed_Date__c", "Text / Date", "", ""),
        ("Manager_Comments__c, Manager_Reviewed_Date__c", "Text / Date", "", ""),
        ("Information_Requested__c", "Long text", "", "What the applicant must send"), ("Rejection_Reason__c", "Text", "", "Internal only"),
        ("Privacy_Consent__c, Declaration_Accepted__c", "Checkbox", "", "Bureau consent"),
        ("Channel__c, Preferred_Language__c", "Picklist", "", ""),
        ("Access_Token_Hash__c, Access_Token_Expires__c", "Text / Date", "", "Portal link"),
        ("Link_Sent_Count__c, Last_Link_Sent__c", "Number / Date", "", ""), ("Demo_Data__c", "Checkbox", "", "new"),
    ]),
    "Applicant": ("std", "The person applying: identity, contact, address, work and income.", [
        ("Id", "Id", "PK", ""), ("ApplicationFormId", "Master-detail(ApplicationForm)", "MD", ""),
        ("Lead__c", "Lookup(Lead)", "FK", ""), ("AccountId", "Lookup(Account)", "FK", "Set at approval"),
        ("Role", "Picklist", "", "Primary Applicant"), ("FirstName, MiddleName, LastName", "Name", "", ""),
        ("BirthDate", "Date", "", ""), ("Gender__c, Marital_Status__c, Nationality__c", "Picklist", "", ""),
        ("Email, Phone", "Email / Phone", "", ""), ("DUI_Number__c", "Text", "", "Matches Mock_Verification DUI__c"),
        ("NIT_Number__c", "Text", "", ""), ("Address_Line__c, Department__c, Municipality__c", "Text", "", ""),
        ("Occupation__c, Employment_Type__c", "Text / Picklist", "", ""), ("Employer_Business_Name__c", "Text", "", ""),
        ("Years_In_Business__c", "Number", "", ""), ("Monthly_Income__c", "Currency", "", ""),
        ("Personal_Info_Completed__c, Preferred_Language__c", "Checkbox / Picklist", "", ""),
    ]),
    "PartyIncome": ("std", "The applicant's monthly income.", [
        ("Id", "Id", "PK", ""), ("PartyId", "Lookup(Applicant)", "FK", ""), ("IncomeAmount", "Currency", "", ""),
        ("IncomeFrequency", "Picklist", "", "Monthly"), ("IncomeType", "Picklist", "", "Salary / Fees"),
        ("IncomeStatus", "Picklist", "", "Active"), ("UsageType", "Picklist", "", "LoanOrigination"),
    ]),
    "ApplicationFormProduct": ("std", "One product line per application, kept in step with it.", [
        ("Id", "Id", "PK", ""), ("ApplicationFormId", "Master-detail(ApplicationForm)", "MD", ""),
        ("ProductId", "Lookup(Product2)", "FK", ""), ("RequestedAmount", "Currency", "", ""), ("RequestedTerm", "Number", "", ""),
        ("InitialDepositAmount, Initial_Deposit__c", "Currency", "", ""),
    ]),
    "DocumentChecklistItem": ("std", "One row per required document, with its file and review status.", [
        ("Id", "Id", "PK", ""), ("ParentRecordId", "Lookup(ApplicationForm)", "FK", ""),
        ("Application_Applicant__c", "Lookup(Applicant)", "FK", ""), ("Product_Document__c", "Lookup(Product_Document__c)", "FK", ""),
        ("Name, Document_Code__c", "Text", "", ""), ("Status", "Picklist", "", "New / Pending / Accepted / Rejected"),
        ("IsRequired", "Checkbox", "", ""), ("Comments", "Text", "", "Reviewer's reason"),
        ("Content_Document_Id__c, File_Name__c", "Text", "", "The uploaded file"), ("Uploaded_Date__c", "Date/Time", "", ""),
        ("Sort_Order__c", "Number", "", ""),
    ]),
    "Application_Review__c": ("custom", "Audit trail: one row per review action (stands in for Credit_Decision__c).", [
        ("Id", "Id", "PK", ""), ("Application__c", "Lookup(ApplicationForm)", "FK", ""), ("Reviewed_By__c", "Lookup(User)", "FK", ""),
        ("Review_Stage__c", "Picklist", "", "Loan Officer / Loan Manager"), ("Action__c", "Text", "", "Approved, Rejected, …"),
        ("Previous_Status__c, New_Status__c", "Text", "", ""), ("Comments__c", "Long text", "", ""), ("Reviewed_Date__c", "Date/Time", "", ""),
    ]),
    "Optima_Email_Verification__c": ("custom", "One-time passcodes for the portal.", [
        ("Id", "Id", "PK", ""), ("Application__c", "Lookup(ApplicationForm)", "FK", ""), ("Email__c", "Email", "", ""),
        ("Code_Hash__c, Verification_Key_Hash__c", "Text", "", "Never the plain code"), ("Context__c, Status__c", "Picklist", "", ""),
        ("Attempts__c, Resend_Count__c", "Number", "", ""), ("Expires_At__c, Verified_At__c, Last_Sent__c", "Date/Time", "", ""),
        ("Language__c", "Picklist", "", ""), ("Email_Subject__c, Email_Html_Body__c, Email_Text_Body__c", "Long text", "", "Rendered email"),
        ("Payload_JSON__c", "Long text", "", ""),
    ]),
    "Product2": ("std", "Loan catalog with Spanish text and portal settings.", [
        ("Id", "Id", "PK", ""), ("ProductCode", "Text", "UK", "Product key"), ("Name, Name_ES__c", "Text", "", ""),
        ("Portal_Product_Type__c, Display_on_Portal__c", "Picklist / Checkbox", "", ""),
        ("Min_Amount__c, Max_Amount__c", "Currency", "", ""), ("Min_Term_Months__c, Max_Term_Months__c", "Number", "", ""),
        ("Min_Age__c", "Number", "", ""), ("Tagline__c, Tagline_ES__c", "Text", "", ""), ("Benefits__c, Benefits_ES__c", "Long text", "", ""),
        ("Description_ES__c", "Long text", "", ""), ("Requirements__c, Requirements_ES__c", "Long text", "", ""),
        ("Portal_Image_Path__c, Portal_Sort_Order__c", "Text / Number", "", ""),
    ]),
    "Product_Document__c": ("custom", "Which documents each product needs.", [
        ("Id", "Id", "PK", ""), ("Product__c", "Lookup(Product2)", "FK", ""), ("Document_Code__c", "Text", "", ""),
        ("Name_EN__c, Name_ES__c", "Text", "", ""), ("Help_EN__c, Help_ES__c", "Text", "", ""),
        ("Required__c, Active__c", "Checkbox", "", ""), ("Sort_Order__c", "Number", "", ""),
    ]),
    "Document_Verification_Rule__c": ("custom", "What a reviewer checks on each document.", [
        ("Id", "Id", "PK", ""), ("Product_Document__c", "Master-detail(Product_Document__c)", "MD", ""),
        ("Compare_With__c", "Picklist", "", "Field to compare the document with"), ("Mismatch_Reason__c", "Text", "", ""),
        ("Required_to_Verify__c, Active__c", "Checkbox", "", ""), ("Sort_Order__c", "Number", "", ""),
    ]),
    "Product_Policy__mdt": ("mdt", "Credit policy per product (new 22 Oct). Values are illustrative.", [
        ("DeveloperName", "Name", "PK", "Capital_de_Trabajo_Micro"), ("Product_Code__c", "Text", "", "Matches ProductCode"),
        ("Is_Default__c", "Checkbox", "", "Used when a product has no policy"), ("Min_Amount__c, Max_Amount__c", "Number", "", "$300 – $10,000"),
        ("Min_Term__c, Max_Term__c", "Number", "", "3 – 24 months"), ("Monthly_Rate__c", "Number", "", "2 (% a month)"),
        ("Origination_Fee_Pct__c", "Number", "", "2"), ("Auto_Approval_Limit__c", "Number", "", "2,500"),
        ("Max_Capacity_Pct__c", "Number", "", "50"), ("Min_Years_In_Business__c", "Number", "", "1"),
        ("BCR_Max_Rate__c", "Number", "", "Placeholder"), ("Offer_Validity_Days__c", "Number", "", "30"),
        ("Conditions_ES__c, Conditions_EN__c", "Text", "", "Firma de contrato y pagaré; fiador."),
    ]),
    "SSF_Category_Rule__mdt": ("mdt", "Action per SSF debtor category (new 22 Oct).", [
        ("DeveloperName", "Name", "PK", ""), ("Category__c", "Text", "", "A1, A2, B, C1, C2, D, E"),
        ("Action__c", "Picklist", "", "Continuar / Referir / Rechazar"),
    ]),
    "Approval_Tier__mdt": ("mdt", "Who decides, by approved amount (new 22 Oct).", [
        ("DeveloperName", "Name", "PK", ""), ("Max_Amount__c", "Number", "", "5,000 / blank = no limit"),
        ("Approver_Type__c", "Text", "", "Jefe de Agencia / Comité"), ("Slack_Target__c", "Text", "", "DM / #comite-credito"),
    ]),
    "Mock_Verification__mdt": ("mdt", "Simulated RNPN, bureau and AML results by DUI (new 22 Oct).", [
        ("DeveloperName", "Name", "PK", ""), ("DUI__c", "Text", "", "Matches Applicant DUI_Number__c"), ("Full_Name__c", "Text", "", ""),
        ("RNPN_Result__c", "Text", "", ""), ("SSF_Category__c", "Text", "", "A1 / A2 / B"),
        ("Bureau_Debt_Payment__c", "Number", "", "$120 / $0 / $310"), ("Active_Credits__c", "Number", "", ""),
        ("Arrears_60_Plus__c", "Number", "", "0 / 0 / 2"), ("AML_Result__c", "Text", "", "Sin coincidencias"),
    ]),
}


# ---------------------------------------------------------------- drawing
def esc(s):
    return html.escape(str(s))


def clip(box, toward):
    """Point where the line from the box centre toward a point leaves the box."""
    x, y, w, h = box
    cx, cy = x + w / 2, y + h / 2
    dx, dy = toward[0] - cx, toward[1] - cy
    if dx == 0 and dy == 0:
        return cx, cy
    s = min((w / 2) / abs(dx) if dx else 1e9, (h / 2) / abs(dy) if dy else 1e9)
    return cx + dx * s, cy + dy * s


def centre(box):
    return box[0] + box[2] / 2, box[1] + box[3] / 2


class Diagram:
    def __init__(self, width, height):
        self.w, self.h = width, height
        self.boxes, self.parts, self.edge_parts, self.label_parts = {}, [], [], []

    # an object box with only its name and key line (diagram 1)
    def entity(self, name, x, y, w=250, h=64, keys="", kind=None):
        kind = kind or MODEL.get(name, ("std",))[0]
        label, head, tint = KIND[kind]
        self.boxes[name] = (x, y, w, h)
        self.parts.append(
            f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="6" fill="{tint}" stroke="{head}" stroke-width="1.6"/>'
            f'<rect x="{x}" y="{y}" width="{w}" height="26" rx="6" fill="{head}"/>'
            f'<rect x="{x}" y="{y + 18}" width="{w}" height="8" fill="{head}"/>'
            f'<text x="{x + 10}" y="{y + 18}" font-size="14" font-weight="700" fill="#fff">{esc(name)}</text>'
            f'<text x="{x + w - 8}" y="{y + 18}" font-size="10" fill="#fff" text-anchor="end" opacity=".85">{esc(label)}</text>')
        for i, line in enumerate(keys.split("|") if keys else []):
            self.parts.append(f'<text x="{x + 10}" y="{y + 43 + i * 15}" font-size="11.5" fill="{INK}">{esc(line)}</text>')

    # an object box listing every field (diagram 2)
    def table(self, name, x, y, w=320, stub=None):
        kind, _, fields = MODEL[name]
        label, head, tint = KIND[kind]
        rows = [f for f in fields if stub is None or f[0] in stub]
        rh, top = 17, 30
        h = top + rh * len(rows) + 6
        self.boxes[name] = (x, y, w, h)
        p = [f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="6" fill="{tint}" stroke="{head}" stroke-width="1.6"/>',
             f'<rect x="{x}" y="{y}" width="{w}" height="{top}" rx="6" fill="{head}"/>',
             f'<rect x="{x}" y="{y + top - 8}" width="{w}" height="8" fill="{head}"/>',
             f'<text x="{x + 10}" y="{y + 20}" font-size="14" font-weight="700" fill="#fff">{esc(name)}</text>',
             f'<text x="{x + w - 8}" y="{y + 20}" font-size="10" fill="#fff" text-anchor="end" opacity=".85">'
             f'{esc(label + (" · key fields" if stub else ""))}</text>']
        for i, (fname, ftype, key, note) in enumerate(rows):
            ty = y + top + rh * i + 13
            if i % 2:
                p.append(f'<rect x="{x + 1}" y="{ty - 12}" width="{w - 2}" height="{rh}" fill="#ffffff" opacity=".7"/>')
            if key:
                kc = {"PK": "#C62828", "UK": "#7B3F98", "FK": "#1565C0", "MD": "#0D47A1"}[key]
                p.append(f'<rect x="{x + 6}" y="{ty - 11}" width="24" height="14" rx="3" fill="{kc}"/>'
                         f'<text x="{x + 18}" y="{ty}" font-size="9" font-weight="700" fill="#fff" text-anchor="middle">{key}</text>')
            colour = NEW if note == "new" else INK
            room = int((w - 56 - 6.2 * len(ftype.split("(")[0])) / 6.4)
            short = fname if len(fname) <= room else fname[:room - 1] + "…"
            p.append(f'<text x="{x + 36}" y="{ty}" font-size="11.5" fill="{colour}"'
                     f'{" font-weight=\"700\"" if note == "new" else ""}>{esc(short)}</text>')
            t = ftype.split("(")[0]
            p.append(f'<text x="{x + w - 8}" y="{ty}" font-size="10" fill="{MUTED}" text-anchor="end">{esc(t)}</text>')
        self.parts.append("".join(p))

    def edge(self, a, b, label="", card=("1", "N"), style="lk", via=None, at=None):
        """style: lk (lookup), md (master-detail, heavy), value (dotted: matched by value, no lookup)."""
        pts = [centre(self.boxes[a])] + (via or []) + [centre(self.boxes[b])]
        pts[0] = clip(self.boxes[a], pts[1])
        pts[-1] = clip(self.boxes[b], pts[-2])
        width = {"lk": 1.6, "md": 2.8, "value": 1.6}[style]
        dash = ' stroke-dasharray="6 5"' if style == "value" else ""
        path = " ".join(f"{px:.1f},{py:.1f}" for px, py in pts)
        e = [f'<polyline points="{path}" fill="none" stroke="{LINE}" stroke-width="{width}"{dash}/>']
        for (px, py), (qx, qy), text in ((pts[0], pts[1], card[0]), (pts[-1], pts[-2], card[1])):
            if not text:
                continue
            dx, dy = qx - px, qy - py
            n = max((dx * dx + dy * dy) ** 0.5, 1)
            tx, ty = px + dx / n * 16 - dy / n * 9, py + dy / n * 16 + dx / n * 9
            e.append(f'<text x="{tx:.1f}" y="{ty + 4:.1f}" font-size="11" font-weight="700" fill="{INK}" text-anchor="middle">{text}</text>')
        if label:
            if at:
                lx, ly = at
            else:
                mid = len(pts) // 2
                (ax, ay), (bx, by) = pts[mid - 1], pts[mid]
                lx, ly = (ax + bx) / 2, (ay + by) / 2
            tw = 6.3 * len(label) + 10
            self.label_parts.append(f'<rect x="{lx - tw / 2:.1f}" y="{ly - 9:.1f}" width="{tw:.1f}" height="17" rx="3" fill="#ffffff" stroke="#E2E4EE"/>'
                     f'<text x="{lx:.1f}" y="{ly + 4:.1f}" font-size="11" fill="{INK}" text-anchor="middle"'
                     f' font-family="Consolas, monospace">{esc(label)}</text>')
        self.edge_parts.append("".join(e))

    def note(self, x, y, text, size=11.5, colour=MUTED, bold=False):
        self.parts.append(f'<text x="{x}" y="{y}" font-size="{size}" fill="{colour}"{" font-weight=\"700\"" if bold else ""}>{esc(text)}</text>')

    def svg(self):
        body = "".join(self.edge_parts) + "".join(self.parts) + "".join(self.label_parts)
        return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{self.w}" height="{self.h}" viewBox="0 0 {self.w} {self.h}"'
                f' font-family="Segoe UI, Calibri, Arial, sans-serif"><rect width="100%" height="100%" fill="#fff"/>{body}</svg>'), self.w, self.h


# ---------------------------------------------------------------- diagram 1: objects, relationships, keys
def relationships():
    d = Diagram(1660, 1010)
    d.entity("User", 690, 20, 260, 56, "PK Id  ·  users and queues own records")
    d.entity("Product_Policy__mdt", 1380, 20, 260, 56, "Key Product_Code__c (+ Is_Default__c)")
    d.entity("Lead", 40, 150, 260, 84, "PK Id  ·  UK DUI_Number__c|FK Latest_Application__c|FK ConvertedAccountId")
    d.entity("Product2", 1380, 150, 260, 70, "PK Id  ·  UK ProductCode")
    d.entity("Opportunity", 340, 286, 230, 60, "PK Id  ·  FK AccountId|linked by AF.OpportunityId")
    d.entity("ApplicationForm", 640, 260, 360, 130,
             "PK Id  ·  UK Name (AF-000xxxxx)|FK Lead__c, AccountId, OpportunityId|FK Product__c, Primary_Applicant__c|FK OwnerId, *_Reviewed_By__c|Product_Code__c (product key)")
    d.entity("Application_Review__c", 1070, 236, 270, 56, "PK Id  ·  FK Application__c, Reviewed_By__c")
    d.entity("Optima_Email_Verification__c", 1070, 330, 270, 56, "PK Id  ·  FK Application__c")
    d.entity("Account", 40, 400, 260, 84, "PK Id  ·  UK DUI_Number__c (ext id)|Person Account")
    d.entity("IdentityDocument", 40, 560, 260, 56, "PK Id  ·  FK RelatedLegalEntityId")
    d.entity("Applicant", 440, 560, 260, 84, "PK Id  ·  MD ApplicationFormId|FK Lead__c, AccountId|DUI_Number__c")
    d.entity("ApplicationFormProduct", 740, 560, 250, 56, "PK Id  ·  MD ApplicationFormId, FK ProductId")
    d.entity("DocumentChecklistItem", 1030, 560, 290, 84, "PK Id  ·  FK ParentRecordId|FK Application_Applicant__c|FK Product_Document__c")
    d.entity("Product_Document__c", 1380, 560, 260, 56, "PK Id  ·  FK Product__c")
    d.entity("Mock_Verification__mdt", 40, 720, 300, 56, "Key DUI__c")
    d.entity("PartyIncome", 440, 720, 260, 56, "PK Id  ·  FK PartyId")
    d.entity("ContentDocument", 1030, 720, 290, 56, "PK Id  ·  the uploaded file", kind="file")
    d.entity("Document_Verification_Rule__c", 1380, 720, 260, 56, "PK Id  ·  MD Product_Document__c")

    d.edge("User", "ApplicationForm", "OwnerId · *_Reviewed_By__c")
    d.edge("User", "Application_Review__c", "Reviewed_By__c", at=(1040, 170))
    d.edge("Lead", "ApplicationForm", "Lead__c  (back: Latest_Application__c)", at=(470, 236))
    d.edge("Lead", "Account", "converts", card=("1", "0..1"))
    d.edge("Lead", "Applicant", "Lead__c", at=(330, 520))
    d.edge("Account", "Opportunity", "AccountId", at=(300, 392))
    d.edge("Opportunity", "ApplicationForm", "", card=("", ""))
    d.edge("Account", "ApplicationForm", "AccountId", at=(560, 380))
    d.edge("Account", "IdentityDocument", "RelatedLegalEntityId")
    d.edge("Account", "Applicant", "AccountId", at=(380, 545))
    d.edge("ApplicationForm", "Applicant", "MD ApplicationFormId · Primary_Applicant__c", style="md", card=("1", "1..N"), at=(560, 470))
    d.edge("ApplicationForm", "ApplicationFormProduct", "MD", style="md", card=("1", "1..N"))
    d.edge("ApplicationForm", "DocumentChecklistItem", "ParentRecordId", at=(1000, 475))
    d.edge("ApplicationForm", "Application_Review__c", "", )
    d.edge("ApplicationForm", "Optima_Email_Verification__c", "")
    d.note(1010, 318, "Application__c", 10.5, INK)
    d.edge("Applicant", "PartyIncome", "PartyId")
    d.edge("Applicant", "DocumentChecklistItem", "Application_Applicant__c", via=[(720, 662), (1010, 662)], at=(860, 662))
    d.edge("Applicant", "Mock_Verification__mdt", "DUI = DUI__c", style="value", card=("", ""))
    d.edge("Product2", "ApplicationForm", "Product__c", via=[(1360, 185), (980, 185)], at=(1180, 185))
    d.edge("Product2", "Product_Document__c", "Product__c")
    d.edge("Product_Document__c", "DocumentChecklistItem", "", )
    d.note(1324, 552, "Product_Document__c", 10.5, INK)
    d.edge("Product_Document__c", "Document_Verification_Rule__c", "MD", style="md", card=("1", "N"))
    d.edge("DocumentChecklistItem", "ContentDocument", "Content_Document_Id__c", card=("1", "0..1"))
    d.edge("Product2", "Product_Policy__mdt", "ProductCode = Product_Code__c", style="value", card=("", ""))

    lx, ly = 40, 850
    d.note(lx, ly, "How to read", 12, INK, True)
    d.note(lx, ly + 22, "Solid line = lookup (child holds the parent's Id). Heavy line = master-detail (child is deleted with its parent).")
    d.note(lx, ly + 42, "Dotted line = matched by value, no lookup field. 1 / N at the line ends = one-to-many. Label = the field that holds the link.")
    x = lx
    for kind in ("std", "custom", "mdt", "file"):
        label, head, _ = KIND[kind]
        d.parts.append(f'<rect x="{x}" y="{ly + 58}" width="14" height="14" rx="3" fill="{head}"/>')
        d.note(x + 20, ly + 70, label)
        x += 170
    d.note(lx, ly + 100, "Not drawn: Optima_Product__mdt, Optima_Document_Requirement__mdt, Optima_Portal_Setting__mdt, SSF_Category_Rule__mdt,"
           " Approval_Tier__mdt, Task and the five platform events (they carry an application Id or JSON and store no rows).")
    d.note(lx, ly + 120, "Product key: Product2.ProductCode = ApplicationForm.Product_Code__c = Optima_Product__mdt.DeveloperName = Product_Policy__mdt.Product_Code__c")
    return d


# ---------------------------------------------------------------- diagram 2: objects with fields
def prospect():
    d = Diagram(1180, 560)
    d.table("Lead", 40, 40, 330)
    d.table("Account", 430, 40, 330)
    d.table("Opportunity", 830, 40, 310)
    d.table("IdentityDocument", 830, 290, 310)
    d.table("ApplicationForm", 430, 380, 330, stub={"Id", "Name", "Lead__c / LeadId", "AccountId", "OpportunityId"})
    d.edge("Lead", "Account", "converts", card=("1", "0..1"))
    d.edge("Lead", "ApplicationForm", "Lead__c")
    d.edge("Account", "ApplicationForm", "AccountId")
    d.edge("Account", "Opportunity", "AccountId")
    d.edge("Account", "IdentityDocument", "RelatedLegalEntityId")
    d.edge("Opportunity", "ApplicationForm", "OpportunityId", card=("1", "0..1"))
    return d


def application():
    d = Diagram(1270, 1000)
    d.table("Applicant", 40, 50, 340)
    d.table("PartyIncome", 40, 600, 340)
    d.table("ApplicationForm", 480, 50, 350)
    d.table("DocumentChecklistItem", 930, 50, 310)
    d.table("ApplicationFormProduct", 930, 340, 310)
    d.table("Application_Review__c", 930, 510, 310)
    d.table("Optima_Email_Verification__c", 930, 720, 310)
    d.edge("ApplicationForm", "Applicant", "MD", style="md", card=("1", "1..N"), at=(430, 300))
    d.edge("ApplicationForm", "Applicant", "Primary_Applicant__c", card=("", ""), via=[(450, 560), (250, 560)], at=(355, 560))
    d.edge("Applicant", "PartyIncome", "PartyId", at=(210, 580))
    d.edge("ApplicationForm", "DocumentChecklistItem", "ParentRecordId", at=(880, 250))
    d.edge("ApplicationForm", "ApplicationFormProduct", "MD", style="md", card=("1", "1..N"))
    d.edge("ApplicationForm", "Application_Review__c", "Application__c", at=(880, 520))
    d.edge("ApplicationForm", "Optima_Email_Verification__c", "Application__c", at=(880, 700))
    d.edge("Applicant", "DocumentChecklistItem", "Application_Applicant__c", via=[(210, 24), (1085, 24)], at=(650, 24))
    return d


def catalog():
    d = Diagram(1180, 720)
    d.table("Product2", 40, 50, 340)
    d.table("Product_Document__c", 430, 50, 320)
    d.table("Document_Verification_Rule__c", 430, 330, 320)
    d.table("Product_Policy__mdt", 810, 50, 340)
    d.table("SSF_Category_Rule__mdt", 810, 420, 340)
    d.table("Approval_Tier__mdt", 810, 530, 340)
    d.table("Mock_Verification__mdt", 40, 470, 340)
    d.edge("Product2", "Product_Document__c", "Product__c")
    d.edge("Product_Document__c", "Document_Verification_Rule__c", "MD", style="md", card=("1", "N"))
    d.edge("Product2", "Product_Policy__mdt", "ProductCode = Product_Code__c", style="value", card=("", ""),
           via=[(210, 26), (980, 26)], at=(595, 26))
    d.note(40, 700, "Mock_Verification__mdt.DUI__c is matched to Applicant.DUI_Number__c. SSF_Category_Rule and Approval_Tier are read by code; no lookups.")
    return d


DIAGRAMS = {"dm_relationships": relationships, "dm_prospect": prospect, "dm_application": application, "dm_catalog": catalog}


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
