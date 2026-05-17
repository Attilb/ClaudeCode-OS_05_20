#!/usr/bin/env python3
"""
Generate escalation-ceiling PDF for Vinko Stare (LM-DFF-2296).
WALK lead — sending MAO at escalation ceiling anyway. Firm, comp-backed.
"""

import os
from datetime import date
from reportlab.lib.pagesizes import letter
from reportlab.lib.units import inch
from reportlab.lib.colors import HexColor, white, black
from reportlab.platypus import (
    SimpleDocTemplate, Paragraph, Spacer, Table, TableStyle, HRFlowable
)
from reportlab.lib.styles import ParagraphStyle, getSampleStyleSheet
from reportlab.lib.enums import TA_LEFT, TA_CENTER, TA_RIGHT

# ── Brand constants ──────────────────────────────────────────────────
GOLD    = HexColor("#F5C000")
ORANGE  = HexColor("#F47A20")
DEEP_RED = HexColor("#D93A1B")
DARK    = HexColor("#1A1A1A")
GREY    = HexColor("#555555")
LIGHT_BG = HexColor("#FFF8E7")

COMPANY   = "The Land Mule"
ADDRESS   = "137 S. Courtenay Pkwy, Unit 411, Merritt Island, FL 32952"
PHONE     = "(321) 392-7803"
EMAIL     = "Dwight@thelandmule.com"
WEBSITE   = "thelandmule.com"
TAGLINE   = "Simple. Honest. Done Right."
PITCH     = "No Middlemen. No Wholesalers. No Runaround."
TODAY_STR = date(2026, 5, 13).strftime("%B %d, %Y")

PROJECT_ROOT = os.popen("git rev-parse --show-toplevel").read().strip()
OUT_DIR = os.path.join(PROJECT_ROOT, "store", "pdfs")
os.makedirs(OUT_DIR, exist_ok=True)

# ── Styles ───────────────────────────────────────────────────────────
base = getSampleStyleSheet()

sty_header = ParagraphStyle(
    "Header", parent=base["Normal"],
    fontName="Helvetica-Bold", fontSize=16, textColor=DEEP_RED,
    spaceAfter=2, alignment=TA_LEFT
)
sty_subheader = ParagraphStyle(
    "SubHeader", parent=base["Normal"],
    fontName="Helvetica", fontSize=9, textColor=GREY,
    spaceAfter=6, alignment=TA_LEFT
)
sty_refcode = ParagraphStyle(
    "RefCode", parent=base["Normal"],
    fontName="Helvetica-Bold", fontSize=10, textColor=DARK,
    backColor=GOLD, borderPadding=4, alignment=TA_LEFT, spaceAfter=10
)
sty_date = ParagraphStyle(
    "Date", parent=base["Normal"],
    fontName="Helvetica", fontSize=10, textColor=DARK,
    spaceAfter=4
)
sty_addr = ParagraphStyle(
    "Addr", parent=base["Normal"],
    fontName="Helvetica", fontSize=10, textColor=DARK,
    leading=13, spaceAfter=4
)
sty_body = ParagraphStyle(
    "Body", parent=base["Normal"],
    fontName="Helvetica", fontSize=10, textColor=DARK,
    leading=14, spaceAfter=8
)
sty_body_bold = ParagraphStyle(
    "BodyBold", parent=base["Normal"],
    fontName="Helvetica-Bold", fontSize=10, textColor=DARK,
    leading=14, spaceAfter=8
)
sty_offer = ParagraphStyle(
    "Offer", parent=base["Normal"],
    fontName="Helvetica-Bold", fontSize=22, textColor=white,
    alignment=TA_CENTER, spaceAfter=6, spaceBefore=6,
    backColor=ORANGE, borderPadding=10
)
sty_comp_header = ParagraphStyle(
    "CompHeader", parent=base["Normal"],
    fontName="Helvetica-Bold", fontSize=10, textColor=DEEP_RED,
    spaceAfter=4, spaceBefore=10
)
sty_cta = ParagraphStyle(
    "CTA", parent=base["Normal"],
    fontName="Helvetica-Bold", fontSize=11, textColor=DEEP_RED,
    leading=15, spaceAfter=6, spaceBefore=10
)
sty_sig = ParagraphStyle(
    "Sig", parent=base["Normal"],
    fontName="Helvetica", fontSize=10, textColor=DARK,
    leading=13, spaceAfter=2
)
sty_footer = ParagraphStyle(
    "Footer", parent=base["Normal"],
    fontName="Helvetica", fontSize=8, textColor=GREY,
    alignment=TA_CENTER, spaceBefore=10
)
sty_tagline = ParagraphStyle(
    "Tagline", parent=base["Normal"],
    fontName="Helvetica-Bold", fontSize=9, textColor=ORANGE,
    alignment=TA_CENTER, spaceBefore=2
)
sty_ps = ParagraphStyle(
    "PS", parent=base["Normal"],
    fontName="Helvetica-Oblique", fontSize=9, textColor=GREY,
    leading=12, spaceAfter=6, spaceBefore=8
)
sty_builder = ParagraphStyle(
    "Builder", parent=base["Normal"],
    fontName="Helvetica", fontSize=9, textColor=GREY,
    leading=12, spaceAfter=2
)

# ── Lead data ────────────────────────────────────────────────────────

LEAD = {
    "name": "Vinko Stare",
    "refcode": "LM-DFF-2296",
    "address": "230 Underwood Trl",
    "city_state_zip": "Palm Coast, FL 32164",
    "acres": "0.23",
    "ceiling": 56791,
    "their_ask": 72000,
    "comps": [
        ("87 Pheasant Dr, Palm Coast",   "Apr 2026", 58000,  "0.23 ac"),
        ("32 Westrock Ln, Palm Coast",    "Apr 2026", 59000,  "0.23 ac"),
        ("73 Ryecliffe Dr, Palm Coast",   "Apr 2026", 60000,  "0.23 ac"),
        ("40 Red Mill Dr, Palm Coast",    "Apr 2026", 61000,  "0.23 ac"),
        ("88 Kalamazoo Trl, Palm Coast",  "Apr 2026", 63500,  "0.23 ac"),
    ],
    "body": (
        "Mr. Stare, we appreciate your time and your asking price of $72,000. "
        "We have run the comparable sales one final time for 230 Underwood Trl "
        "and this letter represents our best cash offer. We understand there is "
        "a gap between this number and yours. The five recent lot sales below show "
        "where the market is trading for 0.23-acre lots in Palm Coast 32164. "
        "Our offer is backed strictly by those numbers. We are a direct buyer, "
        "not a wholesaler, and we do not play games with pricing."
    ),
    "ps": (
        "P.S. This is the top of our range. If the number works for you, "
        "call or text Nichole at (321) 392-7803 and we can have a contract "
        "to you this week. Cash close in 14 days, no contingencies."
    ),
}


def fmt_price(n):
    return f"${n:,.0f}"


def build_pdf(lead):
    refcode = lead["refcode"]
    fname = f"{refcode}-escalation-ceiling.pdf"
    fpath = os.path.join(OUT_DIR, fname)

    doc = SimpleDocTemplate(
        fpath,
        pagesize=letter,
        leftMargin=0.75 * inch,
        rightMargin=0.75 * inch,
        topMargin=0.6 * inch,
        bottomMargin=0.6 * inch,
    )

    elements = []

    # ── Header ───────────────────────────────────────────────────
    elements.append(Paragraph(COMPANY, sty_header))
    elements.append(Paragraph(
        f"{ADDRESS} &nbsp;|&nbsp; {PHONE} &nbsp;|&nbsp; {EMAIL} &nbsp;|&nbsp; {WEBSITE}",
        sty_subheader
    ))
    elements.append(HRFlowable(
        width="100%", thickness=2, color=ORANGE,
        spaceAfter=10, spaceBefore=2
    ))

    # ── Ref code badge ───────────────────────────────────────────
    elements.append(Paragraph(f"Reference Code: {refcode}", sty_refcode))

    # ── Date ─────────────────────────────────────────────────────
    elements.append(Paragraph(TODAY_STR, sty_date))
    elements.append(Spacer(1, 4))

    # ── Recipient address ────────────────────────────────────────
    elements.append(Paragraph(lead["name"], sty_addr))
    elements.append(Paragraph(lead["address"], sty_addr))
    elements.append(Paragraph(lead["city_state_zip"], sty_addr))
    elements.append(Spacer(1, 8))

    # ── Tier label ───────────────────────────────────────────────
    tier_label = "OUR BEST CASH OFFER"
    sty_tier = ParagraphStyle(
        "TierLabel", parent=base["Normal"],
        fontName="Helvetica-Bold", fontSize=11, textColor=DEEP_RED,
        alignment=TA_LEFT, spaceAfter=8
    )
    elements.append(Paragraph(tier_label, sty_tier))

    # ── Property line ────────────────────────────────────────────
    elements.append(Paragraph(
        f"<b>Property:</b> {lead['address']}, {lead['city_state_zip']} &nbsp;|&nbsp; "
        f"<b>Lot size:</b> {lead['acres']} acres &nbsp;|&nbsp; "
        f"<b>Flagler County, FL</b>",
        sty_body
    ))

    # ── Body ─────────────────────────────────────────────────────
    elements.append(Paragraph(lead["body"], sty_body))

    # ── Offer price box ──────────────────────────────────────────
    elements.append(Paragraph(
        f"Our Offer: {fmt_price(lead['ceiling'])} CASH",
        sty_offer
    ))
    elements.append(Spacer(1, 4))

    # ── What this means ──────────────────────────────────────────
    bullets = [
        "All-cash purchase. No financing contingencies.",
        "We pay standard closing costs (title search, recording, doc stamps).",
        "Close in as few as 14 days from signed contract.",
        "No real estate agent commissions on your side.",
    ]
    for b in bullets:
        elements.append(Paragraph(f"&#x2713;&nbsp;&nbsp;{b}", sty_body))

    # ── Comp table ───────────────────────────────────────────────
    elements.append(Paragraph("Recent Comparable Sales (Flagler County)", sty_comp_header))

    comp_data = [["Address", "Sold Date", "Sold Price", "Lot Size"]]
    for c in lead["comps"]:
        comp_data.append([c[0], c[1], fmt_price(c[2]), c[3]])

    comp_table = Table(comp_data, colWidths=[2.8*inch, 1.3*inch, 1.1*inch, 1.0*inch])
    comp_table.setStyle(TableStyle([
        ("BACKGROUND",    (0, 0), (-1, 0), ORANGE),
        ("TEXTCOLOR",     (0, 0), (-1, 0), white),
        ("FONTNAME",      (0, 0), (-1, 0), "Helvetica-Bold"),
        ("FONTSIZE",      (0, 0), (-1, -1), 9),
        ("FONTNAME",      (0, 1), (-1, -1), "Helvetica"),
        ("TEXTCOLOR",     (0, 1), (-1, -1), DARK),
        ("ALIGN",         (2, 0), (2, -1), "RIGHT"),
        ("ALIGN",         (3, 0), (3, -1), "CENTER"),
        ("ROWBACKGROUNDS", (0, 1), (-1, -1), [white, LIGHT_BG]),
        ("GRID",          (0, 0), (-1, -1), 0.5, HexColor("#DDDDDD")),
        ("TOPPADDING",    (0, 0), (-1, -1), 4),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 4),
    ]))
    elements.append(comp_table)
    elements.append(Spacer(1, 4))

    elements.append(Paragraph(
        "<i>Source: Flagler County recorded deed transfers, 60-day lookback. "
        "Vacant residential lots, similar size and zoning.</i>",
        ParagraphStyle("CompNote", parent=sty_body, fontSize=8, textColor=GREY)
    ))

    # ── Builder activity note ────────────────────────────────────
    elements.append(Spacer(1, 2))
    elements.append(Paragraph(
        "<i>Active builders in area: Seagate Homes, Adams Homes, "
        "D.R. Horton/Lennar, Meritage Homes</i>",
        ParagraphStyle("BuilderNote", parent=sty_body, fontSize=8, textColor=GREY)
    ))

    # ── CTA ──────────────────────────────────────────────────────
    cta_text = (
        f"Interested? Call or text Nichole at {PHONE} "
        f"or email {EMAIL}. Reference code: {refcode}."
    )
    elements.append(Paragraph(cta_text, sty_cta))

    # ── Signature ────────────────────────────────────────────────
    elements.append(Spacer(1, 12))
    elements.append(Paragraph("Dwight Dillman", ParagraphStyle(
        "SigName", parent=sty_sig, fontName="Helvetica-Bold", fontSize=11
    )))
    elements.append(Paragraph("Founder, The Land Mule", sty_sig))
    elements.append(Paragraph(f"{PHONE} &nbsp;|&nbsp; {EMAIL}", sty_sig))

    # ── P.S. ─────────────────────────────────────────────────────
    elements.append(Paragraph(lead["ps"], sty_ps))

    # ── Footer ───────────────────────────────────────────────────
    elements.append(HRFlowable(
        width="100%", thickness=1, color=GOLD,
        spaceAfter=4, spaceBefore=8
    ))
    elements.append(Paragraph(
        f"{COMPANY} &nbsp;|&nbsp; {ADDRESS} &nbsp;|&nbsp; {PHONE}",
        sty_footer
    ))
    elements.append(Paragraph(f'"{TAGLINE}"', sty_tagline))
    elements.append(Paragraph(PITCH, ParagraphStyle(
        "Pitch", parent=sty_footer, fontName="Helvetica-Oblique", fontSize=7.5
    )))

    doc.build(elements)
    return fpath


# ── Main ─────────────────────────────────────────────────────────────
if __name__ == "__main__":
    p = build_pdf(LEAD)
    print(f"  [OK] {os.path.basename(p)}")
    print(f"  Written to {p}")
