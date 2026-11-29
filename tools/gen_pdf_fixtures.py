#!/usr/bin/env python3
"""PDF 卡片阅读的测试样本：一篇合成的两栏"论文"（随机拼的拉丁文假字，不含任何真实内容），渲染成灰度图。

  python3 tools/gen_pdf_fixtures.py

生成 test/fixtures/pdf/ 下的：
  paper_p1.png  首页：通栏标题、作者、摘要，下面两栏正文，左栏一张图（带图注），右栏一张三线表
  paper_p2.png  第二页：两栏正文，页眉一行小字、页脚页码
  scan_p2.png   第二页模拟扫描件：发灰、轻微模糊、纸上零星的污点

只在开发时需要：reportlab（BSD）生成 PDF，poppler 的 pdftoppm（GPL，单独的命令行工具，不链接、不进 App）渲染。
随机数种子固定，同一套工具多次运行结果相同。
"""
import random
from reportlab.lib.pagesizes import A4
from reportlab.platypus import BaseDocTemplate, Frame, PageTemplate, Paragraph, Spacer, Table, TableStyle, FrameBreak, NextPageTemplate
from reportlab.platypus.flowables import Flowable
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.enums import TA_JUSTIFY, TA_CENTER
from reportlab.lib import colors
import os
import subprocess
import tempfile

from PIL import Image, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'test', 'fixtures', 'pdf')


def build(pdf_path):
    random.seed(7)
    W='lorem ipsum dolor sit amet consectetur adipiscing elit sed do eiusmod tempor incididunt ut labore et dolore magna aliqua enim minim veniam quis nostrud exercitation ullamco laboris nisi aliquip commodo consequat duis aute irure reprehenderit voluptate velit esse cillum fugiat nulla pariatur excepteur sint occaecat cupidatat'.split()
    def sent(n): return ' '.join(random.choice(W) for _ in range(n)).capitalize()+'.'
    def para(k): return ' '.join(sent(random.randint(8,16)) for _ in range(k))
    body=ParagraphStyle('b',fontName='Times-Roman',fontSize=9,leading=11,alignment=TA_JUSTIFY,firstLineIndent=12)
    head=ParagraphStyle('h',fontName='Times-Bold',fontSize=10,leading=13,spaceBefore=6,spaceAfter=2)
    title=ParagraphStyle('t',fontName='Times-Bold',fontSize=17,leading=21,alignment=TA_CENTER)
    auth=ParagraphStyle('a',fontName='Times-Roman',fontSize=10,leading=13,alignment=TA_CENTER)
    abst=ParagraphStyle('ab',fontName='Times-Roman',fontSize=9,leading=11,alignment=TA_JUSTIFY,leftIndent=30,rightIndent=30)
    cap=ParagraphStyle('c',fontName='Times-Italic',fontSize=8,leading=10,alignment=TA_CENTER)
    class Fig(Flowable):
        def __init__(s,w,h): s.w,s.h=w,h
        def wrap(s,*a): return s.w,s.h
        def draw(s):
            c=s.canv; c.setFillColor(colors.HexColor('#cfd8e3')); c.rect(0,0,s.w,s.h,fill=1,stroke=0)
            c.setStrokeColor(colors.HexColor('#334')); 
            for i in range(12): c.line(10+i*s.w/13,10,10+i*s.w/13,10+random.random()*(s.h-20))
    def onpage(c,doc):
        c.setFont('Times-Italic',7); c.drawCentredString(A4[0]/2,A4[1]-30,'Journal of Synthetic Studies, Vol. 3 (2026)')
        c.drawCentredString(A4[0]/2,25,str(doc.page))
    m=50; gap=18; colw=(A4[0]-2*m-gap)/2
    top=Frame(m,A4[1]-m-230,A4[0]-2*m,200,id='top')
    L=Frame(m,m,colw,A4[1]-2*m-240,id='L'); R=Frame(m+colw+gap,m,colw,A4[1]-2*m-240,id='R')
    L2=Frame(m,m,colw,A4[1]-2*m-10,id='L2'); R2=Frame(m+colw+gap,m,colw,A4[1]-2*m-10,id='R2')
    doc=BaseDocTemplate(pdf_path,pagesize=A4)
    doc.addPageTemplates([PageTemplate('first',[top,L,R],onPage=onpage),PageTemplate('rest',[L2,R2],onPage=onpage)])
    s=[Paragraph('A Synthetic Study of Layout Segmentation for Reading Cards',title),Spacer(1,8),
       Paragraph('Alex Example, Jordan Sample',auth),Paragraph('Institute of Placeholder Research',auth),Spacer(1,10),
       Paragraph('<b>Abstract.</b> '+para(5),abst),Spacer(1,4),Paragraph('<b>Keywords:</b> layout, reading, cards',abst),
       NextPageTemplate('rest'),FrameBreak()]
    s.append(Paragraph('1 Introduction',head))
    for i in range(4): s.append(Paragraph(para(5),body))
    s.append(Fig(colw,110)); s.append(Paragraph('Figure 1: '+sent(10),cap))
    s.append(Paragraph('2 Method',head))
    for i in range(3): s.append(Paragraph(para(6),body))
    t=Table([['Model','Precision','Recall'],['Baseline','0.71','0.64'],['Ours','0.83','0.79'],['Ours+','0.86','0.81']],colWidths=[colw/3]*3)
    t.setStyle(TableStyle([('FONT',(0,0),(-1,-1),'Times-Roman',8),('LINEABOVE',(0,0),(-1,0),1,colors.black),('LINEBELOW',(0,0),(-1,0),0.5,colors.black),('LINEBELOW',(0,-1),(-1,-1),1,colors.black)]))
    s.append(Spacer(1,6)); s.append(Paragraph('Table 1: '+sent(8),cap)); s.append(t); s.append(Spacer(1,6))
    for i in range(14): s.append(Paragraph(para(6),body))
    doc.build(s)



def scanned(src, dst):
    """模拟扫描件：整体发灰、轻微模糊，再撒一些 1–2 像素的污点"""
    rnd = random.Random(3)
    im = Image.open(src).convert('L').filter(ImageFilter.GaussianBlur(0.8))
    im = im.point(lambda v: int(v * 0.93))
    px = im.load()
    w, h = im.size
    for _ in range(500):
        x, y, r = rnd.randrange(w), rnd.randrange(h), rnd.choice([0, 1])
        for dx in range(r + 1):
            for dy in range(r + 1):
                if x + dx < w and y + dy < h:
                    px[x + dx, y + dy] = rnd.randint(30, 120)
    im.save(dst, optimize=True)


def main():
    os.makedirs(OUT, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        pdf = os.path.join(tmp, 'paper.pdf')
        build(pdf)
        subprocess.run(['pdftoppm', '-gray', '-r', '108', '-png', pdf, os.path.join(tmp, 'pg')], check=True)
        pages = sorted(f for f in os.listdir(tmp) if f.startswith('pg') and f.endswith('.png'))
        for i, name in enumerate(pages[:2]):
            Image.open(os.path.join(tmp, name)).convert('L').save(os.path.join(OUT, f'paper_p{i + 1}.png'), optimize=True)
        scanned(os.path.join(OUT, 'paper_p2.png'), os.path.join(OUT, 'scan_p2.png'))
    print('已生成', ', '.join(sorted(os.listdir(OUT))))


if __name__ == '__main__':
    main()
