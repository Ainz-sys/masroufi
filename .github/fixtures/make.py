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
       ("20/10/2026","20/10/2026",["WOQOD AL DAYEEN PS"],180,None),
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
