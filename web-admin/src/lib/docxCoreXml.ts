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
  text: string
  bold?: boolean
  italic?: boolean
  underline?: boolean
  sizeHalfPt?: number // e.g. 22 = 11pt, 28 = 14pt
  colorHex?: string // e.g. '1E3A8A'
  breakBefore?: boolean
}

export interface DocxParaSpec {
  align?: 'left' | 'center' | 'right' | 'both'
  spaceBeforeTwip?: number
  spaceAfterTwip?: number
  indentLeftTwip?: number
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
  paragraphs: DocxParaSpec[]
}

export interface DocxRowSpec {
  heightTwip?: number
  isHeader?: boolean
  cells: DocxCellSpec[]
}

export interface DocxTableSpec {
  widthDxa: number
  colWidthsDxa: number[]
  defaultBorders?: 'allSingle' | 'none'
  rows: DocxRowSpec[]
}

export function rXml(r: DocxRunSpec): string {
  const props: string[] = ['<w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:cs="Times New Roman"/>']
  if (r.bold) props.push('<w:b/><w:bCs/>')
  if (r.italic) props.push('<w:i/><w:iCs/>')
  if (r.underline) props.push('<w:u w:val="single"/>')
  const sz = r.sizeHalfPt || 21
  props.push(`<w:sz w:val="${sz}"/><w:szCs w:val="${sz}"/>`)
  if (r.colorHex) props.push(`<w:color w:val="${r.colorHex.replace(/^#/, '')}"/>`)
  const br = r.breakBefore ? '<w:br/>' : ''
  return `<w:r><w:rPr>${props.join('')}</w:rPr>${br}<w:t xml:space="preserve">${escDocxXml(r.text)}</w:t></w:r>`
}

export function pXml(p: DocxParaSpec): string {
  const pProps: string[] = []
  if (p.align && p.align !== 'left') {
    pProps.push(`<w:jc w:val="${p.align}"/>`)
  }
  const before = p.spaceBeforeTwip ?? 0
  const after = p.spaceAfterTwip ?? 24
  pProps.push(`<w:spacing w:before="${before}" w:after="${after}" w:line="252" w:lineRule="auto"/>`)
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

export function tcXml(c: DocxCellSpec): string {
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
  const pt = c.padTopTwip ?? 40
  const pb = c.padBottomTwip ?? 40
  const pl = c.padLeftTwip ?? 85
  const pr = c.padRightTwip ?? 85
  props.push(
    `<w:tcMar><w:top w:w="${pt}" w:type="dxa"/><w:left w:w="${pl}" w:type="dxa"/><w:bottom w:w="${pb}" w:type="dxa"/><w:right w:w="${pr}" w:type="dxa"/></w:tcMar>`
  )
  if (c.vAlign) props.push(`<w:vAlign w:val="${c.vAlign}"/>`)
  const paras = c.paragraphs.length ? c.paragraphs.map(pXml).join('') : pXml({ runs: [] })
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

  const grid = t.colWidthsDxa.map(w => `<w:gridCol w:w="${w}"/>`).join('')
  const rows = t.rows
    .map((r) => {
      const trPrParts: string[] = []
      if (r.isHeader) trPrParts.push('<w:tblHeader/>')
      if (r.heightTwip) trPrParts.push(`<w:trHeight w:val="${r.heightTwip}" w:hRule="atLeast"/>`)
      const trPr = trPrParts.length ? `<w:trPr>${trPrParts.join('')}</w:trPr>` : ''
      return `<w:tr>${trPr}${r.cells.map(tcXml).join('')}</w:tr>`
    })
    .join('')

  return `<w:tbl>
    <w:tblPr>
      <w:tblW w:w="${t.widthDxa}" w:type="dxa"/>
      <w:tblLayout w:type="fixed"/>
      ${tblBorders}
    </w:tblPr>
    <w:tblGrid>${grid}</w:tblGrid>
    ${rows}
  </w:tbl>`
}

export function packDocxArchive(bodyInnerXml: string, landscape: boolean): Uint8Array {
  const enc = new TextEncoder()
  const pgSz = landscape
    ? '<w:pgSz w:w="16838" w:h="11906" w:orient="landscape"/>'
    : '<w:pgSz w:w="11906" w:h="16838" w:orient="portrait"/>'
  const pgMar = landscape
    ? '<w:pgMar w:top="560" w:right="560" w:bottom="560" w:left="560" w:header="280" w:footer="280" w:gutter="0"/>'
    : '<w:pgMar w:top="680" w:right="680" w:bottom="680" w:left="680" w:header="300" w:footer="300" w:gutter="0"/>'

  const contentTypes = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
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
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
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
