import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { mkdtemp, readFile, readdir, rm, writeFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'
import { gunzipSync } from 'node:zlib'
import { createRuntime, decodeBuildCode } from '../engine/runtime.ts'

const directory = 'public/engine'
const manifest = JSON.parse(await readFile(join(directory, 'manifest.json'), 'utf8'))
const temporary = await mkdtemp(join(tmpdir(), 'build-doctor-'))
const wasmPath = join(temporary, 'lua.wasm')
const xmlPath = join(temporary, 'build.xml')

function nativeDps(fixture) {
  const result = spawnSync(process.env.POB_NATIVE, [resolve('scripts/native-fixtures.lua')], {
    encoding: 'utf8',
    cwd: 'vendor/PathOfBuilding-PoE2/src',
    env: {
      ...process.env,
      LUA_PATH: '../runtime/lua/?.lua;../runtime/lua/?/init.lua;;',
      FIXTURE_MODE: 'compare',
      FIXTURE_NAME: fixture.name,
      FIXTURE_XML: xmlPath,
    },
  })
  assert.equal(result.status, 0, result.stderr || result.error?.message)
  const dps = Number(result.stdout.match(/^FIXTURE_DPS (.+)$/m)?.[1])
  assert(dps > 0, result.stdout)
  return dps
}

try {
  await writeFile(wasmPath, gunzipSync(await readFile(join(directory, manifest.wasm))))
  const runtime = await createRuntime(wasmPath, gunzipSync(await readFile(join(directory, manifest.bundle))))
  try {
    const fixtures = (await readdir('fixtures')).filter((name) => name.endsWith('.build.json'))
    assert(fixtures.length > 0, 'No build fixtures')
    for (const filename of fixtures) {
      const fixture = JSON.parse(await readFile(join('fixtures', filename), 'utf8'))
      runtime.loadBuildCode(fixture.code, fixture.name)
      const actual = runtime.dps()
      let expected = fixture.nativeDps
      if (process.env.POB_NATIVE) {
        await writeFile(xmlPath, decodeBuildCode(fixture.code))
        expected = nativeDps(fixture)
      }
      assert(Math.abs(actual - expected) <= expected * 0.0001, `${fixture.name}: ${actual} vs native ${expected}`)
      console.log(`${fixture.name}: WASM ${actual.toFixed(3)}, native ${expected.toFixed(3)} hit DPS`)
    }
  } finally {
    runtime.close()
  }
} finally {
  await rm(temporary, { recursive: true, force: true })
}
