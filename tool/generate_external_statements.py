"""Made-up bank statements for test/external_statements_test.dart (by Codex).

pip install pymupdf && python3 tool/generate_external_statements.py
Writes statement_samples/ (a neutral line above each page's header) and
statement_samples_period/ («Statement period: …» above each header). Both are
ignored by git (the scanned pages make them large).
"""
import sys
from pathlib import Path
import json
import pymupdf as pdf

PERIOD = len(sys.argv) > 1 and sys.argv[1] == "period"
out = Path("statement_samples_period" if PERIOD else "statement_samples")
out.mkdir(exist_ok=True)
ledger = []
balance = 321045
patterns = [(-3375, "MADA POS"), (-3375, "MADA POS"), (510025, "Salary"), (-50, "Transfer fee"), (-8, "VAT"), (15000, "Refund")]
for i in range(24):
    amount, label = patterns[i % len(patterns)]
    balance += amount
    ledger.append([f"2026-11-{i // 2 + 1:02}", amount, balance, label])
(out/"expected.json").write_text(json.dumps([x[:3] for x in ledger]))

def money(n):
    return f"{n/100:,.2f}"
def create(name, arabic=False, reverse=False):
    doc = pdf.open()
    rows = ledger[::-1] if reverse else ledger
    for page_index in range(3):
        page = doc.new_page(width=595, height=842)
        page.insert_text((40,48), "TEST BANK | CURRENT ACCOUNT STATEMENT", fontsize=15)
        page.insert_text((40,74), "Sample Customer    Account **** 4821    Currency SAR")
        page.insert_text((40,95), "Statement period: 01/11/2026 - 30/11/2026" if PERIOD else "Monthly statement | November")
        columns = [40,135,340,432]
        headers = ["Date","Description","Amount","Balance"]
        if arabic:
            headers = ["التاريخ","الوصف","المبلغ","الرصيد"]
        def cell(x,y,t):
            if arabic:
                spare, scale = page.insert_htmlbox(pdf.Rect(x,y-14,x+92,y+8), '<span dir="rtl">'+t+'</span>',css="* {font-size:9pt; margin:0}")
                assert spare >= 0
            else:
                page.insert_text((x,y),t,fontsize=9)
        for x,t in zip(columns,headers): cell(x,145,t)
        for k,(day,amount,bal,label) in enumerate(rows[page_index*8:(page_index+1)*8]):
            y=178+49*k
            fields=[day,label,money(amount),money(bal)]
            if arabic:
                digits=str.maketrans("0123456789,.","٠١٢٣٤٥٦٧٨٩٬٫")
                fields=[day.translate(digits), {"MADA POS":"شراء مدى","Salary":"راتب","Transfer fee":"رسوم تحويل","VAT":"ضريبة","Refund":"استرداد"}[label],fields[2].translate(digits),fields[3].translate(digits)]
            for x,t in zip(columns,fields):cell(x,y,t)
            page.insert_text((135,y+13), f"Reference 6018{page_index:02}{k:04}  Jeddah",fontsize=7)
            page.draw_line((40,y+22),(552,y+22),color=(.8,.8,.8))
        page.insert_text((40,780),f"Page {page_index+1} / 3     Synthetic statement",fontsize=8)
    doc.save(out/(name+".pdf"))
    doc.close()
create("standard")
create("reverse", reverse=True)
create("arabic", arabic=True)
src=pdf.open(out/"standard.pdf")
src.save(out/"protected.pdf", encryption=pdf.PDF_ENCRYPT_AES_128,owner_pw="sample-owner",user_pw="sample-reader")
for name, pages in [("scan",{0,1,2}),("mixed",{1})]:
    dst=pdf.open()
    for i,p in enumerate(src):
        if i in pages:
            dst.new_page(width=p.rect.width,height=p.rect.height).insert_image(p.rect,pixmap=p.get_pixmap(matrix=pdf.Matrix(1.5,1.5)))
        else:
            dst.insert_pdf(src,from_page=i,to_page=i)
    dst.save(out/(name+".pdf"),deflate=True)
# The scanned middle page with a text page number; a statement with a page of terms.
m=pdf.open(out/"mixed.pdf"); m[1].insert_text((40,800),"Page 2 of 3",fontsize=8); m.save(out/"mixed-footer.pdf")
t=pdf.open(out/"standard.pdf"); p=t.new_page(width=595,height=842)
for i in range(30):
    p.insert_text((40,60+22*i),f"Term {i+1}: The bank may change fees and conditions with notice to the customer.",fontsize=9)
t.save(out/"terms.pdf")
# The scanned page with a printed-on date, and with a long bank footer in text.
m=pdf.open(out/"mixed.pdf"); m[1].insert_text((40,800),"Printed on 27/11/2026",fontsize=8); m.save(out/"mixed-printed.pdf")
m=pdf.open(out/"mixed.pdf")
m[1].insert_text((40,790),"This statement is issued electronically by Test Bank and does not need a signature or a stamp to be valid.",fontsize=7)
m[1].insert_text((40,802),"Please review it and tell the bank within thirty days of any difference, otherwise it is considered correct.",fontsize=7)
m.save(out/"mixed-longfooter.pdf")
# The scanned page with a text watermark across the table.
m=pdf.open(out/"mixed.pdf"); m[1].insert_text((150,420),"CONFIDENTIAL CUSTOMER COPY",fontsize=20); m.save(out/"mixed-watermark.pdf")
