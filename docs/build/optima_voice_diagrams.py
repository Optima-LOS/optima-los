"""Flow diagram for the Optima Copilot Voice Notes BRD (same style as optima_flow_diagrams.py).

Usage:  python docs/build/optima_voice_diagrams.py <output_dir>
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import optima_flow_diagrams as fd  # noqa: E402

fd.LANES["S"] = ("Optima (Salesforce)", "#5A587A", "#F5F4F9")
fd.LANES["G"] = ("Groq Whisper", "#00796B", "#E8F5F3")


def voice_flow():
    f = fd.Flow(["K", "S", "G"], 7)
    f.node("k0", "K", 0, "Officer records a|voice clip in Slack|~DM or @mention", "start")
    f.node("s1", "S", 1, "Events endpoint|checks the signature,|passes the clip on")
    f.node("s2", "S", 2, "Understand job|asks Slack for the file|~files.info")
    f.node("s3", "S", 3, "Slack text|ready?", "decision")
    f.node("s4", "S", 4, "Downloads the clip|~Slack_Files credential")
    f.node("g4", "G", 4, "Transcribes the clip|~about 0.2 seconds|~fails: wait for Slack")
    f.node("s5", "S", 5, "Reads the intent and|answers, same rules|as a typed question")
    f.node("k6", "K", 6, "Answer with|Heard: \"...\" line", "good")
    f.edge("k0", "s1")
    f.edge("s1", "s2")
    f.edge("s2", "s3")
    f.edge("s3", "s4", label="no (usual)")
    f.edge("s4", "g4", route="h")
    f.edge("g4", "s5", route="vh")
    f.edge("s3", "s5", label="yes", route="loop", out="left", off=-14)
    f.edge("s5", "k6", route="vh")
    return f


fd.LANES["C"] = ("Customer", "#1565C0", "#EEF5FC")
fd.LANES["B"] = ("Browser (Optima website)", "#5A587A", "#F5F4F9")
fd.LANES["P"] = ("Opti (Agentforce)", "#4A7D0F", "#F1F7EA")


def opti_voice_flow():
    f = fd.Flow(["C", "B", "P"], 8)
    f.node("c0", "C", 0, "Opens the Opti chat|on the website|~English or Spanish", "start")
    f.node("b1", "B", 1, "Mic appears beside|the typing box|~only while chat is open")
    f.node("c2", "C", 2, "Taps the mic and|asks a question")
    f.node("b3", "B", 3, "Browser turns speech|into text, live|~en-US / es-SV")
    f.node("b4", "B", 4, "Bridge script sends|the text into the chat|~sendTextMessage")
    f.node("p5", "P", 5, "Opti answers, same|as a typed question")
    f.node("b6", "B", 6, "Reply shown with|a speaker button")
    f.node("c7", "C", 7, "Taps the speaker and|hears the answer|~browser voice", "good")
    f.edge("c0", "b1")
    f.edge("b1", "c2", route="hv")
    f.edge("c2", "b3", route="vh")
    f.edge("b3", "b4")
    f.edge("b4", "p5")
    f.edge("p5", "b6", route="vh")
    f.edge("b6", "c7", route="vh")
    return f


fd.FLOWS = {"voice_flow_groq": voice_flow, "opti_voice_flow": opti_voice_flow}

if __name__ == "__main__":
    fd.render(sys.argv[1])
