import { expose } from 'comlink'
import type { CalculationConfig } from '../shared/analysis'
import { createRuntime, type EngineManifest } from '../engine/runtime'

const engineBase = new URL('/engine/', self.location.origin)
let runtime: ReturnType<typeof initialise> | undefined

async function engineAsset(name: string): Promise<ArrayBuffer> {
  const request = new Request(new URL(name, engineBase))
  const cache = await caches.open('poe2-build-doctor-engine-v1').catch(() => undefined)
  const cached = await cache?.match(request).catch(() => undefined)
  const response = cached ?? await fetch(request)
  if (!response.ok || !response.body) {
    throw new Error('The engine files could not be downloaded.')
  }

  const compressed = response.clone()
  try {
    const bytes = await new Response(
      response.body.pipeThrough(new DecompressionStream('gzip')),
    ).arrayBuffer()
    if (!cached) await cache?.put(request, compressed).catch(() => undefined)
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

  const [wasm, source] = await Promise.all([engineAsset(manifest.wasm), engineAsset(manifest.bundle)])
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
  async loadBuild(code: string, name: string) {
    const { engine } = await getEngine()
    await engine.loadBuildCode(code, name)
  },
  async calc(config: CalculationConfig = { preset: 'boss' }) {
    const { engine, version } = await getEngine()
    return { ...engine.analyse(config), version }
  },
}

export type EngineWorker = typeof api
expose(api)
