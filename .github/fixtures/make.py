"""Builds sample bank statements for the importer test (run on the macOS runner's simulator).
python3 .github/fixtures/make.py  →  writes the files next to this script and expected.json"""
import json, os, io, datetime
from reportlab.pdfgen import canvas
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
import arabic_reshaper
from bidi.algorithm import get_display
from openpyxl import Workbook

HERE = os.path.dirname(os.path.abspath(__file__))
pdfmetrics.registerFont(TTFont('DejaVu', '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'))
expected = {}
def money(v): return f"{v:,.2f}"
def ar(t): return get_display(arabic_reshaper.reshape(t))

# 1. QNB-like: Date | Value Date | Description (two lines) | Debit | Credit | Balance, two pages
qnb = [("01/10/2026","01/10/2026",["SALARY CREDIT - SEP 2026"],None,22500),
       ("02/10/2026","03/10/2026",["POS PURCHASE CARREFOUR CITY CENTER","DOHA QA XXXX1234"],312.75,None),
       ("03/10/2026","03/10/2026",["APPLE.COM/BILL CORK IE"],3.99,None),
       ("05/10/2026","05/10/2026",["ATM WITHDRAWAL QNB WEST BAY"],500,None),
       ("07/10/2026","08/10/2026",["POS PURCHASE NOVO CINEMAS","DOHA QA XXXX1234"],135,None),
       ("09/10/2026","09/10/2026",["REFUND AMAZON.AE"],None,89),
       ("10/10/2026","11/10/2026",["ZARA MADRID ES","EUR 79.95 RATE 4.2675"],341.18,None),
       ("12/10/2026","12/10/2026",["OOREDOO BILL PAYMENT"],349,None),
       ("14/10/2026","14/10/2026",["TALABAT DOHA XXXX1234"],58.5,None),
       ("15/10/2026","16/10/2026",["IKEA DOHA FESTIVAL CITY"],1240,None),
       ("18/10/2026","18/10/2026",["TRANSFER TO MOHAMMED ALI","REF 99812733"],2000,None),
       ("20/10/2026","20/10/2026",["WOQOD AL SADD PS"],180,None),
       ("22/10/2026","22/10/2026",["CASH DEPOSIT CDM"],None,1000),
       ("25/10/2026","26/10/2026",["LULU HYPERMARKET GHARAFA"],427.30,None)]
def iso(d):
    d=d.replace('-','/'); a,b,c=d.split('/'); c=int(c); c = c+2000 if c<100 else c
    return f"{c:04d}-{int(b):02d}-{int(a):02d}"

def qnb_pdf(path_or_buf, pages_rows=(8,6)):
    c = canvas.Canvas(path_or_buf, pagesize=(595,842))
    bal = 9480.25; xs=[30,92,154,360,430,500]; i=0; total_pages=len(pages_rows)
    for pno,count in enumerate(pages_rows):
        c.setFont('Helvetica-Bold',14); c.drawString(30,812,"QNB - Qatar National Bank")
        c.setFont('Helvetica',8.5); c.drawString(30,792,"Statement of Account  -  Current Account 0012-345678-001")
        c.drawString(30,780,"Period 01/10/2026 to 31/10/2026")
        if pno==0: c.drawString(30,762,f"Opening balance  {money(9480.25)}")
        y=742; c.setFont('Helvetica-Bold',8.5)
        for k,h in enumerate(["Date","Value Date","Description","Debit","Credit","Balance"]):
            (c.drawRightString(xs[k]+60,y,h) if k>=3 else c.drawString(xs[k],y,h))
        c.setFont('Helvetica',8.5); y-=20
        for _ in range(count):
            d,vd,desc,dr,cr = qnb[i]; i+=1
            bal += (cr or 0)-(dr or 0)
            c.drawString(xs[0],y,d); c.drawString(xs[1],y,vd)
            for k,part in enumerate(desc): c.drawString(xs[2],y-11*k,part)
            if dr: c.drawRightString(xs[3]+60,y,money(dr))
            if cr: c.drawRightString(xs[4]+60,y,money(cr))
            c.drawRightString(xs[5]+60,y,money(bal))
            y -= len(desc)*11+9
        if pno==total_pages-1:
            y-=10; c.setFont('Helvetica-Bold',8.5); c.drawString(xs[2],y,"Closing balance"); c.drawRightString(xs[5]+60,y,money(bal))
            y-=14; c.drawString(xs[2],y,"Total debits"); c.drawRightString(xs[3]+60,y,money(sum(r[3] or 0 for r in qnb)))
            c.setFont('Helvetica',8.5)
        c.drawString(270,40,f"Page {pno+1} of {total_pages}")
        c.showPage()
    c.save()
qnb_pdf(os.path.join(HERE,"1_qnb.pdf"))
expected["1_qnb.pdf"] = [[iso(d), dr or cr, "D" if dr else "C", desc[0].split()[-1] if desc[0].split()[-1] not in ("CENTER","IE","BAY","2026") else desc[0].split()[1]] for d,vd,desc,dr,cr in qnb]

# locked copy (password 1234)
from pypdf import PdfReader, PdfWriter
w = PdfWriter(clone_from=PdfReader(os.path.join(HERE,"1_qnb.pdf"))); w.encrypt("1234", algorithm="AES-128")
with open(os.path.join(HERE,"7_qnb_locked.pdf"),"wb") as f: w.write(f)
expected["7_qnb_locked.pdf"] = expected["1_qnb.pdf"]

# 2. Credit card: Transaction Date | Posting Date | Description | Original Amount | Amount (QAR), CR for credits
card = [("16-Oct-2026","17-Oct-2026","NOON.COM DUBAI AE","",245.00,""),
        ("18-Oct-2026","19-Oct-2026","HOTEL DE PARIS MONACO MC","EUR 412.00",1758.21,""),
        ("18-Oct-2026","20-Oct-2026","UBER *TRIP PARIS FR","EUR 23.40",99.86,""),
        ("21-Oct-2026","21-Oct-2026","PAYMENT RECEIVED - THANK YOU","",3000.00,"CR"),
        ("22-Oct-2026","23-Oct-2026","HARRODS LONDON GB","GBP 150.00",731.40,""),
        ("25-Oct-2026","25-Oct-2026","NETFLIX.COM","",45.00,""),
        ("27-Oct-2026","28-Oct-2026","REFUND UBER *TRIP","EUR 23.40",99.86,"CR"),
        ("02-Nov-2026","03-Nov-2026","TALABAT QATAR","",64.50,""),
        ("05-Nov-2026","06-Nov-2026","ANNUAL FEE","",300.00,"")]
mon = {m:i+1 for i,m in enumerate("Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split())}
def iso2(d): a,b,y=d.split('-'); return f"{y}-{mon[b]:02d}-{int(a):02d}"
c = canvas.Canvas(os.path.join(HERE,"2_cbq_card.pdf"), pagesize=(595,842))
c.setFont('Helvetica-Bold',13); c.drawString(30,810,"Commercial Bank - Credit Card Statement")
c.setFont('Helvetica',9); c.drawString(30,792,"Card Number 4532 XXXX XXXX 7788"); c.drawString(30,780,"Statement Date 15-Nov-2026     Payment Due Date 05-Dec-2026")
c.drawString(30,768,"Previous Balance 2,950.00     Minimum Payment 150.00")
y=735; c.setFont('Helvetica-Bold',9)
for x,h in [(30,"Transaction Date"),(115,"Posting Date"),(190,"Description")]: c.drawString(x,y,h)
c.drawRightString(470,y,"Original Amount"); c.drawRightString(565,y,"Amount (QAR)")
c.setFont('Helvetica',9); y-=20
for d,p,desc,orig,amt,cr in card:
    c.drawString(30,y,d); c.drawString(115,y,p); c.drawString(190,y,desc)
    if orig: c.drawRightString(470,y,orig)
    c.drawRightString(565,y,money(amt)+(" CR" if cr else "")); y-=16
c.drawString(30,y-20,"Total new balance 1,175.15"); c.save()
expected["2_cbq_card.pdf"] = [[iso2(d), amt, "C" if cr else "D", desc.split()[0], orig] for d,p,desc,orig,amt,cr in card]

# 3. QIB-like, Arabic over English header, some Arabic descriptions (shaped, visual order)
qib = [("05/10/2026","راتب شهر سبتمبر",None,18000),("06/10/2026","شراء - لولو هايبرماركت",256.75,None),
       ("08/10/2026","POS AL MEERA MARKET",64.20,None),("11/10/2026","تحويل إلى أحمد",1500,None),
       ("13/10/2026","KAHRAMAA BILL",410,None),("15/10/2026","استرجاع - أمازون",None,120)]
c = canvas.Canvas(os.path.join(HERE,"3_qib_arabic.pdf"), pagesize=(595,842))
c.setFont('DejaVu',12); c.drawString(30,810,"Qatar Islamic Bank"); c.drawRightString(565,810,ar("مصرف قطر الإسلامي"))
c.setFont('DejaVu',8.5); c.drawRightString(565,792,ar("كشف حساب")); c.drawString(30,792,"Account Statement")
xs=[30,100,330,410,490]; heads_ar=["التاريخ","البيان","مدين","دائن","الرصيد"]; heads_en=["Date","Description","Debit","Credit","Balance"]
y=760
for k in range(5):
    if k>=2: c.drawRightString(xs[k]+70,y,ar(heads_ar[k])); c.drawRightString(xs[k]+70,y-11,heads_en[k])
    else: c.drawString(xs[k],y,ar(heads_ar[k])); c.drawString(xs[k],y-11,heads_en[k])
y-=32; bal=3250.0
c.drawString(xs[0],y,"01/10/2026"); c.drawString(xs[1],y,ar("رصيد افتتاحي")+"  Opening Balance"); c.drawRightString(xs[4]+70,y,money(bal)); y-=16
for d,desc,dr,cr in qib:
    bal += (cr or 0)-(dr or 0)
    c.drawString(xs[0],y,d)
    if any('؀'<=ch<='ۿ' for ch in desc): c.drawString(xs[1],y,ar(desc))
    else: c.drawString(xs[1],y,desc)
    if dr: c.drawRightString(xs[2]+70,y,money(dr))
    if cr: c.drawRightString(xs[3]+70,y,money(cr))
    c.drawRightString(xs[4]+70,y,money(bal)); y-=16
c.save()
expected["3_qib_arabic.pdf"] = [[iso(d), dr or cr, "D" if dr else "C", desc.split()[-1]] for d,desc,dr,cr in qib]

# 4. Doha Bank-like, Courier text lines (columns made of spaces), signed Amount column, 2-digit years
doha = [("02/10/26","POS-LULU HYPERMARKET DOHA","",-152.40),("04/10/26","CHQ PAID","000123",-2500),
        ("06/10/26","SALARY TRANSFER INWARD","",15000),("09/10/26","ATM CASH WITHDRAWAL","",-1000),
        ("11/10/26","VODAFONE QATAR BILL","",-250),("14/10/26","POS-STARBUCKS PEARL","",-28)]
c = canvas.Canvas(os.path.join(HERE,"4_doha_mono.pdf"), pagesize=(595,842))
c.setFont('Courier-Bold',11); c.drawString(30,810,"DOHA BANK Q.P.S.C.   STATEMENT OF ACCOUNT")
c.setFont('Courier',9); c.drawString(30,795,"A/C NO 0123-456789-0   CURRENCY QAR")
def row(a,b,cq,amt,bal): return f"{a:<10}{b:<34}{cq:<9}{amt:>12}{bal:>14}"
y=770; c.drawString(30,y,row("Date","Particulars","Chq No","Amount","Balance")); y-=6
c.drawString(30,y,"-"*79); y-=12
bal=8500.0; c.drawString(30,y,row("","Balance B/F","","",money(bal))); y-=12
for d,desc,cq,amt in doha:
    bal+=amt; c.drawString(30,y,row(d,desc,cq,("+" if amt>0 else "-")+money(abs(amt)),money(bal))); y-=12
c.save()
expected["4_doha_mono.pdf"] = [[iso(d), abs(amt), "C" if amt>0 else "D", desc.split()[-1]] for d,desc,cq,amt in doha]

# 5. Excel: title rows, real dates, numbers
wb = Workbook(); ws = wb.active; ws.title = "Statement"
ws.append(["Doha Bank"]); ws.append(["Account Statement 01/09/2026 - 30/09/2026"]); ws.append([])
ws.append(["Txn Date","Value Date","Narration","Withdrawals","Deposits","Balance"])
xl = [(datetime.date(2026,9,1),"SALARY",None,20000),(datetime.date(2026,9,3),"POS FAMILY FOOD CENTRE",187.25,None),
      (datetime.date(2026,9,4),"QATAR AIRWAYS DOHA",3450,None),(datetime.date(2026,9,10),"MOBILE TRANSFER TO SARA",600,None),
      (datetime.date(2026,9,15),"REFUND QATAR AIRWAYS",None,3450),(datetime.date(2026,9,20),"SPOTIFY",19.99,None)]
bal=5000.0
for d,desc,wd,dp in xl:
    bal = round(bal+(dp or 0)-(wd or 0),2); ws.append([d,d,desc,wd,dp,bal])
for r in ws.iter_rows(min_row=5):
    r[0].number_format = r[1].number_format = "dd/mm/yyyy"
wb.save(os.path.join(HERE,"5_statement.xlsx"))
expected["5_statement.xlsx"] = [[d.isoformat(), wd or dp, "D" if wd else "C", desc.split()[-1]] for d,desc,wd,dp in xl]

# 6. CSV with preamble, quoted amounts, posting + transaction dates
cs = [("03/11/2026","02/11/2026","POS AL JAZIRA SUPERMARKET, DOHA",95.50,None),("06/11/2026","05/11/2026","UBER *TRIP HELP.UBER.COM",32.00,None),
      ("07/11/2026","07/11/2026","INTEREST CREDIT",None,12.35),("10/11/2026","10/11/2026","DOHA FESTIVAL CITY - H&M",389.00,None),
      ("12/11/2026","12/11/2026","TRANSFER FROM KHALID",None,750.00)]
lines=["Account Number,0012-345678-001","Statement Period,01/11/2026 to 30/11/2026","Posting Date,Transaction Date,Description,Debit Amount,Credit Amount,Running Balance"]
bal=11000.0
for p,t,desc,dr,cr in cs:
    bal=round(bal+(cr or 0)-(dr or 0),2)
    lines.append(f'{p},{t},"{desc}",{"" if dr is None else chr(34)+money(dr)+chr(34)},{"" if cr is None else chr(34)+money(cr)+chr(34)},"{money(bal)}"')
open(os.path.join(HERE,"6_statement.csv"),"w").write("\r\n".join(lines)+"\r\n")
expected["6_statement.csv"] = [[iso(t), dr or cr, "D" if dr else "C", desc.split()[-1]] for p,t,desc,dr,cr in cs]

# 8. Scanned: page 1 of the QNB statement as a picture only
import pypdfium2 as pdfium
pdf = pdfium.PdfDocument(os.path.join(HERE,"1_qnb.pdf"))
img = pdf[0].render(scale=200/72).to_pil().convert("L")
buf = io.BytesIO(); img.save(buf, format="JPEG", quality=70); buf.seek(0)
from reportlab.lib.utils import ImageReader
c = canvas.Canvas(os.path.join(HERE,"8_qnb_scan.pdf"), pagesize=(595,842)); c.drawImage(ImageReader(buf),0,0,595,842); c.save()
expected["8_qnb_scan.pdf"] = expected["1_qnb.pdf"][:8]

# 9. Arabic table laid out right to left, Arabic-Indic digits
def ind(t): return t.translate(str.maketrans("0123456789,.","٠١٢٣٤٥٦٧٨٩٬٫"))
rtl = [("01/11/2026","مشتريات - كارفور",230.50,None),("03/11/2026","سحب نقدي - صراف آلي",400,None),
       ("05/11/2026","حوالة واردة",None,2000),("08/11/2026","اشتراك نتفليكس",45,None)]
c = canvas.Canvas(os.path.join(HERE,"9_rtl_arabic.pdf"), pagesize=(595,842))
c.setFont('DejaVu',13); c.drawRightString(565,810,ar("مصرف الريان - كشف حساب"))
c.setFont('DejaVu',9); xs_r=[565,480,260,180,100]
y=770
for k,h in enumerate(["التاريخ","البيان","مدين","دائن","الرصيد"]): c.drawRightString(xs_r[k],y,ar(h))
y-=20; bal=5000.0
c.drawRightString(xs_r[1],y,ar("الرصيد الافتتاحي")); c.drawRightString(xs_r[4],y,ind(money(bal))); y-=16
for d,desc,dr,cr in rtl:
    bal += (cr or 0)-(dr or 0)
    c.drawRightString(xs_r[0],y,ind(d)); c.drawRightString(xs_r[1],y,ar(desc))
    if dr: c.drawRightString(xs_r[2],y,ind(money(dr)))
    if cr: c.drawRightString(xs_r[3],y,ind(money(cr)))
    c.drawRightString(xs_r[4],y,ind(money(bal))); y-=16
c.save()
expected["9_rtl_arabic.pdf"] = [[iso(d), dr or cr, "D" if dr else "C", desc.split()[-1]] for d,desc,dr,cr in rtl]

# 10. Arabic CSV with a BOM, one signed amount column, ISO dates
arcsv = [("2026-11-02","شراء - طلبات",-58.00),("2026-11-04","راتب",10000.00),("2026-11-06","فاتورة كهرماء",-310.25)]
bal=2000.0; out=["\ufeffالتاريخ,الوصف,المبلغ,الرصيد"]
for d,desc,amt in arcsv:
    bal=round(bal+amt,2); out.append(f'{d},"{desc}",' + (f'"{money(amt)}"' if amt>0 else f'{amt:.2f}') + f',"{money(bal)}"')
open(os.path.join(HERE,"10_arabic.csv"),"w",encoding="utf-8").write("\n".join(out)+"\n")
expected["10_arabic.csv"] = [[d, abs(a), "C" if a>0 else "D", desc.split()[-1]] for d,desc,a in arcsv]

json.dump(expected, open(os.path.join(HERE,"expected.json"),"w"), ensure_ascii=False, indent=0)
print("ok", sorted(expected))

# Receipts: drawn like thermal-printer slips, slightly rotated and noisy like a phone photo
from PIL import Image, ImageDraw, ImageFont, ImageFilter
import random
random.seed(7)
mono = '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf'; monob = '/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf'
sans = '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'; sansb = '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'
def receipt(name, lines, width=560, rot=1.2):
    # lines: (left, right, size, bold, center)
    H = 60 + sum(int(l[2]*1.55) for l in lines)
    im = Image.new('L', (width, H), 250); d = ImageDraw.Draw(im); y = 30
    for left, right, size, bold, center in lines:
        f = ImageFont.truetype((monob if bold else mono) if not any('؀' <= ch <= 'ۿ' for ch in left+right) else (sansb if bold else sans), size)
        L, R = left, right      # Pillow with raqm shapes and orders Arabic itself
        if center:
            w = d.textlength(L, font=f); d.text(((width-w)/2, y), L, font=f, fill=25)
        else:
            d.text((28, y), L, font=f, fill=25)
            if R: d.text((width-28-d.textlength(R, font=f), y), R, font=f, fill=25)
        y += int(size*1.55)
    bg = Image.new('L', (width+120, H+120), 120); bg.paste(im, (60, 60))
    bg = bg.rotate(rot, resample=Image.BICUBIC, fillcolor=120, expand=False).filter(ImageFilter.GaussianBlur(0.6))
    px = bg.load()
    for _ in range(bg.width*bg.height//40):
        x, yy = random.randrange(bg.width), random.randrange(bg.height); px[x, yy] = max(0, min(255, px[x, yy] + random.randint(-40, 40)))
    bg.convert('RGB').save(os.path.join(HERE, name), quality=82)

receipt("r1_carrefour.jpg", [("Carrefour","",44,True,True),("City Center Doha","",20,False,True),("Tel: 4483 3333","",18,False,True),
    ("Date: 05/12/2026 18:42","",18,False,False),("Cashier 042  POS 7","",18,False,False),("Almarai Milk 2L","9.50",20,False,False),
    ("Bread White","4.25",20,False,False),("Eggs 30pcs","21.00",20,False,False),("Chicken Breast 1kg","32.00",20,False,False),
    ("Bananas","8.00",20,False,False),("Water 12x500ml","12.00",20,False,False),("Subtotal","86.75",20,False,False),
    ("Discount","-5.00",20,False,False),("TOTAL QAR","81.75",26,True,False),("VISA **** 1234","81.75",20,False,False),
    ("Change","0.00",20,False,False),("Items: 6","",18,False,False),("Thank you for shopping","",18,False,True)])
receipt("r2_restaurant.jpg", [("AL MOURJAN","",40,True,True),("RESTAURANT","",28,True,True),("West Bay, Doha","",18,False,True),
    ("Table 12   Guests 4","",18,False,False),("10-Dec-2026 21:15","",18,False,False),("Mixed Grill x2","190.00",20,False,False),
    ("Hummus","28.00",20,False,False),("Fattoush","32.00",20,False,False),("Fresh Juice x4","100.00",20,False,False),
    ("Kunafa","70.00",20,False,False),("Sub Total","420.00",20,False,False),("Service Charge 10%","42.00",20,False,False),
    ("Grand Total QAR","462.00",26,True,False),("Paid by Card","462.00",20,False,False)], rot=-1.5)
receipt("r3_arabic.jpg", [("مطعم الشام","",40,True,True),("الدوحة - السد","",20,False,True),("2026/12/08 13:05","",18,False,False),
    ("شاورما دجاج","18.00",22,False,False),("فلافل","12.00",22,False,False),("عصير ليمون","15.00",22,False,False),("بطاطا","13.00",22,False,False),
    ("الإجمالي","58.00",28,True,False),("مدفوع - بطاقة","58.00",22,False,False)], rot=0.8)
receipt("r4_paris.jpg", [("BOULANGERIE PAUL","",34,True,True),("12 Rue de Rivoli 75004 Paris","",18,False,True),("08/12/2026 09:12","",18,False,False),
    ("2 CROISSANT","3,80",20,False,False),("1 PAIN AU CHOCOLAT","2,10",20,False,False),("1 SANDWICH JAMBON","7,90",20,False,False),
    ("2 CAFE CREME","9,60",20,False,False),("TOTAL EUR","23,40",26,True,False),("TVA 5,5%","1,22",18,False,False),
    ("CB SANS CONTACT","23,40",20,False,False)], rot=-0.7)
receipt("r5_ikea.jpg", [("IKEA","",48,True,True),("Doha Festival City","",20,False,True),("VAT No 300012345678","",16,False,True),
    ("07.12.2026  16:20","",18,False,False),("MALM Bed frame","899.00",20,False,False),("LACK Side table","79.00",20,False,False),
    ("KALLAX Shelf","271.00",20,False,False),("Total","1,249.00 QAR",26,True,False),("Mastercard ****8821","1,249.00",20,False,False)], rot=1.8)
expected_receipts = {"r1_carrefour.jpg": [81.75, "Carrefour", "2026-12-05 18:42", None], "r2_restaurant.jpg": [462.00, "AL MOURJAN", "2026-12-10 21:15", None],
    "r3_arabic.jpg": [58.00, "مطعم الشام", "2026-12-08 13:05", None], "r4_paris.jpg": [23.40, "BOULANGERIE PAUL", "2026-12-08 09:12", "EUR"],
    "r5_ikea.jpg": [1249.00, "IKEA", "2026-12-07 16:20", "QAR"]}
json.dump(expected_receipts, open(os.path.join(HERE,"expected_receipts.json"),"w"), ensure_ascii=False, indent=0)
print("receipts ok")

# 11. QIB-style statement (layout of a real one, invented data): bilingual two-line headers in white on blue,
#     descriptions over 2–5 lines, card references, an info box on every page, a watermark, footers in both languages
from reportlab.lib.colors import HexColor, white, black
qibrows = [("01 Nov 2026", ["Opening Balance"], None, None),
    ("02 Nov 2026", ["POS KARAK MAKERS QATAR UNIVERDOH", "QA-000003181245-001000 ."], 18.00, None),
    ("02 Nov 2026", ["POS Flat White Cafe DOHQA-028417364511-", "001000 ."], 31.00, None),
    ("02 Nov 2026", ["POS BLUE BEAN COFFEE IZGHAWADOH", "QA-000004472910-001000 ."], 26.00, None),
    ("02 Nov 2026", ["POS CYBS TALABAT TRADING ECOMW", "QA-724519830266-001000 27.00 QAR"], 27.00, None),
    ("02 Nov 2026", ["POS WOQOD - AL WAKRA PS B QA-", "724519306781-001000 ."], 120.00, None),
    ("03 Nov 2026", ["SALARY TRANSFER NOV 2026"], None, 17250.00),
    ("03 Nov 2026", ["POS APPLE.COM/BILL IE-724530918442-001000", "4.99    QAR"], 4.99, None),
    ("03 Nov 2026", ["QATCH Transfer Charges"], 4.00, None),
    ("03 Nov 2026", ["Outward QATCH Transfer Family and Friends", "Payments KHALID OMAR M SALEH", "QA12QNBA000000000012345678901", "REGISTRATION_ID|0001234567  Client ref:", "Channel Reference: OMB1781700000001"], 150.00, None),
    ("04 Nov 2026", ["POS QATAR RED CRESCENT QA-438201957763-", "001000 ."], 25.00, None),
    ("04 Nov 2026", ["POS UBER * PENDING NL-724530117809-", "001000 38.90   QAR"], 38.90, None),
    ("05 Nov 2026", ["POS WOQOD - AL SHAMAL PS C QA-", "724530552018-001000 ."], 60.00, None)]
def qib_page(c, rows, bal, pno, pages, last):
    W, H = 595, 842
    c.setFillColor(HexColor("#d8e9f6")); c.setFont('Helvetica-Bold', 190); c.drawCentredString(W/2, 330, "QIB")      # watermark
    c.setFillColor(HexColor("#1f6fb2")); c.setFont('DejaVu', 15); c.drawString(70, 790, ar("المصرف")); c.drawString(30, 790, "QIB")
    c.drawCentredString(400, 800, ar("كشف حساب")); c.drawCentredString(400, 784, "Statement of Account")
    c.rect(19, 745, 559, 7, fill=1, stroke=0)
    c.setFillColor(black); c.setFont('Helvetica', 7)
    for k, (a, b) in enumerate([("Customer ID", ": 1234567"), ("Account Type", ": Savings Account"), ("Account Number", ": 0101-123456-001"), ("Currency", ": Qatari Riyal(QAR)"), ("From Date", ": 01 Nov 2026")]):
        c.drawString(222, 728-k*18, a); c.drawString(282, 728-k*18, b)
    c.drawString(370, 710, "Branch Name"); c.drawString(420, 710, ": Al Sadd"); c.drawString(370, 656, "To Date"); c.drawString(420, 656, ": 30 Nov 2026")
    xs = [25, 95, 302, 383, 463, 572]
    c.setFillColor(HexColor("#2f6fae")); c.rect(25, 606, 547, 34, fill=1, stroke=0)
    c.setFillColor(white); c.setFont('DejaVu', 8)
    for k, (a, e) in enumerate([("التاريخ", "Date"), ("التفاصيل", "Description"), ("مدين", "Debit"), ("دائن", "Credit"), ("الرصيد", "Balance")]):
        mid = (xs[k]+xs[k+1])/2; c.drawCentredString(mid, 628, ar(a)); c.drawCentredString(mid, 617, e)
    c.setFillColor(black); y = 590
    for d, desc, dr, cr in rows:
        h = max(28.5, 10*len(desc)+12)
        c.setStrokeColor(black); c.rect(25, y-h+16, 547, h, fill=0, stroke=1)
        c.setFont('Helvetica', 8.2); c.drawString(31, y, d)
        for k, part in enumerate(desc): c.drawString(99, y-10*k, part)
        if dr is not None: bal -= dr; c.drawRightString(380, y, money(dr))
        if cr is not None: bal += cr; c.drawRightString(460, y, money(cr))
        c.drawRightString(567, y, money(bal)); y -= h
    if last:
        c.setFont('Helvetica', 6.3)
        for k, t in enumerate(["This account is considered correct if no written objection is received by us within 15 days from the", "date of this statement.",
                               "If you are not aware of any of these transactions, please call 44192022.", "Terms and Conditions apply including any applicable charges and may change without further notice."]):
            c.drawString(25, y-20-k*8, t)
        c.setFont('DejaVu', 6.3)
        for k, t in enumerate(["يعتبر هذا الكشف صحيحا إذا لم يصلنا اعتراض خطي منكم خلال 15 يوما من تاريخه.", "في حالة عدم قيامكم بأحدى هذه العمليات يرجى الاتصال بنا على 44192022."]):
            c.drawRightString(572, y-20-k*8, ar(t))
    c.setFont('Helvetica-Bold', 7); c.drawString(30, 40, "Generated"); c.setFont('Helvetica', 7); c.drawString(80, 40, "12/12/26"); c.drawString(160, 40, "at"); c.drawString(182, 40, "5:21PM")
    c.drawString(515, 40, f"Page {pno} of {pages}")
    c.setFillColor(HexColor("#1f6fb2")); c.rect(19, 25, 559, 6, fill=1, stroke=0); c.setFillColor(black)
    return bal
c = canvas.Canvas(os.path.join(HERE, "11_qib_real.pdf"), pagesize=(595, 842))
start = 9320.40
b = qib_page(c, [("01 Nov 2026", ["Opening Balance"], None, None)] + qibrows[1:7], start, 1, 2, False)
# the opening balance row shows the balance only
c.showPage(); qib_page(c, qibrows[7:], b, 2, 2, True); c.save()
expected["11_qib_real.pdf"] = [[datetime.datetime.strptime(d, "%d %b %Y").date().isoformat(), dr or cr, "D" if dr else "C", key]
    for (d, desc, dr, cr), key in zip(qibrows[1:], ["karak", "flat white", "blue bean", "talabat", "woqod", "salary", "apple", "charges", "saleh", "crescent", "uber", "shamal"])]
# page 2 as a phone screenshot
img = pdfium.PdfDocument(os.path.join(HERE, "11_qib_real.pdf"))[1].render(scale=1320/595).to_pil().convert("RGB")
img.save(os.path.join(HERE, "12_qib_screenshot.png"))
expected["12_qib_screenshot.png"] = expected["11_qib_real.pdf"][6:]
json.dump(expected, open(os.path.join(HERE, "expected.json"), "w"), ensure_ascii=False, indent=0)
print("qib ok")

# Messages screenshots (iPhone, 1179 wide): bank SMS bubbles under the times Messages prints between them
os.makedirs(os.path.join(HERE, "batch"), exist_ok=True)
def exif_bytes(when):
    ex = Image.Exif(); ex[0x8769] = {0x9003: when}; ex[0x0132] = when
    return ex.tobytes()
def messages_shot(path, items, when, dark=False, rtl=False, contact="QIB", fsz=51):
    W = 1179
    bg, bubble, ink, grey = ((0, 0, 0), (38, 38, 41), (245, 245, 247), (142, 142, 147)) if dark else ((255, 255, 255), (233, 233, 235), (0, 0, 0), (128, 128, 133))
    f = ImageFont.truetype(sans, fsz); fs = ImageFont.truetype(sans, 34); fsb = ImageFont.truetype(sansb, 34)
    im = Image.new('RGB', (W, 2556), bg); d = ImageDraw.Draw(im)
    d.text((90, 50), "9:41", font=ImageFont.truetype(sansb, 50), fill=ink)
    d.ellipse((W/2-55, 170, W/2+55, 280), fill=(160, 160, 168)); tw = d.textlength(contact, font=fs); d.text(((W-tw)/2, 295), contact, font=fs, fill=ink)
    y = 400; maxw = int(W*0.68)
    def wrap(text):
        words = text.split(" "); lines = []; cur = ""
        for w in words:
            t = (cur + " " + w).strip()
            if d.textlength(t, font=f) > maxw - 60 and cur: lines.append(cur); cur = w
            else: cur = t
        lines.append(cur); return lines
    for kind, text in items:
        if kind == "stamp":
            y += 28; tw = d.textlength(text, font=fs); d.text(((W-tw)/2, y), text, font=fs, fill=grey); y += 70; continue
        # "bi": one bubble holding the Arabic text (right-aligned) and then the English text (left-aligned)
        parts = [(wrap(text[0]), True), (wrap(text[1]), False)] if kind == "bi" else [(wrap(text), rtl or any('\u0600' <= ch <= '\u06ff' for ch in text))]
        lines = [(l, r) for ls, r in parts for l in ls]
        bw = max(d.textlength(l, font=f) for l, _ in lines) + 60; bh = len(lines)*int(fsz*1.27) + 34
        x0 = W - 40 - bw if rtl else 40
        d.rounded_rectangle((x0, y, x0+bw, y+bh), radius=48, fill=bubble)
        for k, (l, r) in enumerate(lines):
            lx = x0 + bw - 30 - d.textlength(l, font=f) if r else x0 + 30
            d.text((lx, y + 17 + k*int(fsz*1.27)), l, font=f, fill=ink)
        y += bh + 14
    if y < 2360: d.rounded_rectangle((40, 2380, W-40, 2470), radius=45, outline=grey, width=3); d.text((90, 2400), "Text Message", font=fs, fill=grey)
    im.save(path, quality=88, exif=exif_bytes(when))

sms = {
    "snoonu": "Purchase of QAR 64.00 at SNOONU DOHA using card ***3 on 10/12/2026 20:01",
    "karak": "Debit card ***3 used for QAR 12.00 at KARAK HOUSE",
    "otp": "Your OTP for the online purchase is 482913. Do not share it with anyone.",
    "woqod": "Debit card ***3 used for QAR 150.00 at WOQOD AL SADD PS",
    "pi": "Debit card ***3 used for QAR 23.00 at BREW LAB QATAR",
    "talabat": "CBQ: Purchase of QAR 45.50 with Card ending 1234 at TALABAT on 12-Dec-2026 14:05",
    "salary": "Your account ***4402 has been credited with QAR 17,250.00 SALARY",
}
messages_shot(os.path.join(HERE, "batch", "sms_1.jpg"), [("stamp", "Thu, 10 Dec at 8:02 PM"), ("msg", sms["snoonu"]), ("msg", sms["karak"]),
    ("stamp", "Yesterday 1:15 PM"), ("msg", sms["otp"]), ("msg", sms["woqod"]), ("stamp", "Today 9:41 AM"), ("msg", sms["pi"])], "2026:12:12 18:30:00")
messages_shot(os.path.join(HERE, "batch", "sms_2.jpg"), [("msg", sms["woqod"]), ("stamp", "Today 9:41 AM"), ("msg", sms["pi"]),
    ("stamp", "Today 2:05 PM"), ("msg", sms["talabat"]), ("stamp", "Today 4:30 PM"), ("msg", sms["salary"])], "2026:12:12 18:31:00", dark=True)
messages_shot(os.path.join(HERE, "15_sms_ar.jpg"), [
    ("stamp", "الخميس ٧:٤١ م"), ("msg", "تم خصم مبلغ 92.25 ر.ق من بطاقتك المنتهية بـ 1234 لدى لولو هايبرماركت بتاريخ 9 ديسمبر 2026 الساعة 7:40 م"),
    ("stamp", "أمس ١٠:٠٥ ص"), ("msg", "تم خصم مبلغ 35.00 ر.ق من بطاقتك المنتهية بـ 1234 لدى كافيه الشام"),
    ("stamp", "اليوم ٦:١٥ م"), ("msg", "تم خصم مبلغ 210.00 ر.ق من بطاقتك المنتهية بـ 1234 لدى طلبات")], "2026:12:12 20:00:00", dark=True, rtl=True, contact="QNB")
expected["batch"] = [["2026-12-10", 64.00, "D", "snoonu", "20:01"], ["2026-12-10", 12.00, "D", "karak", ""], ["2026-12-11", 150.00, "D", "woqod", ""],
                     ["2026-12-12", 23.00, "D", "brew lab", "09:41"], ["2026-12-12", 45.50, "D", "talabat", "14:05"], ["2026-12-12", 17250.00, "C", "", "16:30"]]
expected["15_sms_ar.jpg"] = [["2026-12-09", 92.25, "D", "لولو", "19:40"], ["2026-12-11", 35.00, "D", "الشام", "10:05"], ["2026-12-12", 210.00, "D", "طلبات", "18:15"]]
# bilingual messages: Arabic and English in one bubble, or as two bubbles one under the other; and two real twins
messages_shot(os.path.join(HERE, "16_sms_bilingual.jpg"), [("stamp", "Today 2:23 PM"),
    ("bi", ("تم استخدام بطاقتك المنتهية بـ 1234 لعملية شراء بمبلغ 210.54 ر.ق لدى UBER *TRIP بتاريخ 12/12/2026 14:22",
            "Your card ending 1234 was used for a purchase of QAR 210.54 at UBER *TRIP on 12/12/2026 14:22")),
    ("bi", ("تم خصم مبلغ 264.32 ر.ق من بطاقتك المنتهية بـ 1234 لدى لولو هايبرماركت بتاريخ 12/12/2026 16:05",
            "Your card ending 1234 was used for QAR 264.32 at LULU HYPERMARKET on 12/12/2026 16:05")),
    ("stamp", "Today 6:40 PM"),
    ("msg", "تم خصم مبلغ 10.00 ر.ق من بطاقتك المنتهية بـ 1234 لدى قطر الخيرية"),
    ("msg", "Your card ending 1234 was used for QAR 10.00 at QATAR CHARITY"),
    ("msg", "Debit card ***3 used for QAR 12.00 at KARAK HOUSE"),
    ("msg", "Debit card ***3 used for QAR 12.00 at KARAK HOUSE")], "2026:12:12 21:00:00", fsz=44)
expected["16_sms_bilingual.jpg"] = [["2026-12-12", 210.54, "D", "uber", "14:22"], ["2026-12-12", 264.32, "D", "lulu", "16:05"],
    ["2026-12-12", 10.00, "D", "charity", "18:40"], ["2026-12-12", 12.00, "D", "karak", ""]]

# messages forwarded together from the Messages app, pasted: one per line, no blank lines
os.makedirs(os.path.join(HERE, "paste"), exist_ok=True)
open(os.path.join(HERE, "paste", "forwarded.txt"), "w").write("\n".join([
    "Your card ending 1234 was used for QAR 23.00 at BREW LAB QATAR on 12/12/2026 09:41",
    "Your card ending 1234 was used for QAR 12.00 at KARAK HOUSE on 12/12/2026 10:05",
    "Your card ending 1234 was used for QAR 12.00 at KARAK HOUSE on 12/12/2026 16:30",
    "تم خصم مبلغ 150.00 ر.ق من بطاقتك المنتهية بـ 1234 لدى وقود الضعاين بتاريخ 11/12/2026 13:15",
    "Your card ending 1234 was used for QAR 150.00 at WOQOD AL SADD on 11/12/2026 13:15",
    "Purchase of EUR 16.40 (QAR 64.42) with card ending 1234 at SNCF VOYAGES on 09/12/2026 12:32",
    "Your account ***4402 has been credited with QAR 17,250.00 SALARY on 01/12/2026"]) + "\n")
expected["forwarded.txt"] = [["2026-12-12", 23.00, "D", "brew lab", "09:41"], ["2026-12-12", 12.00, "D", "karak", "10:05"],
    ["2026-12-12", 12.00, "D", "karak", "16:30"], ["2026-12-11", 150.00, "D", "woqod", "13:15"], ["2026-12-09", 64.42, "D", "sncf", "12:32"],
    ["2026-12-01", 17250.00, "C", "", ""]]
# QIB messages as a sorting tool copies them: one after another, each ending with its own date line.
# Every card, account, amount, shop and date here is invented; only the bank's wording is kept.
def qib_debit(amt, cur, card, merchant, bal, when):
    return f"Debit transaction of {cur} {amt} from Card ***{card} at {merchant}          44290000 from Current Account 01***031177\nNew Balance: QAR {bal}\nIf you suspect this transaction call 44192022\n{when}"
def qib_cc(amt, cur, merchant, limit, when):
    return f"Credit Card **9126\nTransaction of {cur} {amt}\nAt {merchant}\nCredit Limit: QAR {limit}\nFor assistance 44448444\n{when}"
qib_msgs = [
    qib_debit("15.00", "QAR", "3", "QATAR RED CRESCENT", "6,412.30", "10/12/26 11:24"),
    qib_cc("18.00", "GBP", "CORNER BARBERS LEEDS UPO", "4,870.00", "10/12/26 16:12"),
    qib_debit("41.60", "QAR", "2804", "SumUp  *Bakehouse Durham", "6,370.70", "10/12/26 18:47"),
    qib_debit("1,742.30", "QAR", "2804", "The Grand Hotel York York", "4,628.40", "10/12/26 19:03"),
    qib_cc("9.45", "GBP", "SAINSBURYS 0412 LEEDS", "4,824.20", "10/12/26 20:31"),
    qib_cc("9.45", "GBP", "SAINSBURYS 0412 LEEDS", "4,778.40", "11/12/26 08:55"),
    qib_debit("27.50", "QAR", "3", "TALABAT", "4,600.90", "11/12/26 12:16"),
    qib_debit("27.50", "QAR", "3", "TALABAT", "4,573.40", "11/12/26 20:58"),
    qib_debit("16.40", "EUR", "2804", "SNCF VOYAGES Lyon", "4,509.00", "14/12/26 13:44"),
    "Credit transaction of QAR 38.90 to Card ***2804 from UBER *TRIP to Current Account 01***031177\nNew Balance: QAR 4,547.90\nIf you suspect this transaction call 44192022\n15/12/26 09:20",
]
open(os.path.join(HERE, "paste", "qib_sorted.txt"), "w").write("\n".join(qib_msgs) + "\n")
qib_expect = [["2026-12-10", 15.00, "D", "crescent", "11:24"], ["2026-12-10", "GBP 18.00", "D", "barbers", "16:12"],
    ["2026-12-10", 41.60, "D", "sumup", "18:47"], ["2026-12-10", 1742.30, "D", "grand", "19:03"],
    ["2026-12-10", "GBP 9.45", "D", "sainsburys", "20:31"], ["2026-12-11", "GBP 9.45", "D", "sainsburys", "08:55"],
    ["2026-12-11", 27.50, "D", "talabat", "12:16"], ["2026-12-11", 27.50, "D", "talabat", "20:58"],
    ["2026-12-14", "EUR 16.40", "D", "sncf", "13:44"], ["2026-12-15", 38.90, "C", "uber", "09:20"]]
expected["qib_sorted.txt"] = qib_expect
open(os.path.join(HERE, "paste", "qib_months.txt"), "w").write("\n".join(["نوفمبر 2026 (1)",
    qib_debit("120.00", "QAR", "3", "WOQOD - AL WAKRA PS B", "6,532.30", "23/11/26 22:10"), "ديسمبر 2026 (10)"] + qib_msgs) + "\n")
expected["qib_months.txt"] = [["2026-11-23", 120.00, "D", "woqod", "22:10"]] + qib_expect
# a message without its own date line next to one with it, a declined one and a code
open(os.path.join(HERE, "paste", "qib_mixed.txt"), "w").write("\n".join([
    qib_debit("15.00", "QAR", "3", "QATAR RED CRESCENT", "6,412.30", "10/12/26 11:24"),
    "Credit Card **9126\nRefund of QAR 320.00 from HOME CENTRE DOHA on 12/12/2026",
    qib_debit("41.60", "QAR", "2804", "SumUp  *Bakehouse Durham", "6,370.70", "12/12/26 15:05"),
    "Your OTP for the transaction of GBP 30.00 at BOOTS is 517204. Do not share it.\n13/12/26 19:40",
    "Credit Card **9126\nTransaction of GBP 30.00 at BOOTS declined due to insufficient limit\nFor assistance 44448444\n13/12/26 19:41",
    qib_cc("18.00", "GBP", "CORNER BARBERS LEEDS UPO", "4,870.00", "14/12/26 17:30")]) + "\n")
expected["qib_mixed.txt"] = [["2026-12-10", 15.00, "D", "crescent", "11:24"], ["2026-12-12", 320.00, "C", "", ""],
    ["2026-12-12", 41.60, "D", "sumup", "15:05"], ["2026-12-14", "GBP 18.00", "D", "barbers", "17:30"]]
# money moved from the current account to the credit card (linked as a transfer), next to a purchase on the
# credit card and money from a friend of the same amount (never linked)
qib_transfers = [
    qib_debit("85.00", "QAR", "2804", "CARREFOUR CITY CENTER", "3,997.40", "05/12/26 10:20"),
    qib_cc("245.00", "QAR", "AMAZON.AE", "7,223.00", "05/12/26 14:10"),
    "Debit transaction of QAR 2,000.00 from Current Account 01***031177 for Credit Card Payment\nNew Balance: QAR 1,997.40\nIf you suspect this transaction call 44192022\n06/12/26 09:15",
    "Credit Card **9126\nPayment of QAR 2,000.00 received. Thank you.\nCredit Limit: QAR 9,223.00\nFor assistance 44448444\n06/12/26 09:16",
    "Transfer of QAR 245.00 received from AHMED ALI to Current Account 01***031177\nNew Balance: QAR 2,242.40\n07/12/26 11:00",
]
open(os.path.join(HERE, "paste", "qib_transfers.txt"), "w").write("\n".join(qib_transfers) + "\n")
expected["qib_transfers.txt"] = [["2026-12-05", 85.00, "D", "carrefour", "10:20"], ["2026-12-05", 245.00, "D", "amazon", "14:10"],
    ["2026-12-06", 2000.00, "D", "", "09:15"], ["2026-12-06", 2000.00, "C", "", "09:16"], ["2026-12-07", 245.00, "C", "", "11:00"]]
json.dump(expected, open(os.path.join(HERE, "expected.json"), "w"), ensure_ascii=False, indent=0)
print("sms ok")
