import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { mkdtemp, readFile, readdir, rm, writeFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'
import { deflateSync } from 'node:zlib'
import { decodeEngineAsset } from '../engine/assets.ts'
import { createRuntime, decodeBuildCode } from '../engine/runtime.ts'
import { layerLabels } from '../shared/analysis.ts'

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
  const compressedWasm = await new Response(await readFile(join(directory, manifest.wasm))).arrayBuffer()
  const wasm = await decodeEngineAsset(compressedWasm, 'wasm')
  // Exercise the same already-decoded payload Fetch returns on Vite.
  assert.deepEqual(await decodeEngineAsset(wasm, 'wasm'), wasm)
  await writeFile(wasmPath, new Uint8Array(wasm))
  const compressedBundle = await new Response(await readFile(join(directory, manifest.bundle))).arrayBuffer()
  const bundle = await decodeEngineAsset(compressedBundle, 'bundle')
  const runtime = await createRuntime(wasmPath, new Uint8Array(bundle))
  try {
    const fixtures = (await readdir('fixtures')).filter((name) => name.endsWith('.build.json'))
    assert(fixtures.length > 0, 'No build fixtures')
    for (const filename of fixtures) {
      const fixture = JSON.parse(await readFile(join('fixtures', filename), 'utf8'))
      await runtime.loadBuildCode(fixture.code, fixture.name)
      const actual = runtime.dps()
      let expected = fixture.nativeDps
      if (process.env.POB_NATIVE) {
        await writeFile(xmlPath, decodeBuildCode(fixture.code))
        expected = nativeDps(fixture)
      }
      assert(Math.abs(actual - expected) <= expected * 0.0001, `${fixture.name}: ${actual} vs native ${expected}`)
      const report = runtime.analyse({ preset: 'boss' })
      const { damageStages } = report
      let running
      for (const id of Object.keys(layerLabels)) {
        const stage = damageStages[id]
        if (!stage) continue
        if (running != null) {
          assert(Math.abs(stage.input - running) < Math.max(1, running) * 1e-9, `${id} must start at the previous output`)
        }
        running = stage.output
      }
      assert.equal(running, report.dps, 'The last stage must equal PoB hit DPS')
      assert.equal(damageStages.accuracy.unit, 'attempt')
      assert.equal(damageStages.speed.unit, 'dps')
      const divisor = report.damageHandMode === 'average' ? 2 : 1
      for (const id of ['base', 'conversion', 'increased', 'more', 'mitigation', 'taken']) {
        const components = report.layerBreakdowns[id].filter(({ component }) => component)
        const sum = components.reduce((total, { stage }) => total + stage.output, 0) / divisor
        assert(Math.abs(sum - damageStages[id].output) < Math.max(1, sum) * 1e-9, `${id} cards must reconcile with the layer total`)
      }
      assert(report.character.className, 'The report should identify the character class')
      if (filename === 'crit.build.json') {
        assert.equal(report.character.gear.length, 1)
        const { slotId, name, base, rarity, weaponSet, details } = report.character.gear[0]
        assert.deepEqual({ slotId, name, base, rarity, weaponSet }, {
          slotId: 'Weapon 1', name: 'Lifesprig', base: 'Attuned Wand', rarity: 'UNIQUE', weaponSet: 1,
        })
        assert.equal(details.category, 'Wand')
        assert(details.modifiers.some(({ lines }) => lines.some(({ text }) => text === '10% increased Cast Speed')))
        // Add a gear mod and a path from Ranger's Evasion start to +10% Damage.
        const damagePath = '50459,13828,1140,15507,48401,10909,16489,48568,26786,42250,16484,18923,61976,2200'
        const withSources = decodeBuildCode(fixture.code)
          .replace('10% increased Cast Speed', '10% increased Cast Speed\n20% increased Damage')
          .replace('nodes="50459"', `nodes="${damagePath}"`)
        await runtime.loadBuildCode(deflateSync(withSources).toString('base64url'), fixture.name)
        const attributed = runtime.analyse({ preset: 'boss' })
        const sources = attributed.layerBreakdowns.increased[0].sources
        assert.deepEqual(sources.map(({ label, total }) => [label, total]), [
          ['Equipment and jewels', 20], ['Passive tree', 10],
        ])
        assert(Math.abs(attributed.layers.increased - 1.3) < 1e-10)
      }
      if (filename === 'spell.build.json') assert.deepEqual(report.character.gear, [])
      assert(report.dps > 0 && report.layers.base > 0, `Missing hit data for ${fixture.name}`)
      assert(report.probes.some(({ id, gain }) => id === 'more' && gain > 0))
      assert.equal(report.probes.some(({ id }) => id === 'accuracy'), report.attack)
      if (filename === 'attack.build.json') assert.equal(report.attack, true)
      if (filename === 'totem.build.json') assert.equal(report.totem, true)
      if (filename === 'non-crit.build.json') {
        assert.equal(report.layers.crit, 1)
        assert(report.probes.filter(({ id }) => id.startsWith('crit-')).every(({ gain }) => gain === 0))
      }
      if (filename === 'spell.build.json') {
        const map = runtime.analyse({ preset: 'map' })
        assert(map.dps > report.dps)
        assert.equal(runtime.analyse({ preset: 'boss' }).dps, report.dps, 'Probes must preserve the baseline')
        const other = report.choices.find(({ name }) => name === 'Frostbolt')
        assert(other, 'The fixture should offer its second socket group')
        assert.equal(runtime.analyse({ preset: 'boss', group: other.id }).skill, 'Frostbolt')
      }
      console.log(`${fixture.name}: WASM ${actual.toFixed(3)}, native ${expected.toFixed(3)} hit DPS · report ${Math.round(report.calculationMs)} ms`)
    }

    const planner = await runtime.loadPlannerFile(JSON.stringify({
      name: 'Planner smoke test',
      ascendancy: 'Shadow1',
      passives: ['attack_speed25'],
      skills: [{
        id: 'Metadata/Items/Gems/SkillGemBladeOfNight',
        additional_text: 'Level 13',
        support_skills: ['Metadata/Items/Gems/SupportGemBrutalityTwo', 'Metadata/Items/Gem/SupportGemImpale', { id: 'UnknownSupport' }],
      }],
      inventory_slots: [
        { inventory_id: 'Weapon1', additional_text: 'Charged Dirk\n1. 85% increased Physical Damage\n2. +1 to Shade Limit' },
        { inventory_id: 'Offhand1', additional_text: 'Any dagger with attack speed' },
        { inventory_id: 'Ring1', additional_text: 'Iron Ring', level_interval: [75, 100] },
        { inventory_id: 'Amulet1', unique_name: 'Ligurium Talisman' },
        { inventory_id: 'Boots1', unique_name: 'Unknown planner unique' },
        { inventory_id: 'Charm1', slot_x: 1, additional_text: 'Thawing Charm' },
      ],
    }), 61)
    const imported = runtime.analyse({ preset: 'boss' })
    assert.equal(planner.title, 'Planner smoke test')
    assert.equal(planner.inferredLevel, false)
    assert.deepEqual(planner.notes.map(({ modelled }) => modelled), [true, false, true, false, true])
    assert.deepEqual(planner.warnings, ['Unknown support: UnknownSupport',
      'Unique gear unavailable in this PoB version: Unknown planner unique'])
    assert.equal(imported.character.level, 61)
    assert.equal(imported.character.ascendancy, 'Assassin')
    assert.equal(imported.character.gear[0]?.base, 'Charged Dirk')
    assert(imported.character.gear.some(({ slot, name }) => slot === 'Amulet' && name === 'Ligurium Talisman'))
    assert(imported.character.gear.some(({ slot, name }) => slot === 'Charm 2' && name === 'Thawing Charm'))
    assert(imported.unsupported.some(({ text }) => text === '+1 to Shade Limit'))
    assert.equal(imported.skill, 'Blade of Night')
    assert(imported.dps > 0 && imported.layers.conversion > 1, 'Import should apply the weapon and Brutality support')
    assert(imported.mechanicEvidence.some(({ source, kind }) => source === 'Blade of Night · Impale' && kind === 'support'))
    await assert.rejects(() => runtime.loadPlannerFile('{"name": "Bad plan", "skills": {}}'), /Skills must be a list/)
    console.log('Build Planner: imports gear and skills, preserves notes, and validates malformed files.')
  } finally {
    runtime.close()
  }
} finally {
  await rm(temporary, { recursive: true, force: true })
}
