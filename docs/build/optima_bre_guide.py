"""Builds docs/Optima_Credit_Grade_BRE_Functional_Guide.docx: how the credit grade is decided by the
Business Rules Engine (decision tables + expression set), for business users and admins.

Usage:  python docs/build/optima_bre_guide.py <screenshots dir> <output dir>
"""
import os
import sys

sys.path.insert(0, os.path.dirname(__file__))
from optima_docx import OptimaDoc, GREY  # noqa: E402
from optima_functional_guides import shot  # noqa: E402

SHOTS = sys.argv[1] if len(sys.argv) > 1 else "screenshots"
OUT = sys.argv[2] if len(sys.argv) > 2 else "."
import optima_functional_guides  # noqa: E402
optima_functional_guides.SHOTS = SHOTS

d = OptimaDoc("Optima Credit Grade - Business Rules Engine Guide")
d.title("FUNCTIONAL GUIDE", "Credit Grade Rules (Business Rules Engine)",
        "Version 1.0 · 23 October 2026 · Optima PoC")
d.para("When a loan officer clicks **Fetch Credit Grade** on an application, Salesforce's Business Rules Engine "
       "works out the applicant's credit grade. The rules are not written in code: they live in three decision "
       "tables and one expression set that an admin can read and change in Salesforce. This guide explains what "
       "each one does, how the grade is reached, and how to change the rules.", after=8)

# ------------------------------------------------------------------ 1
d.h1("1. What the credit grade gives the loan team")
d.table(["Result", "What it means"], [
    ["Grade", "A, B, C or D, shown in the application header and on the credit grade card."],
    ["Category", "The applicant's credit bureau band: A1, A2, A3 or B1."],
    ["Repayment capacity", "The monthly payment as a percentage of the applicant's monthly income."],
    ["Outcome", "**Eligible** (grade A or B), **Refer** (grade C) or **Decline** (grade D)."],
], [4.0, 13.6])
d.callout("An application cannot be sent to the manager until the credit grade has been fetched. The officer can "
          "fetch it again (**Re-fetch Credit Grade**) if the amount, term or income changes.", lead="Rule: ")
shot(d, "los_app_review", "Where the credit grade appears on the application (header and credit grade card)")

# ------------------------------------------------------------------ 2
d.h1("2. What goes in")
d.table(["Input", "Where it comes from"], [
    ["Requested amount", "The amount on the application."],
    ["Term (months)", "The term on the application."],
    ["Monthly income", "The primary applicant's monthly sales or income."],
    ["Bureau score", "The applicant's credit bureau score."],
], [4.0, 13.6])
d.callout("Optima is not yet connected to a real credit bureau. Until it is, the platform uses a sample score "
          "(780, 720, 670 or 620, one of the four bureau bands) so every grade can be demonstrated. When the bureau "
          "is connected, only this input changes; the rules below stay as they are.", lead="Bureau score: ")
d.para("If any of amount, term or monthly income is missing, the officer is told which one before the rules run.")

# ------------------------------------------------------------------ 3
d.page_break()
d.h1("3. How the grade is worked out: the expression set")
d.para("The expression set **Optima Credit Grade** runs nine steps from top to bottom. Purple steps are "
       "calculations; green steps look up a decision table.")
shot(d, "bre_builder", "Expression set Optima Credit Grade (version 2) in the Expression Set Builder", width=13.5)
d.table(["#", "Step", "What it does"], [
    ["1", "Repayment Capacity", "Amount ÷ term ÷ monthly income × 100. Example: $5,000 over 24 months with $1,000 "
     "income = $208.33 a month = **20.83%**."],
    ["2", "Score For Lookup", "Uses the bureau score, or 750 if there is none."],
    ["3", "Bureau Category", "Looks up the score in **Optima Bureau Category** to get A1, A2, A3 or B1."],
    ["4", "Grade Thresholds", "Looks up the category in **Optima Grade Thresholds** to get the highest capacity "
     "allowed for grades A, B and C."],
    ["5-8", "Rule A / B / C / D Active", "Looks up each grade in **Optima Credit Grade Rules** to see whether that "
     "rule is switched on."],
    ["9", "Grade", "Gives the first grade whose rule is on and whose limit the capacity is within, checking A, then "
     "B, then C. If none fits, D (when Rule D is on)."],
], [1.2, 4.2, 12.2])

# ------------------------------------------------------------------ 4
d.h1("4. The decision tables")
d.h2("4.1 Optima Bureau Category: score to category")
d.table(["Bureau score", "Category"], [
    ["750 and above", "A1"], ["700 - 749", "A2"], ["650 - 699", "A3"], ["Below 650", "B1"],
], [8.8, 8.8])
shot(d, "bre_bureau_category", "Decision table Optima Bureau Category")

d.h2("4.2 Optima Grade Thresholds: capacity limits per category")
d.para("For each category, the highest repayment capacity (%) at which grades A, B and C can be given. "
       "**-1 means that grade is not available** for the category.")
d.table(["Category", "Max for A", "Max for B", "Max for C", "In plain words"], [
    ["A1", "40%", "50%", "60%", "Best bureau band: A up to 40%, B up to 50%, C up to 60%."],
    ["A2", "-", "50%", "60%", "No A. B up to 50%, C up to 60%."],
    ["A3", "-", "-", "999%", "Only C, at any capacity."],
    ["B1", "-", "-", "60%", "Only C, up to 60%."],
], [2.2, 2.2, 2.2, 2.2, 8.8])
shot(d, "bre_grade_thresholds", "Decision table Optima Grade Thresholds")

d.h2("4.3 Optima Credit Grade Rules: switching rules on and off")
d.para("Each grade has a rule that can be switched on (**Yes**) or off (**No**). A switched-off rule is skipped and "
       "the next one is checked. This lets Optima stop giving a grade (for example during a policy change) without "
       "touching the limits.")
d.table(["Rule", "Description", "Current setting"], [
    ["A", "Capacity within the A limit for the category. Eligible.", "On"],
    ["B", "Capacity within the B limit for the category. Eligible.", "**Off**"],
    ["C", "Capacity within the C limit for the category. Refer.", "On"],
    ["D", "Anything no earlier active rule caught. Decline.", "On"],
], [1.6, 12.0, 4.0])
d.callout("Rule B is currently switched off (version 3 of the table is the active one). While it is off, applications "
          "that would have been B get C (Refer) if they are within the C limit. Switch it back on to restore B.",
          lead="Note: ")
shot(d, "bre_grade_rules", "Decision table Optima Credit Grade Rules (active version)")

# ------------------------------------------------------------------ 5
d.page_break()
d.h1("5. Worked examples")
d.para("With the current settings (Rule B off):", color=GREY, italic=True)
d.table(["Category", "Capacity", "Check", "Grade", "Outcome"], [
    ["A1", "20.83%", "Within A limit (40%)", "A", "Eligible"],
    ["A1", "45%", "Over A (40%); B is off; within C (60%)", "C", "Refer"],
    ["A2", "20.83%", "No A; B is off; within C (60%)", "C", "Refer"],
    ["A3", "75%", "Only C, limit 999%", "C", "Refer"],
    ["B1", "70%", "Only C, over its limit (60%)", "D", "Decline"],
    ["A1", "65%", "Over every limit", "D", "Decline"],
], [2.0, 2.2, 7.8, 1.8, 3.8])
d.para("With Rule B switched on, the A1 45% and A2 20.83% examples would get **B (Eligible)** instead.")

# ------------------------------------------------------------------ 6
d.h1("6. Changing the rules")
d.para("Rules are changed in Salesforce, with no code change and no deployment. The next **Fetch Credit Grade** uses "
       "the new rules straight away; grades already on applications do not change until they are fetched again.")
d.h2("Change a limit or a score band")
d.steps([
    "Open the decision table (App Launcher → **Decision Matrices**), then its active version.",
    "Click **New Version**. Rows of an active version cannot be edited, so changes are made in a new version.",
    "Change the values on the **Matrix** tab and click **Save**.",
    "Activate the new version (tick **Active** on the version). The previous version stops being used.",
])
d.h2("Switch a grade rule on or off")
d.steps([
    "Open **Optima Credit Grade Rules** and create a new version from the active one.",
    "Set **RuleActive** to **Yes** or **No** for the grade, save, and activate the new version.",
    "Keep Rule D on, so every application always gets a grade. If every rule that could apply is off, the officer "
    "sees a message to ask an admin to check the rules.",
])
d.h2("Try a change before using it")
d.para("In the Expression Set Builder, **Simulate** runs the rules with test values (amount, term, income, bureau "
       "score) and shows each step's result, so a change can be checked before officers use it.")
d.callout("Do not rename the decision tables or their columns, and do not delete the steps of the expression set: "
          "the Fetch Credit Grade button relies on these names. Add new versions instead.", lead="Keep in mind: ")

# ------------------------------------------------------------------ 7
d.h1("7. Where to find everything")
d.table(["Item", "Name in Salesforce", "Where"], [
    ["Expression set", "Optima Credit Grade (version 2 in use)", "App Launcher → Expression Sets"],
    ["Decision table", "Optima Bureau Category", "App Launcher → Decision Matrices"],
    ["Decision table", "Optima Grade Thresholds", "App Launcher → Decision Matrices"],
    ["Decision table", "Optima Credit Grade Rules", "App Launcher → Decision Matrices"],
], [3.2, 7.2, 7.2])
shot(d, "bre_matrix_list", "Decision Matrices list")
d.save(os.path.join(OUT, "Optima_Credit_Grade_BRE_Functional_Guide.docx"))
