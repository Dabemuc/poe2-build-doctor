import { execFileSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { readFile, readdir, mkdir, writeFile } from 'node:fs/promises'
import { join } from 'node:path'
import { gzipSync } from 'node:zlib'
import { zipSync } from 'fflate'

const vendor = 'vendor/PathOfBuilding-PoE2'
const destination = 'public/engine'
const version = '0.26.0'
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
for (const path of ['bridge.lua', 'compat.lua']) {
  files[path] = await readFile(join('engine', path))
}
// The release uses recent LuaJIT syntax. Translate only those expressions in
// the packaged copy, keeping the submodule usable for native reference runs.
const syntaxPatch = await readFile('engine/lua54-syntax.patch', 'utf8')
for (const patch of syntaxPatch.split(/(?=^--- a\/)/m).filter(Boolean)) {
  const path = patch.match(/^--- a\/(.+)/)[1]
  files[path] = execFileSync('patch', ['-s', '-F', '0', '-o', '-', join(vendor, 'src', path)], {
    input: patch,
  })
}
const sourceZip = zipSync(files, { level: 0, mtime: new Date(2000, 0, 1) })
const bundle = await emit('pob', 'bundle', sourceZip)
const wasm = await emit('lua', 'wasm', await readFile('node_modules/wasmoon/dist/glue.wasm'))
await writeFile(join(destination, 'pob-license.txt'), files['LICENSE.md'])
await writeFile(join(destination, 'manifest.json'), JSON.stringify({ version, wasm, bundle }) + '\n')
