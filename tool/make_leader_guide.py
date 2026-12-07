"""Makes docs/Leader_Guide.pdf from docs/leader_guide.html.

Needs PyMuPDF (pip install pymupdf). Run from the project folder:
    python tool/make_leader_guide.py
"""
import sys
from pathlib import Path

import pymupdf

root = Path(__file__).resolve().parent.parent
html = (root / 'docs' / 'leader_guide.html').read_text(encoding='utf-8')
out = root / 'docs' / 'Leader_Guide.pdf'

page = pymupdf.paper_rect('letter')
where = page + (44, 40, -44, -40)  # the margins
story = pymupdf.Story(html=html)
writer = pymupdf.DocumentWriter(str(out))
pages = 0
more = True
while more:
    device = writer.begin_page(page)
    more, _ = story.place(where)
    story.draw(device)
    writer.end_page()
    pages += 1
writer.close()

# A page number at the bottom of each page.
doc = pymupdf.open(str(out))
for number, sheet in enumerate(doc, start=1):
    sheet.insert_text(
        (page.width - 120, page.height - 22),
        f'Leader guide - page {number} of {len(doc)}',
        fontsize=7.5,
        color=(0.32, 0.33, 0.33),
    )
doc.saveIncr()
print(f'Wrote {out} ({pages} pages)', file=sys.stderr)
