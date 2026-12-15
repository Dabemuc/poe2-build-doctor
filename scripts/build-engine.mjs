import { execFileSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { readFile, readdir, mkdir, unlink, writeFile } from 'node:fs/promises'
import { join } from 'node:path'
import { gzipSync } from 'node:zlib'
import { zipSync } from 'fflate'

const vendor = 'vendor/PathOfBuilding-PoE2'
const destination = 'public/engine'
const files = {}

async function addLuaFiles(directory, prefix = '', mount = '') {
  for (const entry of (await readdir(join(directory, prefix), { withFileTypes: true }))
    .sort((a, b) => a.name.localeCompare(b.name, 'en'))) {
    const path = prefix + entry.name
    if (entry.isDirectory()) {
      if (!['Assets', 'Export'].includes(path)) {
        await addLuaFiles(directory, path + '/', mount)
      }
    } else if (path.endsWith('.lua') || path.endsWith('/data.json')) {
      files[mount + path] = await readFile(join(directory, path))
    }
  }
}

async function emit(name, extension, data) {
  const compressed = gzipSync(data, { level: 9 })
  const hash = createHash('sha256').update(compressed).digest('hex').slice(0, 20)
  const filename = `${name}-${hash}.${extension}.gz`
  await writeFile(join(destination, filename), compressed)
  console.log(`${filename} (${(compressed.length / 1024 ** 2).toFixed(2)} MiB)`)
  return filename
}

await mkdir(destination, { recursive: true })
await addLuaFiles(join(vendor, 'src'))
await addLuaFiles(join(vendor, 'runtime/lua'), '', 'runtime/')
for (const path of ['manifest.xml', 'LICENSE.md']) {
  files[path] = await readFile(join(vendor, path))
}
const version = /<Version number="([^"]+)"/.exec(files['manifest.xml'].toString())?.[1]
if (!version) throw new Error('PoB version missing from its manifest')
for (const path of ['analysis.lua', 'bridge.lua', 'compat.lua', 'damage-breakdown.lua', 'damage-flow.lua', 'planner-import.lua']) {
  files[path] = await readFile(join('engine', path))
}
// The browser copy adds Lua compatibility, catalogue yielding and breakdown
// observations. The submodule stays usable as a native reference.
const syntaxPatch = await readFile('engine/lua54-syntax.patch', 'utf8')
for (const patch of syntaxPatch.split(/(?=^--- a\/)/m).filter(Boolean)) {
  const path = patch.match(/^--- a\/(.+)/)[1]
  files[path] = execFileSync('patch', ['-s', '-F', '0', '-r', '/dev/null', '-o', '-', join(vendor, 'src', path)], {
    input: patch,
  })
}
const sourceZip = zipSync(files, { level: 0, mtime: new Date(2000, 0, 1) })
const bundle = await emit('pob', 'bundle', sourceZip)
const wasm = await emit('lua', 'wasm', await readFile('node_modules/wasmoon/dist/glue.wasm'))
const notices = [
  ['Path of Building 2', files['LICENSE.md']],
  ['Wasmoon', await readFile('node_modules/wasmoon/LICENSE')],
  ['fflate', await readFile('node_modules/fflate/LICENSE')],
]
await writeFile(join(destination, 'engine-licenses.txt'), notices
  .map(([project, license]) => `${project}\n\n${license}`)
  .join('\n\n'))
await writeFile(join(destination, 'manifest.json'), JSON.stringify({ version, wasm, bundle }) + '\n')

for (const filename of await readdir(destination)) {
  if (/^(pob-[a-f0-9]{20}\.bundle|lua-[a-f0-9]{20}\.wasm)\.gz$/.test(filename) &&
      filename !== wasm && filename !== bundle) {
    await unlink(join(destination, filename))
  }
}
