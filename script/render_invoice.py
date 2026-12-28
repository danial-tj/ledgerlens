"""Read a frozen draft from stdin. Write only PDF bytes to stdout."""
import json
import sys
from decimal import Decimal
from pathlib import Path
from xml.sax.saxutils import escape

from reportlab.lib import colors
from reportlab.lib.enums import TA_RIGHT
from reportlab.lib.pagesizes import letter
from reportlab.lib.styles import ParagraphStyle
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import SimpleDocTemplate, Spacer, Table, TableStyle, Paragraph

data = json.load(sys.stdin)
fonts = Path(__file__).resolve().parent / "fonts"
for name, file in [("Inter", "Inter_400Regular"), ("Medium", "Inter_600SemiBold"),
                   ("Newsreader", "Newsreader_500Medium")]:
    pdfmetrics.registerFont(TTFont(name, str(fonts / (file + ".ttf"))))
ink, navy, blue, soft = "#172640", "#00175a", "#006fcf", "#52627a"
rule = colors.HexColor("#DCE4EF")


def money(cents):
    return f"${Decimal(cents) / 100:,.2f}"


def p(value, size=10, color=ink, bold=False, right=False, display=False):
    clean = "".join(c for c in str(value) if c.isprintable() or c in "\n\t")
    font = "Newsreader" if display else ("Medium" if bold else "Inter")
    style = ParagraphStyle("line", fontName=font, fontSize=size, leading=size * (1.12 if display else 1.52),
                           textColor=colors.toColor(color), alignment=TA_RIGHT if right else 0)
    return Paragraph(escape(clean), style)


def mark(canvas):
    # Vector outlines in the same 36-unit coordinate system as mark.svg.
    canvas.saveState()
    canvas.translate(48, 762)
    canvas.scale(.56, -.56)
    canvas.setFillColor(colors.HexColor(blue))
    path = canvas.beginPath()
    path.moveTo(2, 7)
    path.lineTo(10, 3)
    path.lineTo(10, 22)
    path.curveTo(10, 26.2, 12.7, 28.8, 17, 28.8)
    path.lineTo(28, 28.8)
    path.lineTo(24.5, 34.8)
    path.lineTo(15, 34.8)
    path.curveTo(6.9, 34.8, 2, 30, 2, 22)
    path.close()
    path.moveTo(13.5, 5)
    path.lineTo(21.5, 1)
    path.lineTo(21.5, 16.5)
    path.curveTo(21.5, 18.4, 22.4, 19.3, 24.4, 19.3)
    path.lineTo(35, 19.3)
    path.lineTo(31.3, 25.5)
    path.lineTo(19.3, 25.5)
    path.curveTo(15.4, 25.5, 13.5, 23.2, 13.5, 19.4)
    path.close()
    path.moveTo(25, 15.5)
    path.lineTo(25, 5)
    path.lineTo(33.2, 5)
    path.curveTo(33.2, 11.3, 29.9, 15.5, 25, 15.5)
    path.close()
    canvas.drawPath(path, fill=1, stroke=0)
    canvas.restoreState()


def page(canvas, doc):
    canvas.saveState()
    mark(canvas)
    canvas.setFont("Newsreader", 18)
    canvas.setFillColor(colors.HexColor(navy))
    canvas.drawString(74, 746, "LedgerLens")
    canvas.setFillColor(colors.HexColor(soft))
    canvas.setFont("Inter", 9)
    canvas.drawRightString(564, 748, f'Draft #{data["id"]:04d}    /    Version {data["version"]}')
    canvas.setStrokeColor(rule)
    canvas.setLineWidth(.6)
    canvas.line(48, 724, 564, 724)
    canvas.line(48, 64, 564, 64)
    canvas.drawString(48, 43, "For review only. All times in UTC. No tax applied.")
    canvas.drawRightString(564, 43, f"Page {doc.page}")
    canvas.restoreState()


doc = SimpleDocTemplate(sys.stdout.buffer, pagesize=letter, leftMargin=42, rightMargin=42,
    topMargin=93, bottomMargin=76, invariant=1, title="LedgerLens | Invoice draft", author="LedgerLens")
story = [p("Invoice draft", 32, navy, display=True), Spacer(1, 4),
         p(data["workspace"] + "   ·   " + data["created"], 10, soft), Spacer(1, 31),
         p("Client", 9, soft), Spacer(1, 3), p(data["client"], 14, ink, True),
         p(data["matter"] + "   ·   " + data["reference"], 10, soft), Spacer(1, 22)]
rows = [[p(name, 9, soft, True, i > 0) for i, name in
         enumerate(["Service", "Duration", "Rate / hr", "Amount"])]]
for line in data["lines"]:
    start = line["started_at"].replace("T", " ")[:19]
    seconds = line["duration_seconds"]
    duration = f"{seconds // 3600}:{seconds // 60 % 60:02d}:{seconds % 60:02d}"
    rows.append([[p(line["note"], 10, ink, True), p(start + "   ·   " + line["timekeeper"], 8, soft)],
                 p(duration, 9, ink, right=True), p(money(line["hourly_rate_cents"]), 9, ink, right=True),
                 p(money(line["amount_cents"]), 9, ink, True, True)])
table = Table(rows, colWidths=[240, 88, 92, 96], repeatRows=1)
table.setStyle(TableStyle([("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#f5f8fc")),
    ("LINEBELOW", (0, 0), (-1, -1), .5, rule),
    ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
    *[(side + "PADDING", (0, 0), (-1, -1), 11) for side in ("LEFT", "RIGHT", "TOP", "BOTTOM")]]))
story += [table, Spacer(1, 18),
          p("Total   " + data["currency"] + "   " + money(data["total_cents"]), 15, blue, True, True)]
if data["memo"]:
    story += [Spacer(1, 24), p("Reviewer memo", 10, ink, True), p(data["memo"], 10, soft)]
doc.build(story, onFirstPage=page, onLaterPages=page)
