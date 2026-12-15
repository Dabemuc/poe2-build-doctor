import { expose } from 'comlink'
import type { CalculationConfig, PlannerImport } from '../shared/analysis'
import type { BuildSource } from '../shared/build-input'
import { decodeEngineAsset } from '../engine/assets'
import { createRuntime, type EngineManifest } from '../engine/runtime'

const engineBase = new URL('/engine/', self.location.origin)
let runtime: ReturnType<typeof initialise> | undefined
let loadedBuildId: number | undefined
let planner: PlannerImport | undefined

async function engineAsset(name: string, kind: 'wasm' | 'bundle'): Promise<ArrayBuffer> {
  const request = new Request(new URL(name, engineBase))
  const cache = await caches.open('poe2-build-doctor-engine-v1').catch(() => undefined)
  const cached = await cache?.match(request).catch(() => undefined)
  const response = cached ?? await fetch(request)
  if (!response.ok || !response.body) {
    throw new Error('The engine files could not be downloaded.')
  }

  const cacheResponse = !cached && cache ? response.clone() : undefined
  try {
    const bytes = await decodeEngineAsset(await response.arrayBuffer(), kind)
    if (cacheResponse) await cache?.put(request, cacheResponse).catch(() => undefined)
    return bytes
  } catch (error) {
    if (cached) await cache?.delete(request).catch(() => undefined)
    throw error
  }
}

async function initialise() {
  const response = await fetch(new URL('manifest.json', engineBase), { cache: 'no-cache' })
  if (!response.ok) throw new Error('The engine manifest could not be downloaded.')
  const manifest: EngineManifest = await response.json()
  if (!/^lua-[a-f0-9]{20}\.wasm\.gz$/.test(manifest.wasm) ||
      !/^pob-[a-f0-9]{20}\.bundle\.gz$/.test(manifest.bundle)) {
    throw new Error('The engine manifest is invalid.')
  }

  const [wasm, source] = await Promise.all([
    engineAsset(manifest.wasm, 'wasm'),
    engineAsset(manifest.bundle, 'bundle'),
  ])
  const wasmUrl = URL.createObjectURL(new Blob([wasm], { type: 'application/wasm' }))
  try {
    return { engine: await createRuntime(wasmUrl, new Uint8Array(source)), version: manifest.version }
  } finally {
    URL.revokeObjectURL(wasmUrl)
  }
}

function getEngine() {
  runtime ??= initialise().catch((error) => {
    runtime = undefined
    throw error
  })
  return runtime
}

const api = {
  async init() {
    return (await getEngine()).version
  },
  async analyse(build: { id: number; source: BuildSource; name: string }, config: CalculationConfig) {
    const { engine, version } = await getEngine()
    try {
      if (loadedBuildId !== build.id) {
        const { source } = build
        if ('planner' in source) planner = await engine.loadPlannerFile(source.planner, source.level)
        else {
          await engine.loadBuildCode(source.code, build.name)
          planner = undefined
        }
        loadedBuildId = build.id
      }
      return { ...engine.analyse(config), version, planner }
    } catch (error) {
      loadedBuildId = undefined
      throw error
    }
  },
}

export type EngineWorker = typeof api
expose(api)
