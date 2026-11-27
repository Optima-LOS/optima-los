"""Shared Word styling for Optima documents (A4, Calibri, navy headings, Optima tables)."""
from docx import Document
from docx.enum.table import WD_TABLE_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH, WD_BREAK
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Cm, Pt, RGBColor

NAVY = RGBColor(0x0A, 0x00, 0x45)
GREEN = RGBColor(0x4A, 0x7D, 0x0F)
GREY = RGBColor(0x5A, 0x58, 0x7A)
RED = RGBColor(0xC6, 0x28, 0x28)
WIDTH = 17.6
STATUS_FILL = {"Done": "E6F3D6", "In progress": "E3F2FB", "Planned": "F1F0F6", "Blocked": "FBE4E4", "Optional": "F1F0F6"}


class OptimaDoc:
    def __init__(self, footer_text):
        self.doc = doc = Document()
        sec = doc.sections[0]
        sec.page_width, sec.page_height = Cm(21), Cm(29.7)
        sec.left_margin = sec.right_margin = Cm(1.7)
        sec.top_margin = sec.bottom_margin = Cm(1.6)
        base = doc.styles["Normal"]
        base.font.name, base.font.size = "Calibri", Pt(10)
        base.element.rPr.rFonts.set(qn("w:eastAsia"), "Calibri")
        for name, size in (("Heading 1", 14), ("Heading 2", 11.5), ("Heading 3", 10.5)):
            st = doc.styles[name]
            st.font.name, st.font.size, st.font.bold, st.font.color.rgb = "Calibri", Pt(size), True, NAVY
            st.element.rPr.rFonts.set(qn("w:eastAsia"), "Calibri")
            st.paragraph_format.space_before = Pt(10 if name == "Heading 1" else 6)
            st.paragraph_format.space_after = Pt(4)
        footer = sec.footer.paragraphs[0]
        footer.alignment = WD_ALIGN_PARAGRAPH.CENTER
        fr = footer.add_run(footer_text + " · page ")
        fr.font.size, fr.font.color.rgb = Pt(8), GREY
        for kind, text in (("begin", None), (None, "PAGE"), ("end", None)):
            run = footer.add_run()
            run.font.size, run.font.color.rgb = Pt(8), GREY
            if kind:
                el = OxmlElement("w:fldChar"); el.set(qn("w:fldCharType"), kind)
            else:
                el = OxmlElement("w:instrText"); el.set(qn("xml:space"), "preserve"); el.text = text
            run._r.append(el)

    # ---------- blocks
    def title(self, kicker, title, meta):
        self.para(kicker, bold=True, color=GREEN, size=9, after=0)
        self.para(title, bold=True, color=NAVY, size=20, after=2)
        self.para(meta, color=GREY, size=9, after=8)

    def h1(self, text):
        self.doc.add_heading(text, level=1)

    def h2(self, text):
        self.doc.add_heading(text, level=2)

    def h3(self, text):
        self.doc.add_heading(text, level=3)

    def para(self, text="", bold=False, color=None, size=None, after=3, italic=False):
        p = self.doc.add_paragraph()
        p.paragraph_format.space_after = Pt(after)
        if text:
            self._rich(p, text, bold, italic, color, size)
        return p

    def _rich(self, p, text, bold=False, italic=False, color=None, size=None):
        """**bold** and `code` inside text."""
        import re
        for part in re.split(r"(\*\*[^*]+\*\*|`[^`]+`)", text):
            if not part:
                continue
            if part.startswith("**"):
                r = p.add_run(part[2:-2]); r.bold = True
            elif part.startswith("`"):
                r = p.add_run(part[1:-1]); r.font.name = "Consolas"; r.font.size = Pt(9)
                r.font.color.rgb = RGBColor(0x8A, 0x1C, 0x5B)
                if bold: r.bold = True
                continue
            else:
                r = p.add_run(part); r.bold = bold
            r.italic = italic
            if color: r.font.color.rgb = color
            if size: r.font.size = Pt(size)

    def bullets(self, items, numbered=False):
        style = "List Number" if numbered else "List Bullet"
        for item in items:
            p = self.doc.add_paragraph(style=style)
            p.paragraph_format.space_after = Pt(1)
            if isinstance(item, tuple):
                lead, text = item
                if lead:
                    p.add_run(lead).bold = True
                self._rich(p, text)
            else:
                self._rich(p, item)

    def steps(self, items):
        """Numbered steps that restart at 1 (plain paragraphs, so numbering never continues across lists)."""
        for i, text in enumerate(items, 1):
            p = self.doc.add_paragraph()
            p.paragraph_format.space_after = Pt(2)
            p.paragraph_format.left_indent = Cm(0.7)
            p.paragraph_format.first_line_indent = Cm(-0.7)
            r = p.add_run(f"{i}.\t"); r.bold = True; r.font.color.rgb = GREEN
            self._rich(p, text)

    def code(self, text):
        t = self.doc.add_table(rows=1, cols=1)
        t.alignment = WD_TABLE_ALIGNMENT.CENTER
        c = t.rows[0].cells[0]
        self._shade(c, "F4F3FA")
        c.width = Cm(WIDTH)
        p = c.paragraphs[0]
        r = p.add_run(text)
        r.font.name, r.font.size = "Consolas", Pt(8.5)
        self.para(after=2)

    def callout(self, text, fill="FFF6E0", lead="Note: "):
        t = self.doc.add_table(rows=1, cols=1)
        c = t.rows[0].cells[0]
        self._shade(c, fill)
        c.width = Cm(WIDTH)
        p = c.paragraphs[0]
        p.add_run(lead).bold = True
        self._rich(p, text)
        self.para(after=2)

    def table(self, headers, rows, widths, size=9, status_col=None):
        t = self.doc.add_table(rows=1, cols=len(headers))
        t.style = "Table Grid"
        t.alignment = WD_TABLE_ALIGNMENT.CENTER
        for i, h in enumerate(headers):
            c = t.rows[0].cells[i]
            r = c.paragraphs[0].add_run(h)
            r.bold, r.font.size, r.font.color.rgb = True, Pt(size), RGBColor(0xFF, 0xFF, 0xFF)
            self._shade(c, "0A0045")
        for ri, row in enumerate(rows):
            cells = t.add_row().cells
            for i, v in enumerate(row):
                p = cells[i].paragraphs[0]
                self._rich(p, str(v), bold=(i == 0), size=size)
                if status_col is not None and i == status_col and v in STATUS_FILL:
                    self._shade(cells[i], STATUS_FILL[v])
                elif ri % 2 == 1:
                    self._shade(cells[i], "F4F3FA")
        for row in t.rows:
            for i, w in enumerate(widths):
                row.cells[i].width = Cm(w)
        self.para(after=2)

    def image(self, path, caption=None, width=WIDTH):
        self.doc.add_picture(path, width=Cm(width))
        self.doc.paragraphs[-1].alignment = WD_ALIGN_PARAGRAPH.CENTER
        if caption:
            self.para(caption, italic=True, color=GREY, size=8.5, after=6)

    def page_break(self):
        self.doc.add_paragraph().add_run().add_break(WD_BREAK.PAGE)

    def save(self, path):
        self.doc.save(path)
        print("saved", path)

    @staticmethod
    def _shade(cell, fill):
        pr = cell._tc.get_or_add_tcPr()
        shd = OxmlElement("w:shd")
        shd.set(qn("w:val"), "clear"); shd.set(qn("w:color"), "auto"); shd.set(qn("w:fill"), fill)
        pr.append(shd)
