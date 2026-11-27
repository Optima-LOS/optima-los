"""Diagrams for the "One name for the voice agents and Slack lead creation" document.

Usage:  python docs/build/optima_agents_leads_diagrams.py <output_dir>
  agents_named.png  - the three channels and the names after the rename (website and phone are one Olivia)
  slack_lead_flow.png - creating a lead from Slack, typed or by voice, end to end
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import optima_flow_diagrams as fd  # noqa: E402

fd.LANES["C"] = ("Channel", "#1565C0", "#EEF5FC")
fd.LANES["N"] = ("Name people see", "#0A0045", "#F4F3FA")
fd.LANES["E"] = ("Runs on", "#5A587A", "#F5F4F9")


def agents_named():
    f = fd.Flow(["C", "N", "E"], 3)
    f.node("c0", "C", 0, "Optima website chat|~customers, English and Spanish", "start")
    f.node("c1", "C", 1, "Phone call|~+1 (737) 250-8034", "start")
    f.node("c3", "C", 2, "Slack DM or @mention|~loan officers and managers", "start")
    f.node("n0", "N", 0, "Olivia|~renamed from OptiVoice,|~12 Nov 2026", "good")
    f.node("n1", "N", 1, "Olivia|~same greeting:|~\"Hi, I'm Olivia...\"", "good")
    f.node("n3", "N", 2, "OptiAsistente|~to agree: rename to Olivia?")
    f.node("e0", "E", 0, "Agentforce agent|Loan_Product_Assistance|~one agent for web and phone")
    f.node("e1", "E", 1, "Same agent through|the Agent API|~Twilio voice line")
    f.node("e3", "E", 2, "Apex + Einstein|Models API|~OptimaCopilotService")
    for c, n, e in (("c0", "n0", "e0"), ("c1", "n1", "e1"), ("c3", "n3", "e3")):
        f.edge(c, n, route="h")
        f.edge(n, e, route="h")
    f.edge("e1", "e0", label="same agent")
    return f


fd.LANES["K"] = ("Loan officer (Slack)", "#7B3F98", "#F6EEF9")
fd.LANES["S"] = ("OptiAsistente (Salesforce)", "#5A587A", "#F5F4F9")
fd.LANES["I"] = ("Einstein model", "#0F6F9A", "#E8F4FA")
fd.LANES["W"] = ("Website registration", "#4A7D0F", "#F1F7EA")
fd.LANES["U"] = ("Customer", "#1565C0", "#EEF5FC")


def slack_lead_flow():
    f = fd.Flow(["K", "S", "I", "W", "U"], 9)
    f.node("k0", "K", 0, "Types or sends a voice note|\"Create a lead for|María López...\"", "start")
    f.node("s1", "S", 1, "Voice note? Turns it|into text first|~reply shows Heard: \"...\"")
    f.node("i1", "I", 1, "Reads the request|~create_lead + any details:|~name, email, mobile, product,|~amount, term")
    f.node("s2", "S", 2, "Keeps a draft and checks|each detail|~email · SV mobile · product ·|~amount and term limits")
    f.node("s3", "S", 3, "All details|there?", "decision")
    f.node("k3", "K", 3, "Answers what is missing|~e.g. \"maria@example.com,|~7000 1234\" or \"skip\"")
    f.node("s4", "S", 4, "Shows the summary and|asks about the privacy notice|~yes · change · cancel")
    f.node("k5", "K", 5, "Officer's|reply?", "decision")
    f.node("s5", "S", 6, "Nothing created|~draft removed", "bad")
    f.node("w6", "W", 6, "Same code as the website|~Lead (source Slack)|~Application (channel Slack)|~applicant + document checklist")
    f.node("w7", "W", 7, "Officer owns the|application and new lead")
    f.node("u7", "U", 7, "Email with the secure|link to finish online", "good")
    f.node("k8", "K", 8, "Confirmation in Slack|~AF-000000xx · Open in Salesforce", "good")
    f.edge("k0", "s1", route="hv")
    f.edge("s1", "i1", route="h")
    f.edge("i1", "s2", route="vh")
    f.edge("s2", "s3")
    f.edge("s3", "k3", label="No", route="h")
    f.edge("k3", "s1", label="next message", route="vh", out="top", into="left")
    f.edge("s3", "s4", label="Yes")
    f.edge("s4", "k5", route="hv", out="left")
    f.edge("k5", "s5", label="cancel", route="vh")
    f.edge("k5", "w6", label="yes", route="hv", out="right")
    f.edge("w6", "w7")
    f.edge("w7", "u7", notify=True, route="h")
    f.edge("w7", "k8", route="vh")
    return f


# The page Edge screenshots has no charset tag: write accents and "·" as character references so they always render.
_svg = fd.Flow.svg


def _ascii_svg(self):
    svg, w, h = _svg(self)
    return "".join(c if ord(c) < 128 else f"&#{ord(c)};" for c in svg), w, h


fd.Flow.svg = _ascii_svg


fd.FLOWS = {"agents_named": agents_named, "slack_lead_flow": slack_lead_flow}

if __name__ == "__main__":
    fd.render(sys.argv[1])
