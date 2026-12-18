# PDF and Office files

For reading, writing and looking at PDF, Word, Excel and PowerPoint files.

- **A PDF**, scanned or not: load the `office` skill, then call `office_render` with the PDF's path and the `pages` you need, and read the page images. This needs a model that accepts images. For the text alone, `pip install pypdf` works too.
- **Word, Excel and PowerPoint files:** create, read and edit them with `python-docx`, `openpyxl` (with `pandas` for analysis) and `python-pptx`, or with the `office-tools` skill. These read only docx, xlsx and pptx: legacy `.doc`, `.xls` and `.ppt` files can only be looked at, with `office_render`.
- **To see them** (doc, docx, xls, xlsx, ppt, pptx): `office_render` shows them, drawn by iOS's own document viewer. Documents and slides take `pages`; workbooks take `sheet` and an A1 `range`, and a large sheet comes back as several images. The layout is iOS's, not Office's: page breaks and margins are the document's, but a page can end elsewhere than in Word, headers and footers appear once, and some table borders and chart colours are missing. Check exact pagination or styling in the file itself, not from the images.
- `office_convert` with `format: "pdf"` saves that same layout as a PDF. Every other conversion (txt, csv, docx from doc, OpenDocument) and `office_recalculate` report the operation unavailable, so formulas you write have no calculated values until a spreadsheet app opens the file, and OpenDocument files (odt, ods, odp) do not render.
- The viewer pauses while the app is in the background without background keep-alive; a render then fails with a timeout. Retry once the user has the app open.
