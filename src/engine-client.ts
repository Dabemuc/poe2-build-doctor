import { wrap } from 'comlink'
import type { EngineWorker } from './engine.worker'

const worker = new Worker(new URL('./engine.worker.ts', import.meta.url), { type: 'module' })

export const engine = wrap<EngineWorker>(worker)
