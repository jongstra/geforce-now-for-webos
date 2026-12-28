'use strict'
// Use the project's locked tar dependency to normalize order and metadata.
// Never include the builder's profile, symlinks or machine-local npm state.
const fs = require('node:fs')
const path = require('node:path')
const [root, archive] = process.argv.slice(2)
const tar = require(path.join(root, 'node_modules', 'tar'))
const entries = []
const omit = new Set([
  'files/conf/webos_emul',
  'lib/com.sdk.ares.hostedapp.ipk',
  'lib/com.sdk.ares.signage.hostedapp.ipk',
  'node_modules/.package-lock.json',
  'node_modules/ssh2/test',
  'node_modules/ssh2/util/pagent.exe'
])

function collect(dir) {
  for (const name of fs.readdirSync(path.join(root, dir)).sort()) {
    const rel = path.join(dir, name)
    if (omit.has(rel)) continue
    const location = path.join(root, rel)
    const stat = fs.lstatSync(location)
    if (stat.isDirectory()) {
      fs.chmodSync(location, rel === '.ssh' ? 0o700 : 0o755)
      entries.push(rel)
      collect(rel)
    } else if (stat.isFile()) {
      // The app starts the scripts with Node. No executable files are needed.
      fs.chmodSync(location, 0o644)
      entries.push(rel)
    } else {
      throw new Error('Unexpected non-regular file in runtime: ' + rel)
    }
  }
}

collect('')
tar.create({
  cwd: root, file: archive, gzip: true, noDirRecurse: true, noMtime: true,
  portable: true, strict: true, sync: true
}, entries)
