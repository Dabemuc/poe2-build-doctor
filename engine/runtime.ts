import { decompressSync, gzipSync, strFromU8, unzipSync, zlibSync } from 'fflate'
import { LuaFactory } from 'wasmoon'
import type { CalculationConfig, DamageSnapshot, PlannerImport } from '../shared/analysis.ts'
import { analyseDamage } from './analysis.ts'
import { isBuildCode, maxCodeLength } from '../shared/build-input.ts'

export interface EngineManifest {
  version: string
  wasm: string
  bundle: string
}

const bytesFromBase64 = (value: string) => Uint8Array.from(atob(value), (char) => char.charCodeAt(0))

function bytesToBase64(value: Uint8Array): string {
  const chunks: string[] = []
  for (let offset = 0; offset < value.length; offset += 16384) {
    chunks.push(String.fromCharCode(...value.subarray(offset, offset + 16384)))
  }
  return btoa(chunks.join(''))
}

function compress(value: string, method: 'inflate' | 'gzip' | 'deflate') {
  try {
    const bytes = bytesFromBase64(value)
    if (method === 'inflate') return bytesToBase64(decompressSync(bytes))
    return bytesToBase64(method === 'gzip' ? gzipSync(bytes) : zlibSync(bytes))
  } catch {
    return ''
  }
}

export function decodeBuildCode(code: string): string {
  const value = code.trim()
  if (!isBuildCode(value)) throw new Error('This is not a valid Path of Building code.')

  const maxXmlLength = 8 * 1024 * 1024
  let xml: string
  try {
    const bytes = bytesFromBase64(value.replaceAll('-', '+').replaceAll('_', '/'))
    xml = strFromU8(decompressSync(bytes, { out: new Uint8Array(maxXmlLength) }))
  } catch {
    throw new Error('The Path of Building code could not be decoded.')
  }
  if (!/^(?:<\?xml[^?]*\?>\s*)?<PathOfBuilding2(?:\s[^>]*)?>[\s\S]*<\/PathOfBuilding2>\s*$/.test(xml.trim())) {
    throw new Error('Export a build from Path of Building 2 and paste its code here.')
  }
  return xml
}

export async function createRuntime(wasmUrl: string, sourceZip: Uint8Array) {
  const factory = new LuaFactory(wasmUrl)
  const module = await factory.getLuaModule()
  for (const [path, bytes] of Object.entries(unzipSync(sourceZip))) {
    factory.mountFileSync(module, `/pob/${path}`, bytes)
  }
  module.module.FS.chdir('/pob')

  const lua = await factory.createEngine({ injectObjects: false, enableProxy: false })
  const start = performance.now()
  lua.global.set('doctorNow', () => Math.floor(performance.now() - start))
  lua.global.set('doctorCompress', compress)
  try {
    lua.doFileSync('/pob/bridge.lua')
  } catch (error) {
    lua.global.close()
    throw error
  }

  const advanceCatalogue = lua.global.get('doctorAdvanceCatalogue') as () => boolean
  let closed = false
  let catalogueError: unknown
  const catalogue = (async () => {
    try {
      while (!closed) {
        await new Promise<void>((resume) => setTimeout(resume, 0))
        if (closed || !advanceCatalogue()) return
      }
    } catch (error) {
      catalogueError = error
    }
  })()

  async function loadXml(xml: string, name: string) {
    // PoB resolves default variant data against its catalogue for these
    // rarities. Builds that use neither can calculate during catalogue boot.
    if (/rarity:\s*(?:unique|relic)\b/i.test(xml)) {
      await catalogue
      if (catalogueError) throw catalogueError
    }
    lua.global.get('doctorLoadXml')(xml, name)
  }

  return {
    async loadBuildCode(code: string, name: string) {
      await loadXml(decodeBuildCode(code), name)
    },
    async loadPlannerFile(source: string, level?: number): Promise<PlannerImport> {
      if (source.length > maxCodeLength) throw new Error('The Build Planner file is too large.')
      if (level != null && (!Number.isInteger(level) || level < 1 || level > 100)) {
        throw new Error('Enter a character level between 1 and 100.')
      }
      const { xml, ...planner }: PlannerImport & { xml: string } = JSON.parse(
        lua.global.get('doctorConvertPlanner')(source.replace(/^\uFEFF/, ''), level ?? 0),
      )
      await loadXml(xml, planner.title)
      return planner
    },
    dps(): number {
      return lua.global.get('doctorDps')()
    },
    analyse(config: CalculationConfig) {
      const start = performance.now()
      lua.global.get('doctorConfigure')(config.preset, config.group ?? 0)
      const snapshot: DamageSnapshot = JSON.parse(lua.global.get('doctorReport')())
      return analyseDamage(config, snapshot, (modifier) => lua.global.get('doctorProbe')(modifier), start)
    },
    close() {
      closed = true
      lua.global.close()
    },
  }
}
