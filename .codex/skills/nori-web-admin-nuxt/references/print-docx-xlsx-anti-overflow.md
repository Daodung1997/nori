# 1-Page A4 PDF Print, OpenXML `.docx` & `.xlsx` Engineering Reference

Applies to:
- `web-admin/src/lib/billingReportExporter.ts`
- `web-admin/src/lib/docxCoreXml.ts`
- `web-admin/src/lib/docxDocumentBuilder.ts`
- `web-admin/src/lib/xlsxWorkbookBuilder.ts`
- `web-admin/src/components/billing/BillingPaymentRequestTab.vue`
- `web-admin/src/components/billing/BillingDailyWorkingReportTab.vue`

## 1. Browser PDF Print (`openPrintWindowA4` in `billingReportExporter.ts`)

1. **100% Suppression of Browser Paper Headers & Footers (Date, Title, `about:blank`, `1/1`):**
   - Browsers inject margin headers/footers inside `@page` margins. Set **`@page { size: A4 portrait|landscape; margin: 0mm !important; }`** and move paper margins onto `.print-sheet-root` internal padding (`padding: 9mm 11mm !important` for Portrait ROP; `padding: 7mm 8.5mm !important` for Landscape Daily Working Report).
2. **Preventing Column Spillover & Right-Border Clipping:**
   - `collectParentHeadStylesHtml()` copies global Tailwind utilities (`col-span-6`, `.overflow-x-auto`). Inside print CSS:
     - Reset subgrid items (`grid-column: auto !important; min-width: 0 !important;`) on `.rop-fuel-subgrid` (`185px 82px 1fr`), `.rop-fuel-price-grid`, and `.rop-rate-grid` (`185px 1fr`).
     - Force `.overflow-x-auto { overflow: visible !important; }` and `table { table-layout: fixed !important; width: 100% !important; }` with `<colgroup>` percentages summing to exactly `100%` (e.g., `9% + 41% + 9% + 41% = 100%` on `.dwr-chk-table`).
     - Lock `<svg class="report-company-logo">` explicit pixel dimensions (`44×32` Portrait, `36×26` Landscape) with `!important`.

## 2. OpenXML Word `.docx` (`docxCoreXml.ts` & `docxDocumentBuilder.ts`)

1. **Strict ECMA-376 Schema Element Ordering (Prevents Word/LibreOffice Dropping Borders):**
   - `<w:tblPr>`: `tblW` → `jc` → `tblInd (w="0")` → `tblBorders` → `tblLayout (type="fixed")` → `tblCellMar`.
   - `<w:tcPr>`: `tcW` → `gridSpan` → `vMerge` → `tcBorders` → `shd` → `tcMar` → `vAlign`.
2. **Zero Header/Footer & Printable Width Budgets (`dxa` / twips):**
   - `<w:pgMar ... w:header="0" w:footer="0" w:gutter="0"/>`.
   - **Portrait A4 (`Request of Payment`):** Page width `11,906 dxa`, margins `700 + 700 = 1,400` → printable `10,506 dxa`; use `fullW = 10,460 dxa`. Align inner specification columns via `<w:tabs>` (`tabStops`) + `<w:tab/>`, and set explicit 4-sided borders on Row 0 + `top: single` on Row 1.
   - **Landscape A4 (`Daily Working Report`):** Page width `16,838 dxa`, margins `500 + 500 = 1,000` → printable `15,838 dxa`; outer 3-column split table (`11,160 + 160 + 4,440 = 15,760 dxa`) MUST set **`cellMargin = 0`** on outer wrapper cells (otherwise default `2 × 108 = 216 dxa` cell padding overflows the right border!) plus a `1pt` exact trailing `<w:p>` inside nested `rawInnerXml` cells.
3. **Headless Visual Verification Command:**
   ```bash
   libreoffice --headless --convert-to pdf --outdir /tmp sample.docx
   pdftoppm -png -r 150 /tmp/sample.pdf /tmp/sample_page
   # Confirm exactly 1 PNG page is produced with all 4 borders intact and 0 text overflow
   ```

## 3. OpenXML Excel `.xlsx` (`xlsxWorkbookBuilder.ts`)

- Suppress print headers/footers via `<pageMargins ... header="0" footer="0"/>` and `<headerFooter/>`.
- Keep live formulas aligned 1:1 with Rust VND rounding:
  - `Consumtion fuel`: `C28 = ROUND(C26/100*C27, 2)`
  - `Fuel charge`: `I25 = ROUND(C28*ROUND(C29, 0), 0)`
