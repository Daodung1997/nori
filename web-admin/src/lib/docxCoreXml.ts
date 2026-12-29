/**
 * Zero-dependency OpenXML (.docx) Core XML & ZIP Archive Engine.
 * Produces 100% standard binary `.docx` ZIP archives compatible with Microsoft Word,
 * Google Docs, LibreOffice Writer, and Apple Pages.
 */

import { packStoredZip } from '~/lib/xlsxWorkbookBuilder'

export function escDocxXml(raw: string): string {
  return raw
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&apos;')
}

export interface DocxRunSpec {
  text?: string
  rawXml?: string
  tab?: boolean
  bold?: boolean
  italic?: boolean
  underline?: boolean
  sizeHalfPt?: number // e.g. 22 = 11pt, 28 = 14pt
  colorHex?: string // e.g. '1E3A8A'
  breakBefore?: boolean
}

export interface DocxTabStopSpec {
  posTwip: number
  val?: 'left' | 'right' | 'center'
}

export interface DocxParaSpec {
  align?: 'left' | 'center' | 'right' | 'both'
  spaceBeforeTwip?: number
  spaceAfterTwip?: number
  lineTwip?: number
  lineRule?: 'auto' | 'exact' | 'atLeast'
  indentLeftTwip?: number
  keepNext?: boolean
  tabStops?: DocxTabStopSpec[]
  runs: DocxRunSpec[]
}

export interface DocxBorderSet {
  top?: 'none' | 'single' | 'double'
  bottom?: 'none' | 'single' | 'double'
  left?: 'none' | 'single' | 'double'
  right?: 'none' | 'single' | 'double'
  sizeEighthPt?: number
}

export interface DocxCellSpec {
  widthDxa?: number
  gridSpan?: number
  vMerge?: 'restart' | 'continue'
  vAlign?: 'top' | 'center' | 'bottom'
  fillHex?: string
  borders?: DocxBorderSet
  padTopTwip?: number
  padBottomTwip?: number
  padLeftTwip?: number
  padRightTwip?: number
  noWrap?: boolean
  paragraphs?: DocxParaSpec[]
  rawInnerXml?: string
}

export interface DocxRowSpec {
  heightTwip?: number
  heightRule?: 'atLeast' | 'exact'
  isHeader?: boolean
  cantSplit?: boolean
  cells: DocxCellSpec[]
}

export interface DocxTableSpec {
  widthDxa: number
  colWidthsDxa: number[]
  defaultBorders?: 'allSingle' | 'none'
  defaultCellPad?: { top?: number, bottom?: number, left?: number, right?: number }
  rows: DocxRowSpec[]
}

export function rXml(r: DocxRunSpec): string {
  if (r.rawXml) {
    return `<w:r>${r.rawXml}</w:r>`
  }
  const props: string[] = ['<w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:cs="Times New Roman"/>']
  if (r.bold) props.push('<w:b/><w:bCs/>')
  if (r.italic) props.push('<w:i/><w:iCs/>')
  if (r.underline) props.push('<w:u w:val="single"/>')
  const sz = r.sizeHalfPt || 20
  props.push(`<w:sz w:val="${sz}"/><w:szCs w:val="${sz}"/>`)
  if (r.colorHex) props.push(`<w:color w:val="${r.colorHex.replace(/^#/, '')}"/>`)
  const br = r.breakBefore ? '<w:br/>' : ''
  if (r.tab) {
    return `<w:r><w:rPr>${props.join('')}</w:rPr>${br}<w:tab/></w:r>`
  }
  return `<w:r><w:rPr>${props.join('')}</w:rPr>${br}<w:t xml:space="preserve">${escDocxXml(r.text || '')}</w:t></w:r>`
}

export function pXml(p: DocxParaSpec): string {
  const pProps: string[] = []
  if (p.keepNext) {
    pProps.push('<w:keepNext/>')
  }
  if (p.tabStops && p.tabStops.length > 0) {
    const tabs = p.tabStops
      .map(t => `<w:tab w:val="${t.val || 'left'}" w:pos="${t.posTwip}"/>`)
      .join('')
    pProps.push(`<w:tabs>${tabs}</w:tabs>`)
  }
  if (p.align && p.align !== 'left') {
    pProps.push(`<w:jc w:val="${p.align}"/>`)
  }
  const before = p.spaceBeforeTwip ?? 0
  const after = p.spaceAfterTwip ?? 12
  const line = p.lineTwip ?? 236
  const lineRule = p.lineRule ?? 'auto'
  pProps.push(`<w:spacing w:before="${before}" w:after="${after}" w:line="${line}" w:lineRule="${lineRule}"/>`)
  if (p.indentLeftTwip && p.indentLeftTwip > 0) {
    pProps.push(`<w:ind w:left="${p.indentLeftTwip}"/>`)
  }
  const runs = p.runs.length ? p.runs.map(rXml).join('') : ''
  return `<w:p><w:pPr>${pProps.join('')}</w:pPr>${runs}</w:p>`
}

function borderEdgeXml(edge: string, kind: 'none' | 'single' | 'double', sz: number): string {
  if (kind === 'none') return `<w:${edge} w:val="none" w:sz="0" w:space="0" w:color="auto"/>`
  if (kind === 'double') return `<w:${edge} w:val="double" w:sz="${sz}" w:space="0" w:color="0F172A"/>`
  return `<w:${edge} w:val="single" w:sz="${sz}" w:space="0" w:color="0F172A"/>`
}

export function tcXml(
  c: DocxCellSpec,
  defPad?: { top?: number, bottom?: number, left?: number, right?: number }
): string {
  const props: string[] = []
  if (c.widthDxa) props.push(`<w:tcW w:w="${c.widthDxa}" w:type="dxa"/>`)
  if (c.gridSpan && c.gridSpan > 1) props.push(`<w:gridSpan w:val="${c.gridSpan}"/>`)
  if (c.vMerge === 'restart') props.push('<w:vMerge w:val="restart"/>')
  else if (c.vMerge === 'continue') props.push('<w:vMerge/>')
  if (c.borders) {
    const sz = c.borders.sizeEighthPt ?? 6
    const edges: string[] = []
    if (c.borders.top) edges.push(borderEdgeXml('top', c.borders.top, sz))
    if (c.borders.left) edges.push(borderEdgeXml('left', c.borders.left, sz))
    if (c.borders.bottom) edges.push(borderEdgeXml('bottom', c.borders.bottom, sz))
    if (c.borders.right) edges.push(borderEdgeXml('right', c.borders.right, sz))
    if (edges.length) props.push(`<w:tcBorders>${edges.join('')}</w:tcBorders>`)
  }
  if (c.fillHex) {
    props.push(`<w:shd w:val="clear" w:color="auto" w:fill="${c.fillHex.replace(/^#/, '')}"/>`)
  }
  if (c.noWrap) props.push('<w:noWrap/>')
  const pt = c.padTopTwip ?? defPad?.top ?? 24
  const pb = c.padBottomTwip ?? defPad?.bottom ?? 24
  const pl = c.padLeftTwip ?? defPad?.left ?? 70
  const pr = c.padRightTwip ?? defPad?.right ?? 70
  props.push(
    `<w:tcMar><w:top w:w="${pt}" w:type="dxa"/><w:left w:w="${pl}" w:type="dxa"/><w:bottom w:w="${pb}" w:type="dxa"/><w:right w:w="${pr}" w:type="dxa"/></w:tcMar>`
  )
  if (c.vAlign) props.push(`<w:vAlign w:val="${c.vAlign}"/>`)
  if (c.rawInnerXml) {
    const minTrailingPara = '<w:p><w:pPr><w:spacing w:before="0" w:after="0" w:line="20" w:lineRule="exact"/></w:pPr><w:r><w:rPr><w:sz w:val="2"/><w:szCs w:val="2"/></w:rPr></w:r></w:p>'
    return `<w:tc><w:tcPr>${props.join('')}</w:tcPr>${c.rawInnerXml}${minTrailingPara}</w:tc>`
  }
  const pList = c.paragraphs || []
  const paras = pList.length ? pList.map(pXml).join('') : pXml({ spaceAfterTwip: 0, runs: [] })
  return `<w:tc><w:tcPr>${props.join('')}</w:tcPr>${paras}</w:tc>`
}

export function tblXml(t: DocxTableSpec): string {
  const tblBorders = t.defaultBorders === 'none'
    ? `<w:tblBorders>
        <w:top w:val="none" w:sz="0" w:space="0" w:color="auto"/>
        <w:left w:val="none" w:sz="0" w:space="0" w:color="auto"/>
        <w:bottom w:val="none" w:sz="0" w:space="0" w:color="auto"/>
        <w:right w:val="none" w:sz="0" w:space="0" w:color="auto"/>
        <w:insideH w:val="none" w:sz="0" w:space="0" w:color="auto"/>
        <w:insideV w:val="none" w:sz="0" w:space="0" w:color="auto"/>
      </w:tblBorders>`
    : `<w:tblBorders>
        <w:top w:val="single" w:sz="6" w:space="0" w:color="0F172A"/>
        <w:left w:val="single" w:sz="6" w:space="0" w:color="0F172A"/>
        <w:bottom w:val="single" w:sz="6" w:space="0" w:color="0F172A"/>
        <w:right w:val="single" w:sz="6" w:space="0" w:color="0F172A"/>
        <w:insideH w:val="single" w:sz="6" w:space="0" w:color="0F172A"/>
        <w:insideV w:val="single" w:sz="6" w:space="0" w:color="0F172A"/>
      </w:tblBorders>`

  const defTop = t.defaultCellPad?.top ?? 24
  const defBot = t.defaultCellPad?.bottom ?? 24
  const defLeft = t.defaultCellPad?.left ?? 70
  const defRight = t.defaultCellPad?.right ?? 70

  const grid = t.colWidthsDxa.map(w => `<w:gridCol w:w="${w}"/>`).join('')
  const rows = t.rows
    .map((r) => {
      const trPrParts: string[] = []
      if (r.isHeader) trPrParts.push('<w:tblHeader/>')
      if (r.cantSplit !== false) trPrParts.push('<w:cantSplit/>')
      if (r.heightTwip) {
        const hRule = r.heightRule || 'atLeast'
        trPrParts.push(`<w:trHeight w:val="${r.heightTwip}" w:hRule="${hRule}"/>`)
      }
      const trPr = trPrParts.length ? `<w:trPr>${trPrParts.join('')}</w:trPr>` : ''
      return `<w:tr>${trPr}${r.cells.map(c => tcXml(c, t.defaultCellPad)).join('')}</w:tr>`
    })
    .join('')

  return `<w:tbl>
    <w:tblPr>
      <w:tblW w:w="${t.widthDxa}" w:type="dxa"/>
      <w:tblInd w:w="0" w:type="dxa"/>
      ${tblBorders}
      <w:tblLayout w:type="fixed"/>
      <w:tblCellMar>
        <w:top w:w="${defTop}" w:type="dxa"/>
        <w:left w:w="${defLeft}" w:type="dxa"/>
        <w:bottom w:w="${defBot}" w:type="dxa"/>
        <w:right w:w="${defRight}" w:type="dxa"/>
      </w:tblCellMar>
    </w:tblPr>
    <w:tblGrid>${grid}</w:tblGrid>
    ${rows}
  </w:tbl>`
}

const PNG_CRC_TABLE = (() => {
  const table = new Uint32Array(256)
  for (let n = 0; n < 256; n++) {
    let c = n
    for (let k = 0; k < 8; k++) {
      c = (c & 1) ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1)
    }
    table[n] = c >>> 0
  }
  return table
})()

function pngCrc32(buf: Uint8Array): number {
  let crc = 0xffffffff
  for (let i = 0; i < buf.length; i++) {
    crc = PNG_CRC_TABLE[(crc ^ buf[i]!) & 0xff]! ^ (crc >>> 8)
  }
  return (crc ^ 0xffffffff) >>> 0
}

function pngChunk(typeAscii: string, payload: Uint8Array): Uint8Array {
  const out = new Uint8Array(12 + payload.length)
  const dv = new DataView(out.buffer)
  dv.setUint32(0, payload.length, false)
  for (let i = 0; i < 4; i++) out[4 + i] = typeAscii.charCodeAt(i)
  out.set(payload, 8)
  const crc = pngCrc32(out.subarray(4, 8 + payload.length))
  dv.setUint32(8 + payload.length, crc, false)
  return out
}

function pointInPoly(px: number, py: number, pts: ReadonlyArray<readonly [number, number]>): boolean {
  let inside = false
  for (let i = 0, j = pts.length - 1; i < pts.length; j = i++) {
    const [xi, yi] = pts[i]!
    const [xj, yj] = pts[j]!
    const intersect = ((yi > py) !== (yj > py)) && (px < ((xj - xi) * (py - yi)) / (yj - yi) + xi)
    if (intersect) inside = !inside
  }
  return inside
}

let cachedCompanyLogoPng: Uint8Array | null = null

/**
 * Generates a crisp 96x72 anti-aliased RGBA PNG of the monochrome Logitem company emblem
 * (matching `IMG_20261228_110004.jpg` & `IMG_20261228_110042.jpg`) with zero external dependencies.
 */
export function getCompanyLogoPngBytes(): Uint8Array {
  if (cachedCompanyLogoPng) return cachedCompanyLogoPng
  const w = 96
  const h = 72
  const polyTop: ReadonlyArray<readonly [number, number]> = [[18, 2], [34, 10], [18, 26], [4, 18]]
  const polyBase: ReadonlyArray<readonly [number, number]> = [[18, 16], [32, 23], [44, 17], [44, 27], [26, 35], [10, 27]]

  const rowStride = 1 + w * 4
  const raw = new Uint8Array(h * rowStride)
  for (let y = 0; y < h; y++) {
    const rowOff = y * rowStride
    raw[rowOff] = 0 // PNG Filter type 0 (None)
    for (let x = 0; x < w; x++) {
      let hits = 0
      for (let sy = 0; sy < 4; sy++) {
        const vy = ((y + (sy + 0.5) / 4) * 36) / h
        for (let sx = 0; sx < 4; sx++) {
          const ux = ((x + (sx + 0.5) / 4) * 48) / w
          const inCircle = (ux - 23) * (ux - 23) + (vy - 14) * (vy - 14) <= 4.2 * 4.2
          if (!inCircle && (pointInPoly(ux, vy, polyTop) || pointInPoly(ux, vy, polyBase))) {
            hits++
          }
        }
      }
      const pOff = rowOff + 1 + x * 4
      if (hits === 0) {
        raw[pOff] = 255
        raw[pOff + 1] = 255
        raw[pOff + 2] = 255
        raw[pOff + 3] = 0
      } else {
        raw[pOff] = 0
        raw[pOff + 1] = 0
        raw[pOff + 2] = 0
        raw[pOff + 3] = Math.round((hits * 255) / 16)
      }
    }
  }

  // Adler-32 checksum over uncompressed scanlines
  let s1 = 1
  let s2 = 0
  for (let i = 0; i < raw.length; i++) {
    s1 = (s1 + raw[i]!) % 65521
    s2 = (s2 + s1) % 65521
  }
  const adler = ((s2 << 16) | s1) >>> 0

  // Zlib stream with single stored DEFLATE block (raw.length = 27,720 <= 65,535)
  const z = new Uint8Array(2 + 5 + raw.length + 4)
  z[0] = 0x78
  z[1] = 0x01
  z[2] = 0x01
  z[3] = raw.length & 0xff
  z[4] = (raw.length >>> 8) & 0xff
  const nlen = (~raw.length) & 0xffff
  z[5] = nlen & 0xff
  z[6] = (nlen >>> 8) & 0xff
  z.set(raw, 7)
  new DataView(z.buffer).setUint32(7 + raw.length, adler, false)

  const ihdr = new Uint8Array(13)
  const ihdrDv = new DataView(ihdr.buffer)
  ihdrDv.setUint32(0, w, false)
  ihdrDv.setUint32(4, h, false)
  ihdr[8] = 8 // 8-bit
  ihdr[9] = 6 // RGBA
  ihdr[10] = 0
  ihdr[11] = 0
  ihdr[12] = 0

  const sig = new Uint8Array([137, 80, 78, 71, 13, 10, 26, 10])
  const cIhdr = pngChunk('IHDR', ihdr)
  const cIdat = pngChunk('IDAT', z)
  const cIend = pngChunk('IEND', new Uint8Array(0))

  const png = new Uint8Array(sig.length + cIhdr.length + cIdat.length + cIend.length)
  let cursor = 0
  for (const part of [sig, cIhdr, cIdat, cIend]) {
    png.set(part, cursor)
    cursor += part.length
  }
  cachedCompanyLogoPng = png
  return png
}

/**
 * Produces an aspect-locked inline WordprocessingML `<w:drawing>` XML snippet referencing
 * relationship `rId2` (`word/media/company_logo.png`), guaranteed never to stretch or wrap.
 */
export function companyLogoDrawingXml(widthPx: number, heightPx: number, docPrId = 1): string {
  const cx = Math.round(widthPx * 9525)
  const cy = Math.round(heightPx * 9525)
  return `<w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0" xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing"><wp:extent cx="${cx}" cy="${cy}"/><wp:effectExtent l="0" t="0" r="0" b="0"/><wp:docPr id="${docPrId}" name="CompanyLogo"/><wp:cNvGraphicFramePr><a:graphicFrameLocks xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" noChangeAspect="1"/></wp:cNvGraphicFramePr><a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:nvPicPr><pic:cNvPr id="${docPrId}" name="company_logo.png"/><pic:cNvPicPr><a:picLocks noChangeAspect="1"/></pic:cNvPicPr></pic:nvPicPr><pic:blipFill><a:blip r:embed="rId2" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="${cx}" cy="${cy}"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing>`
}

export function packDocxArchive(bodyInnerXml: string, landscape: boolean): Uint8Array {
  const enc = new TextEncoder()
  const pgSz = landscape
    ? '<w:pgSz w:w="16838" w:h="11906" w:orient="landscape"/>'
    : '<w:pgSz w:w="11906" w:h="16838" w:orient="portrait"/>'
  const pgMar = landscape
    ? '<w:pgMar w:top="420" w:right="500" w:bottom="380" w:left="500" w:header="0" w:footer="0" w:gutter="0"/>'
    : '<w:pgMar w:top="520" w:right="700" w:bottom="480" w:left="700" w:header="0" w:footer="0" w:gutter="0"/>'

  const contentTypes = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Default Extension="png" ContentType="image/png"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
</Types>`

  const rootRels = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>`

  const docRels = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/company_logo.png"/>
</Relationships>`

  const stylesXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:docDefaults>
    <w:rPrDefault>
      <w:rPr>
        <w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:cs="Times New Roman"/>
        <w:sz w:val="21"/>
        <w:szCs w:val="21"/>
      </w:rPr>
    </w:rPrDefault>
  </w:docDefaults>
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal">
    <w:name w:val="Normal"/>
  </w:style>
</w:styles>`

  const documentXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <w:body>
    ${bodyInnerXml}
    <w:sectPr>
      ${pgSz}
      ${pgMar}
    </w:sectPr>
  </w:body>
</w:document>`

  return packStoredZip([
    { path: '[Content_Types].xml', data: enc.encode(contentTypes) },
    { path: '_rels/.rels', data: enc.encode(rootRels) },
    { path: 'word/_rels/document.xml.rels', data: enc.encode(docRels) },
    { path: 'word/styles.xml', data: enc.encode(stylesXml) },
    { path: 'word/media/company_logo.png', data: getCompanyLogoPngBytes() },
    { path: 'word/document.xml', data: enc.encode(documentXml) }
  ])
}

export function triggerDocxDownload(bytes: Uint8Array, filename: string): void {
  if (typeof window === 'undefined' || typeof document === 'undefined') return
  const safeName = filename.endsWith('.docx') ? filename : `${filename}.docx`
  const blob = new Blob([bytes as unknown as BlobPart], {
    type: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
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
