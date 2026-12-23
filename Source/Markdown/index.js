import {toHtml} from 'hast-util-to-html'
import {defaultHandlers, toHast} from 'mdast-util-to-hast'
import remarkGfm from 'remark-gfm'
import remarkParse from 'remark-parse'
import {unified} from 'unified'

const parser = unified().use(remarkParse).use(remarkGfm)
const cardMarker = '<!-- jots:card -->'
const minCardHeight = 96
const maxCardHeight = 16000
const tagPattern = /<!-- jots:card((?:[ \t]+(?:first|folded|height=\d+|(?:bg|fg)=#[\da-fA-F]{6}))*)[ \t]+-->/
const element = (tagName, properties, children) => ({type: 'element', tagName, properties, children})
const text = value => ({type: 'text', value})

function parseTag(value) {
  const match = value.trim().match(tagPattern)
  if (!match || match[0] !== value.trim()) return
  const attributes = new Map(match[1].trim().split(/[ \t]+/).map(attribute => attribute.split('=')))
  const height = Number(attributes.get('height'))
  return {first: attributes.has('first'), folded: attributes.has('folded'),
    height: height >= minCardHeight && height <= maxCardHeight ? height : undefined,
    bg: attributes.get('bg'), fg: attributes.get('fg'), hasLayout: !!match[1]}
}

function writeTag(line, {first = false, folded = false, height, bg, fg} = {}) {
  const original = line && parseTag(line)
  if (original && original.first === first && original.folded === folded &&
    original.height === height && original.bg === bg && original.fg === fg) return line
  const tag = '<!-- jots:card' + (first ? ' first' : '') + (folded ? ' folded' : '') +
    (height === undefined ? '' : ' height=' + height) +
    (bg ? ' bg=' + bg : '') + (fg ? ' fg=' + fg : '') + ' -->'
  return line ? line.replace(tagPattern, tag) : tag
}

function headerOffset(source) {
  const bom = source.startsWith('\uFEFF') ? 1 : 0
  // Keep YAML front matter at the beginning for other Markdown readers.
  const frontMatter = source.slice(bom).match(/^---[ \t]*(?:\r\n|[\r\n])([\s\S]*?)^(?:---|\.\.\.)[ \t]*(?:\r\n|[\r\n]|$)/m)
  if (frontMatter?.index !== 0) return bom
  const body = frontMatter[1].trimStart()
  if (/^<!-- jots:card\b/m.test(body)) return bom
  return !body || /^(?:#|\{|\[|-\s|[^\r\n]+:(?:[ \t\r\n]|$))/.test(body)
    ? bom + frontMatter[0].length : bom
}

function split(source) {
  const cards = []
  const separators = []
  const offsets = []
  const headerAt = headerOffset(source)
  const headerLine = source.slice(headerAt).match(/^[^\r\n]+(?:\r\n|[\r\n]|$)/)?.[0] ?? ''
  const firstTag = headerLine.startsWith('<!--') && parseTag(headerLine)
  const header = firstTag?.first ? headerLine : ''
  const layouts = [header ? firstTag : {}]
  const firstBody = block => header ? block.slice(0, headerAt) + block.slice(headerAt + header.length) : block
  let start = 0
  for (const node of parser.parse(source).children) {
    const layout = node.type === 'html' && parseTag(node.value)
    if (!layout || layout.first) continue
    const offset = node.position.start.offset
    if (offset < headerAt + header.length && (headerAt > 1 || header)) continue
    const lineStart = offset === 0 ? 0 : Math.max(
      source.lastIndexOf('\r', offset - 1), source.lastIndexOf('\n', offset - 1)
    ) + 1
    const newlineAfter = /\r\n|[\r\n]/.exec(source.slice(node.position.end.offset))
    const end = newlineAfter
      ? node.position.end.offset + newlineAfter.index + newlineAfter[0].length
      : source.length
    if (source.slice(lineStart, end).trim() !== node.value.trim()) continue

    // Keep the original separator bytes so a checkbox toggles only its marker.
    const raw = source.slice(start, lineStart)
    const before = cards.length === 0 ? firstBody(raw) : raw
    const adjacentHeader = cards.length === 0 && header && raw.endsWith(header)
    const newline = adjacentHeader ? '' : before.match(/(?:\r\n|[\r\n])$/)?.[0] ?? ''
    cards.push(before.slice(0, before.length - newline.length))
    separators.push(newline + source.slice(lineStart, end))
    offsets.push(offset)
    layouts.push(layout)
    start = end
  }
  const remaining = source.slice(start)
  cards.push(cards.length === 0 ? firstBody(remaining) : remaining)
  return {cards, separators, offsets, header, layouts}
}

function definitions(source) {
  return parser.parse(source).children
    .filter(node => node.type === 'definition' || node.type === 'footnoteDefinition')
    .map(node => ({key: node.type + ':' + node.identifier, source: source.slice(node.position.start.offset, node.position.end.offset)}))
}

const generatedFooter = node => node.type === 'element' && node.properties.dataFootnotes !== undefined

function render(source, sharedDefinitions = [], editing = false, trackInline = false, imageHost = 'document') {
  // Put shared definitions before the card so they stay outside any open fence.
  const original = parser.parse(source)
  const defined = new Set(original.children
    .filter(node => node.type === 'definition' || node.type === 'footnoteDefinition')
    .map(node => node.type + ':' + node.identifier))
  const external = sharedDefinitions.filter(({key}) => {
    if (defined.has(key)) return false
    defined.add(key)
    return true
  })
  const prefix = external.length ? external.map(definition => definition.source).join('\n\n') + '\n\n' : ''
  const tree = prefix ? parser.parse(prefix + source) : original
  const documentTree = toHast(tree, {
    footnoteLabel: '脚注',
    footnoteBackLabel: '返回正文',
    handlers: {
      code(state, node) {
        const button = element('button', {
          type: 'button', className: 'copy-code', contentEditable: 'false', ariaLabel: '复制代码', title: '复制代码'
        }, [text('复制')])
        const pre = element('pre', {dataLanguage: node.lang ?? '', dataMeta: node.meta ?? ''}, [
          element('code', {}, [text(node.value)])
        ])
        const block = element('div', {className: 'code-block'}, [button, pre])
        state.patch(node, block)
        return block
      },
      html(state, node, parent) {
        if (parent.type !== 'root') return text(node.value)
        const layout = parseTag(node.value)
        if (editing && layout && !layout.first) {
          const divider = element('div', {className: 'card-marker', dataCardTag: node.value.trim(), contentEditable: 'false'}, [text('卡片分隔符')])
          state.patch(node, divider)
          return divider
        }
        if (/^<!--[^]*-->$/.test(node.value.trim())) return
        const block = element('p', {}, [text(node.value)])
        state.patch(node, block)
        return block
      },
      listItem(state, node, parent) {
        const item = defaultHandlers.listItem(state, node, parent)
        if (typeof node.checked !== 'boolean') return item
        const paragraph = item.children.find(child => child.tagName === 'p')
        const checkbox = (paragraph?.children ?? item.children).find(child => child.tagName === 'input')
        const start = node.position.start.offset - prefix.length
        const marker = source.slice(start).match(/^(?:[-+*]|\d{1,9}[.)])[ \t]+\[([ xX])\]/)
        if (checkbox && start >= 0 && marker) {
          checkbox.properties = {
            type: 'checkbox',
            checked: node.checked,
            dataTaskOffset: start + marker[0].length - 2,
            contentEditable: 'false',
            ariaLabel: '切换待办状态'
          }
        }
        return item
      },
      break(state, node) {
        const result = defaultHandlers.break(state, node)
        result[0].properties.dataHardBreak = ''
        return result
      },
      footnoteReference(state, node) {
        const reference = defaultHandlers.footnoteReference(state, node)
        reference.children[0].properties.dataFootnoteLabel = node.label ?? node.identifier
        return reference
      },
      image(state, node) {
        const image = defaultHandlers.image(state, node)
        image.properties.dataMarkdownURL = node.url
        return image
      },
      imageReference(state, node) {
        const image = defaultHandlers.imageReference(state, node)
        if (image.type === 'element' && image.tagName === 'img') image.properties.dataMarkdownURL = image.properties.src
        return image
      },
      linkReference(state, node) {
        const link = defaultHandlers.linkReference(state, node)
        if (link.type === 'element' && link.tagName === 'a') link.properties.dataReference = node.label ?? node.identifier
        return link
      }
    }
  })

  function prepare(node, parent) {
    if (node.type !== 'element') return
    if (node.tagName === 'a') {
      const href = node.properties.href
      if (href && !/^(?:https?:|mailto:|#)/i.test(href)) {
        node.properties.dataMarkdownURL = href
        delete node.properties.href
      }
    } else if (node.tagName === 'img') {
      const url = node.properties.src
      if (url && !/^https:\/\//i.test(url)) {
        if (!/^(?:[a-z][a-z0-9+.-]*:|\/)/i.test(url)) {
          node.properties.src = 'jots-image://' + imageHost + '/' + url
        } else {
          delete node.properties.src
        }
      }
      node.properties.referrerPolicy = 'no-referrer'
    }
    if (node.position && (parent === documentTree ||
      (trackInline && ['strong', 'em', 'del', 'code'].includes(node.tagName) && parent.tagName !== 'pre'))) {
      node.properties.dataMdStart = node.position.start.offset - prefix.length
      node.properties.dataMdEnd = node.position.end.offset - prefix.length
    } else if (generatedFooter(node)) {
      node.properties.contentEditable = 'false'
    }
    node.children = node.children.filter(child => child.type !== 'text' || child.value !== '\n' ||
      !['ul', 'ol', 'li', 'blockquote', 'table', 'thead', 'tbody', 'tr'].includes(node.tagName))
    node.children.forEach(child => prepare(child, node))
  }

  documentTree.children = documentTree.children.filter(node => node.type === 'element')
  for (const node of documentTree.children) prepare(node, documentTree)
  return toHtml(documentTree)
}

globalThis.jotsMarkdown = {cardMarker, minCardHeight, maxCardHeight, headerOffset, writeTag, split, definitions, render}
