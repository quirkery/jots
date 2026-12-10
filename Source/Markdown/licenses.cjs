const {readdirSync, readFileSync, writeFileSync} = require('node:fs')
const {join} = require('node:path')
const {packages} = require('./package-lock.json')

const licenses = new Map()
for (const [path, info] of Object.entries(packages)) {
  if (!path || info.dev) continue
  const license = readdirSync(path).find(file => /^licen[cs]e(?:\.[a-z]+)?$/i.test(file))
  if (!license) throw new Error('Missing license for ' + path)
  const notice = readFileSync(join(path, license), 'utf8').trim()
  const label = path.split('node_modules/').at(-1) + '@' + info.version
  if (!licenses.has(notice)) licenses.set(notice, [])
  licenses.get(notice).push(label)
}
const sections = [...licenses].map(([notice, labels]) => labels.join('\n') + '\n\n' + notice)
writeFileSync('../Resources/GFM-LICENSES.txt', sections.join('\n\n-----\n\n') + '\n')
