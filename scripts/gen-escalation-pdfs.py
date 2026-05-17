#!/usr/bin/env python3
"""
Generate 11 escalation-ceiling PDFs for the May 12 Palm Coast DFF batch.
Tier 1 = counter-offer framing.  Tier 2 = best-and-final / walk-letter.
"""

import os, textwrap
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

# ── Lead data ────────────────────────────────────────────────────────
# Comps chosen by acreage-proximity from the May 12 comp CSVs

LEADS = [
    # ── TIER 1: Counter-offer ────────────────────────────────────────
    {
        "name": "Joseph Carelli",
        "refcode": "LM-DFF-2197",
        "address": "26 Louisville Dr",
        "city_state_zip": "Palm Coast, FL 32137",
        "acres": "0.264",
        "ceiling": 68338,
        "their_ask": 72000,
        "tier": 1,
        "comps": [
            ("12 Fayy Ln, Palm Coast", "Apr 10, 2026", 73000, "0.266 ac"),
            ("98 Lee Dr, Palm Coast", "May 3, 2026", 73000, "0.258 ac"),
            ("30 Bannerwood Ln, Palm Coast", "Apr 28, 2026", 67500, "0.287 ac"),
        ],
        "body": (
            "Mr. Carelli, we appreciate you sharing your range. "
            "We have gone back through the numbers one more time and this letter "
            "represents our absolute best cash offer for your property at "
            "26 Louisville Dr. We are a direct buyer, not a wholesaler, "
            "and this price is backed by what similar lots in Palm Coast "
            "have actually sold for in the last 60 days."
        ),
        "ps": (
            "P.S. This is the top of our range. If the number works, "
            "we can have a contract to you this week and close in 14 days. "
            "Text or call any time."
        ),
    },
    {
        "name": "Abdollah Gilani",
        "refcode": "LM-DFF-2355",
        "address": "1 Senorita Pl",
        "city_state_zip": "Palm Coast, FL 32164",
        "acres": "0.287",
        "ceiling": 69699,
        "their_ask": 75000,
        "tier": 1,
        "comps": [
            ("91 Palmwood Dr, Palm Coast", "Apr 2026", 60000, "0.245 ac"),
            ("47 Radcliffe Dr, Palm Coast", "Apr 2026", 63000, "0.234 ac"),
            ("88 Kalamazoo Trl, Palm Coast", "Apr 2026", 63500, "0.230 ac"),
        ],
        "body": (
            "Mr. Gilani, thank you for staying in the conversation. "
            "We hear your $75,000 number and respect it. Below is our "
            "absolute best cash price for 1 Senorita Pl. It is based "
            "strictly on what comparable vacant lots in the 32164 zip code "
            "have closed for recently. We are not a wholesaler and we are "
            "not trying to lowball you. This is the math."
        ),
        "ps": (
            "P.S. At this price we cover all standard closing costs and can "
            "close in as few as 14 days. No agents, no commissions on your side."
        ),
    },
    {
        "name": "Peter Berberabe",
        "refcode": "LM-DFF-0232",
        "address": "59 Forest Hill Dr",
        "city_state_zip": "Palm Coast, FL 32137",
        "acres": "0.366",
        "ceiling": 92500,
        "their_ask": 100000,
        "tier": 1,
        "comps": [
            ("21 Flemingwood Ln, Palm Coast", "Apr 11, 2026", 70000, "0.352 ac"),
            ("160 Laramie Dr, Palm Coast", "Apr 30, 2026", 75000, "0.344 ac"),
            ("24 Lysander Ln, Palm Coast", "Apr 22, 2026", 73500, "0.322 ac"),
        ],
        "body": (
            "Mr. Berberabe, your lot on Forest Hill Dr is the largest parcel "
            "in this batch and we have given it a hard second look. "
            "At 0.366 acres it commands more value than the standard quarter-acre "
            "lots around it, and our revised offer reflects that. "
            "This is our absolute ceiling, supported by recent sales of "
            "comparable oversized lots in Palm Coast shown below."
        ),
        "ps": (
            "P.S. We buy direct. No wholesaler markup, no agent commissions. "
            "We pay standard closing costs and can close in 14-21 days. "
            "This offer stands for 30 days."
        ),
    },
    {
        "name": "John Chang",
        "refcode": "LM-DFF-2158",
        "address": "6 Linda Pl",
        "city_state_zip": "Palm Coast, FL 32137",
        "acres": "0.247",
        "ceiling": 64691,
        "their_ask": 75000,
        "tier": 1,
        "comps": [
            ("4 Buffalo Plains Ln, Palm Coast", "May 8, 2026", 65000, "0.232 ac"),
            ("98 Lee Dr, Palm Coast", "May 3, 2026", 73000, "0.258 ac"),
            ("12 Fayy Ln, Palm Coast", "Apr 10, 2026", 73000, "0.266 ac"),
        ],
        "body": (
            "Mr. Chang, we appreciate you telling us where you stand. "
            "We have run the comps one more time for 6 Linda Pl and this "
            "letter represents our absolute best cash offer. We understand "
            "there is a gap between this and your ask. The comparable sales "
            "below show where the market has been trading for similar lots "
            "in your area over the past 60 days."
        ),
        "ps": (
            "P.S. If the timing changes or you decide a fast, certain close "
            "makes sense, this offer is good for 30 days. Just call or text."
        ),
    },
    {
        "name": "Lam Nguyen",
        "refcode": "LM-DFF-2135",
        "address": "5 Langdon Dr",
        "city_state_zip": "Palm Coast, FL 32137",
        "acres": "0.232",
        "ceiling": 61097,
        "their_ask": 75000,
        "tier": 1,
        "comps": [
            ("4 Buffalo Plains Ln, Palm Coast", "May 8, 2026", 65000, "0.232 ac"),
            ("47 Louisiana Dr, Palm Coast", "May 1, 2026", 70500, "0.232 ac"),
            ("3 Lansing Ln, Palm Coast", "Mar 28, 2026", 66000, "0.230 ac"),
        ],
        "body": (
            "Mr. Nguyen, we know you have turned down offers in the $70-75K "
            "range before, and we respect that. We are not going to pretend "
            "this number is higher than those. What we can offer is certainty: "
            "a direct cash purchase, no financing contingencies, close in "
            "14 days. Below are recent closed sales for lots virtually identical "
            "to yours at 5 Langdon Dr."
        ),
        "ps": (
            "P.S. We are a direct buyer. This is our ceiling, not a starting "
            "point. If your situation changes, we are here."
        ),
    },
    {
        "name": "Daniel Plesac",
        "refcode": "LM-DFF-0214",
        "address": "34 Fortune Ln",
        "city_state_zip": "Palm Coast, FL 32137",
        "acres": "0.230",
        "ceiling": 61144,
        "their_ask": 85000,
        "tier": 1,
        "comps": [
            ("6 Bronson Ln, Palm Coast", "Apr 24, 2026", 63000, "0.230 ac"),
            ("3 Lansing Ln, Palm Coast", "Mar 28, 2026", 66000, "0.230 ac"),
            ("68 Lake Success Dr, Palm Coast", "Apr 30, 2026", 67000, "0.230 ac"),
        ],
        "body": (
            "Mr. Plesac, to answer your question directly: no, we cannot "
            "reach $85,000. We wish we could. The market data for 0.23-acre "
            "lots in Palm Coast 32137 does not support that price. "
            "Below are three recent sales of lots that are the same size as "
            "yours at 34 Fortune Ln. Our offer of $61,144 is "
            "the absolute maximum we can pay and still make the deal work. "
            "It is cash, with no contingencies."
        ),
        "ps": (
            "P.S. We pay all standard closing costs. No agent commissions. "
            "Close in as few as 14 days. This is a standing offer for 30 days."
        ),
    },
    {
        "name": "Nikolay Polyashov",
        "refcode": "LM-DFF-2752",
        "address": "38 Kathleen Trl",
        "city_state_zip": "Palm Coast, FL 32164",
        "acres": "0.232",
        "ceiling": 57574,
        "their_ask": 73000,
        "tier": 1,
        "comps": [
            ("13 Phoenix Ln, Palm Coast", "Apr 2026", 61000, "0.231 ac"),
            ("47 Radcliffe Dr, Palm Coast", "Apr 2026", 63000, "0.234 ac"),
            ("87 Pheasant Dr, Palm Coast", "Apr 2026", 58000, "0.230 ac"),
        ],
        "body": (
            "Mr. Polyashov, thank you for your response. We have reviewed "
            "the comparable sales for lots in the 32164 area and this letter "
            "contains our absolute best cash offer for 38 Kathleen Trl. "
            "The numbers below show what similar lots have recently sold for. "
            "We are a direct buyer, not a middleman."
        ),
        "ps": (
            "P.S. Cash deal, no financing delays, close in 14 days. "
            "If you decide to sell, we are ready to move."
        ),
    },
    {
        "name": "Josefina Fidel",
        "refcode": "LM-DFF-1275",
        "address": "29 Poppy Ln",
        "city_state_zip": "Palm Coast, FL 32164",
        "acres": "0.230",
        "ceiling": 57645,
        "their_ask": 78000,
        "tier": 1,
        "comps": [
            ("87 Pheasant Dr, Palm Coast", "Apr 2026", 58000, "0.230 ac"),
            ("32 Westrock Ln, Palm Coast", "Apr 2026", 59000, "0.230 ac"),
            ("73 Ryecliffe Dr, Palm Coast", "Apr 2026", 60000, "0.230 ac"),
        ],
        "body": (
            "Ms. Fidel, we want to be upfront about exactly what this offer "
            "means. Our price of $57,645 is NET to you at closing. That means "
            "any outstanding property tax balances, municipal liens, or past-due "
            "assessments on the parcel are the seller's responsibility to clear "
            "before or at closing. We pay standard closing costs (title search, "
            "recording fees, doc stamps). The comparable sales below are for "
            "lots identical in size to yours at 29 Poppy Ln."
        ),
        "ps": (
            "P.S. The offer price is what you walk away with. Back taxes "
            "and any outstanding bills are settled from your side, not ours. "
            "No surprises at the closing table."
        ),
    },

    # ── TIER 2: Best-and-final / walk-letter ─────────────────────────
    {
        "name": "Lisaann Martin",
        "refcode": "LM-DFF-0276",
        "address": "19 Freeport Ln",
        "city_state_zip": "Palm Coast, FL 32137",
        "acres": "0.231",
        "ceiling": 61370,
        "their_ask": 100000,
        "tier": 2,
        "route_via": "Amy Taylor, Licensed Real Estate Agent\nPhone: +1 (518) 630-1516",
        "comps": [
            ("6 Bronson Ln, Palm Coast", "Apr 24, 2026", 63000, "0.230 ac"),
            ("3 Lansing Ln, Palm Coast", "Mar 28, 2026", 66000, "0.230 ac"),
            ("68 Lake Success Dr, Palm Coast", "Apr 30, 2026", 67000, "0.230 ac"),
        ],
        "body": (
            "Ms. Martin (via Amy Taylor, agent of record), we genuinely like "
            "the lot at 19 Freeport Ln. We have studied the comparable sales "
            "carefully. This letter represents our absolute best and final "
            "cash offer. We understand this is well below your asking price "
            "and we do not expect you to accept it today. But the data below "
            "reflects where the market is trading for 0.23-acre lots in "
            "Palm Coast 32137. If your plans change, this is a standing offer."
        ),
        "ps": (
            "P.S. Amy, if your client's situation changes down the road, "
            "we would be glad to revisit. This offer stands."
        ),
    },
    {
        "name": "Elsa Gonzalez",
        "refcode": "LM-DFF-2567",
        "address": "12 Slumberland Path",
        "city_state_zip": "Palm Coast, FL 32164",
        "acres": "0.232",
        "ceiling": 57774,
        "their_ask": 75000,
        "tier": 2,
        "comps": [
            ("13 Phoenix Ln, Palm Coast", "Apr 2026", 61000, "0.231 ac"),
            ("47 Radcliffe Dr, Palm Coast", "Apr 2026", 63000, "0.234 ac"),
            ("88 Kalamazoo Trl, Palm Coast", "Apr 2026", 63500, "0.230 ac"),
        ],
        "body": (
            "Ms. Gonzalez, we hear you and we respect your $75,000 number. "
            "We are not going to counter back and forth. This letter is our "
            "best and final offer for 12 Slumberland Path, based on the "
            "recent comparable sales shown below. We genuinely like your "
            "property. If this price does not work for you today, we "
            "understand completely. This is a standing offer if your plans "
            "change down the line."
        ),
        "ps": (
            "P.S. No pressure, no follow-up calls unless you want them. "
            "If you ever decide to sell, call us at (321) 392-7803."
        ),
    },
    {
        "name": "Julio Lara",
        "refcode": "LM-DFF-1842",
        "address": "32 Edgewater Dr",
        "city_state_zip": "Palm Coast, FL 32164",
        "acres": "0.230",
        "ceiling": 60045,
        "their_ask": 100000,
        "tier": 2,
        "comps": [
            ("87 Pheasant Dr, Palm Coast", "Apr 2026", 58000, "0.230 ac"),
            ("32 Westrock Ln, Palm Coast", "Apr 2026", 59000, "0.230 ac"),
            ("40 Red Mill Dr, Palm Coast", "Apr 2026", 61000, "0.230 ac"),
        ],
        "body": (
            "Mr. Lara, we understand 32 Edgewater Dr is family land and "
            "you are in no rush. We respect that completely. This letter is "
            "not pressure to sell. It is simply our best and final number "
            "based on recent comparable sales in the area. We genuinely like "
            "the property. If a day comes when selling makes sense for your "
            "family, this is a standing offer and we can close quickly."
        ),
        "ps": (
            "P.S. No expiration on this one. When and if the time is right "
            "for your family, give us a call. We will still be here."
        ),
    },
]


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

    # ── Route-via note (Tier 2 realtor) ──────────────────────────
    if lead.get("route_via"):
        elements.append(Spacer(1, 4))
        sty_route = ParagraphStyle(
            "Route", parent=sty_body,
            fontName="Helvetica-Oblique", fontSize=9, textColor=GREY
        )
        for line in lead["route_via"].split("\n"):
            elements.append(Paragraph(f"c/o {line}" if "Amy" in line else line, sty_route))

    elements.append(Spacer(1, 8))

    # ── Tier label ───────────────────────────────────────────────
    if lead["tier"] == 1:
        tier_label = "REVISED CASH OFFER — OUR ABSOLUTE BEST"
    else:
        tier_label = "BEST AND FINAL CASH OFFER — STANDING OFFER"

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
    if lead["refcode"] == "LM-DFF-1275":  # Fidel: NET emphasis
        bullets.append(
            "<b>This price is NET to you.</b> Any outstanding property taxes, "
            "liens, or assessments are seller's responsibility to clear."
        )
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

    # ── CTA ──────────────────────────────────────────────────────
    if lead["tier"] == 1:
        cta_text = (
            f"Ready to move forward? Call or text us at {PHONE} "
            f"or email {EMAIL}. Reference code: {refcode}."
        )
    else:
        cta_text = (
            f"This is a standing offer. When you are ready, call or text {PHONE} "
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
    paths = []
    for lead in LEADS:
        p = build_pdf(lead)
        paths.append(p)
        print(f"  [OK] {os.path.basename(p)}")

    print(f"\n  {len(paths)} PDFs written to {OUT_DIR}/")
