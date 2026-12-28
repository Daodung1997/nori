/**
 * Zero-dependency OpenXML (.xlsx) Multi-Sheet Workbook Builder.
 * Produces 100% standard binary `.xlsx` ZIP archives compatible with
 * Microsoft Excel, LibreOffice Calc, Google Sheets, and Apple Numbers,
 * including cell borders, fills, number formats, merged cells, and live formulas.
 */

export type XlsxStyleId =
  | 'normal'
  | 'bold'
  | 'title'
  | 'subtitle'
  | 'tableHeader'
  | 'borderText'
  | 'borderCenter'
  | 'borderBold'
  | 'currency'
  | 'currencyBold'
  | 'borderCurrency'
  | 'borderCurrencyBold'
  | 'borderDecimal2'
  | 'yellowCurrency'
  | 'totalHighlight'
  | 'warnCenter'
  | 'sundayGreenCenter'
  | 'sundayGreenBlank'
  | 'acvCreamCurrency'

export interface XlsxCellInput {
  row: number // 1-indexed
  col: number // 1-indexed (1 = A, 2 = B, ...)
  value?: string | number | null
  formula?: string // without leading '=' (e.g. 'SUM(I25:I32)')
  style?: XlsxStyleId
}

export interface XlsxSheetInput {
  name: string
  landscape?: boolean
  colWidths?: number[]
  merges?: string[] // e.g. ['A2:E2', 'B16:G16']
  cells: XlsxCellInput[]
}

const STYLE_INDEX: Record<XlsxStyleId, number> = {
  normal: 0,
  bold: 1,
  title: 2,
  subtitle: 3,
  tableHeader: 4,
  borderText: 5,
  borderCenter: 6,
  borderBold: 7,
  currency: 8,
  currencyBold: 9,
  borderCurrency: 10,
  borderCurrencyBold: 11,
  borderDecimal2: 12,
  yellowCurrency: 13,
  totalHighlight: 14,
  warnCenter: 15,
  sundayGreenCenter: 16,
  sundayGreenBlank: 17,
  acvCreamCurrency: 18
}

export function xlsxColName(col1: number): string {
  let n = Math.max(1, Math.floor(col1))
  let out = ''
  while (n > 0) {
    const rem = (n - 1) % 26
    out = String.fromCharCode(65 + rem) + out
    n = Math.floor((n - 1) / 26)
  }
  return out
}

export function xlsxCellRef(row1: number, col1: number): string {
  return `${xlsxColName(col1)}${row1}`
}

function escapeXml(raw: string): string {
  return raw
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&apos;')
}

function buildStylesXml(): string {
  return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <numFmts count="2">
    <numFmt numFmtId="164" formatCode="#,##0"/>
    <numFmt numFmtId="165" formatCode="0.00"/>
  </numFmts>
  <fonts count="6">
    <font><sz val="10.5"/><name val="Times New Roman"/></font>
    <font><b/><sz val="10.5"/><name val="Times New Roman"/></font>
    <font><b/><sz val="14"/><name val="Times New Roman"/></font>
    <font><b/><u/><sz val="11.5"/><name val="Times New Roman"/></font>
    <font><b/><sz val="10.5"/><color rgb="FF991B1B"/><name val="Times New Roman"/></font>
    <font><b/><sz val="10.5"/><color rgb="FFDC2626"/><name val="Times New Roman"/></font>
  </fonts>
  <fills count="8">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="gray125"/></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFE2E8F0"/><bgColor indexed="64"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFFEF08A"/><bgColor indexed="64"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFDBEAFE"/><bgColor indexed="64"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFFEE2E2"/><bgColor indexed="64"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FF00CC00"/><bgColor indexed="64"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFFEF9C3"/><bgColor indexed="64"/></patternFill></fill>
  </fills>
  <borders count="2">
    <border><left/><right/><top/><bottom/><diagonal/></border>
    <border>
      <left style="thin"><color rgb="FF475569"/></left>
      <right style="thin"><color rgb="FF475569"/></right>
      <top style="thin"><color rgb="FF475569"/></top>
      <bottom style="thin"><color rgb="FF475569"/></bottom>
      <diagonal/>
    </border>
  </borders>
  <cellStyleXfs count="1">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0"/>
  </cellStyleXfs>
  <cellXfs count="19">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
    <xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>
    <xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="3" fillId="0" borderId="0" xfId="0" applyFont="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="1" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment vertical="center"/></xf>
    <xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
    <xf numFmtId="164" fontId="1" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
    <xf numFmtId="164" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
    <xf numFmtId="164" fontId="1" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
    <xf numFmtId="165" fontId="1" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
    <xf numFmtId="164" fontId="1" fillId="3" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
    <xf numFmtId="164" fontId="1" fillId="4" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
    <xf numFmtId="0" fontId="4" fillId="5" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="1" fillId="6" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="0" fillId="6" borderId="1" xfId="0" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="164" fontId="5" fillId="7" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
  </cellXfs>
</styleSheet>`
}

function buildWorksheetXml(sheet: XlsxSheetInput): string {
  const byRow = new Map<number, Map<number, XlsxCellInput>>()
  for (const c of sheet.cells) {
    if (c.row < 1 || c.col < 1) continue
    let rMap = byRow.get(c.row)
    if (!rMap) {
      rMap = new Map()
      byRow.set(c.row, rMap)
    }
    rMap.set(c.col, c)
  }

  const sortedRows = [...byRow.keys()].sort((a, b) => a - b)
  const colsXml = sheet.colWidths?.length
    ? `<cols>${sheet.colWidths
      .map((w, idx) => `<col min="${idx + 1}" max="${idx + 1}" width="${w}" customWidth="1"/>`)
      .join('')}</cols>`
    : ''

  const rowsXml = sortedRows
    .map((rNum) => {
      const rMap = byRow.get(rNum)!
      const sortedCols = [...rMap.keys()].sort((a, b) => a - b)
      const cellsXml = sortedCols
        .map((cNum) => {
          const cell = rMap.get(cNum)!
          const ref = xlsxCellRef(rNum, cNum)
          const sIdx = STYLE_INDEX[cell.style || 'normal']
          const fClean = cell.formula ? cell.formula.replace(/^=/, '').trim() : ''

          if (fClean) {
            const numVal = typeof cell.value === 'number' && Number.isFinite(cell.value)
              ? `<v>${cell.value}</v>`
              : ''
            return `<c r="${ref}" s="${sIdx}"><f>${escapeXml(fClean)}</f>${numVal}</c>`
          }
          if (typeof cell.value === 'number' && Number.isFinite(cell.value)) {
            return `<c r="${ref}" s="${sIdx}"><v>${cell.value}</v></c>`
          }
          const txt = cell.value == null ? '' : String(cell.value)
          if (!txt && !cell.style) return ''
          if (!txt) {
            return `<c r="${ref}" s="${sIdx}"/>`
          }
          return `<c r="${ref}" s="${sIdx}" t="inlineStr"><is><t xml:space="preserve">${escapeXml(txt)}</t></is></c>`
        })
        .filter(Boolean)
        .join('')
      return `<row r="${rNum}">${cellsXml}</row>`
    })
    .join('')

  const mergesXml = sheet.merges?.length
    ? `<mergeCells count="${sheet.merges.length}">${sheet.merges
      .map(m => `<mergeCell ref="${escapeXml(m)}"/>`)
      .join('')}</mergeCells>`
    : ''

  const orient = sheet.landscape ? 'landscape' : 'portrait'
  return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  ${colsXml}
  <sheetData>${rowsXml}</sheetData>
  ${mergesXml}
  <pageMargins left="0.45" right="0.45" top="0.5" bottom="0.5" header="0.25" footer="0.25"/>
  <pageSetup paperSize="9" orientation="${orient}" fitToWidth="1" fitToHeight="0"/>
</worksheet>`
}

const CRC32_TABLE = (() => {
  const table = new Uint32Array(256)
  for (let i = 0; i < 256; i++) {
    let c = i
    for (let k = 0; k < 8; k++) {
      c = (c & 1) ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1)
    }
    table[i] = c >>> 0
  }
  return table
})()

function crc32(bytes: Uint8Array): number {
  let crc = 0xffffffff
  for (let i = 0; i < bytes.length; i++) {
    crc = CRC32_TABLE[(crc ^ bytes[i]!) & 0xff]! ^ (crc >>> 8)
  }
  return (crc ^ 0xffffffff) >>> 0
}

function writeU16LE(buf: Uint8Array, offset: number, val: number): void {
  buf[offset] = val & 0xff
  buf[offset + 1] = (val >>> 8) & 0xff
}

function writeU32LE(buf: Uint8Array, offset: number, val: number): void {
  buf[offset] = val & 0xff
  buf[offset + 1] = (val >>> 8) & 0xff
  buf[offset + 2] = (val >>> 16) & 0xff
  buf[offset + 3] = (val >>> 24) & 0xff
}

export function packStoredZip(entries: Array<{ path: string, data: Uint8Array }>): Uint8Array {
  const enc = new TextEncoder()
  const prepared = entries.map((e) => {
    const pathBytes = enc.encode(e.path)
    return {
      pathBytes,
      data: e.data,
      crc: crc32(e.data),
      localOffset: 0
    }
  })

  let localSize = 0
  let centralSize = 0
  for (const p of prepared) {
    p.localOffset = localSize
    localSize += 30 + p.pathBytes.length + p.data.length
    centralSize += 46 + p.pathBytes.length
  }

  const totalSize = localSize + centralSize + 22
  const out = new Uint8Array(totalSize)
  let ptr = 0

  for (const p of prepared) {
    writeU32LE(out, ptr, 0x04034b50) // Local file header signature
    writeU16LE(out, ptr + 4, 20) // Version needed (2.0)
    writeU16LE(out, ptr + 6, 0x0800) // UTF-8 flag
    writeU16LE(out, ptr + 8, 0) // Method 0 = STORED
    writeU16LE(out, ptr + 10, 0) // Mod time
    writeU16LE(out, ptr + 12, 0x599c) // Mod date
    writeU32LE(out, ptr + 14, p.crc)
    writeU32LE(out, ptr + 18, p.data.length)
    writeU32LE(out, ptr + 22, p.data.length)
    writeU16LE(out, ptr + 26, p.pathBytes.length)
    writeU16LE(out, ptr + 28, 0)
    out.set(p.pathBytes, ptr + 30)
    out.set(p.data, ptr + 30 + p.pathBytes.length)
    ptr += 30 + p.pathBytes.length + p.data.length
  }

  const centralStart = ptr
  for (const p of prepared) {
    writeU32LE(out, ptr, 0x02014b50) // Central directory header signature
    writeU16LE(out, ptr + 4, 20)
    writeU16LE(out, ptr + 6, 20)
    writeU16LE(out, ptr + 8, 0x0800)
    writeU16LE(out, ptr + 10, 0)
    writeU16LE(out, ptr + 12, 0)
    writeU16LE(out, ptr + 14, 0x599c)
    writeU32LE(out, ptr + 16, p.crc)
    writeU32LE(out, ptr + 20, p.data.length)
    writeU32LE(out, ptr + 24, p.data.length)
    writeU16LE(out, ptr + 28, p.pathBytes.length)
    writeU16LE(out, ptr + 30, 0)
    writeU16LE(out, ptr + 32, 0)
    writeU16LE(out, ptr + 34, 0)
    writeU16LE(out, ptr + 36, 0)
    writeU32LE(out, ptr + 38, 0)
    writeU32LE(out, ptr + 42, p.localOffset)
    out.set(p.pathBytes, ptr + 46)
    ptr += 46 + p.pathBytes.length
  }

  writeU32LE(out, ptr, 0x06054b50) // End of central directory signature
  writeU16LE(out, ptr + 4, 0)
  writeU16LE(out, ptr + 6, 0)
  writeU16LE(out, ptr + 8, prepared.length)
  writeU16LE(out, ptr + 10, prepared.length)
  writeU32LE(out, ptr + 12, centralSize)
  writeU32LE(out, ptr + 16, centralStart)
  writeU16LE(out, ptr + 20, 0)

  return out
}

export function buildXlsxWorkbookBytes(sheets: XlsxSheetInput[]): Uint8Array {
  const safeSheets = sheets.length
    ? sheets
    : [{ name: 'Sheet1', cells: [] }]
  const enc = new TextEncoder()

  const contentTypes = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
  <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
  ${safeSheets
    .map(
      (_, i) =>
        `<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>`
    )
    .join('\n  ')}
</Types>`

  const rootRels = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>`

  const workbookXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets>
    ${safeSheets
      .map((s, i) => {
        const cleanName = s.name.replace(/[:\\/?*[\]]/g, ' ').slice(0, 31) || `Sheet${i + 1}`
        return `<sheet name="${escapeXml(cleanName)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>`
      })
      .join('\n    ')}
  </sheets>
</workbook>`

  const wbRels = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  ${safeSheets
    .map(
      (_, i) =>
        `<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>`
    )
    .join('\n  ')}
  <Relationship Id="rId${safeSheets.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>`

  const zipEntries: Array<{ path: string, data: Uint8Array }> = [
    { path: '[Content_Types].xml', data: enc.encode(contentTypes) },
    { path: '_rels/.rels', data: enc.encode(rootRels) },
    { path: 'xl/workbook.xml', data: enc.encode(workbookXml) },
    { path: 'xl/_rels/workbook.xml.rels', data: enc.encode(wbRels) },
    { path: 'xl/styles.xml', data: enc.encode(buildStylesXml()) }
  ]

  safeSheets.forEach((s, i) => {
    zipEntries.push({
      path: `xl/worksheets/sheet${i + 1}.xml`,
      data: enc.encode(buildWorksheetXml(s))
    })
  })

  return packStoredZip(zipEntries)
}

export function triggerXlsxDownload(bytes: Uint8Array, filename: string): void {
  if (typeof window === 'undefined' || typeof document === 'undefined') return
  const safeName = filename.endsWith('.xlsx') ? filename : `${filename}.xlsx`
  const blob = new Blob([bytes as unknown as BlobPart], {
    type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
  })
  const url = URL.createObjectURL(blob)
  const a = document.createElement('a')
  a.href = url
  a.download = safeName
  document.body.appendChild(a)
  a.click()
  document.body.removeChild(a)
  setTimeout(() => URL.revokeObjectURL(url), 1500)
}
