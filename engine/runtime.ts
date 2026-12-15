import { decompressSync, gzipSync, strFromU8, unzipSync, zlibSync } from 'fflate'
import { LuaFactory } from 'wasmoon'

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
    return null
  }
}

export function decodeBuildCode(code: string): string {
  return strFromU8(decompressSync(bytesFromBase64(code.trim().replaceAll('-', '+').replaceAll('_', '/'))))
}

export async function createRuntime(wasmUrl: string, sourceZip: Uint8Array) {
  const factory = new LuaFactory(wasmUrl)
  const module = await factory.getLuaModule()
  for (const [path, bytes] of Object.entries(unzipSync(sourceZip))) {
    factory.mountFileSync(module, `/pob/${path}`, bytes)
  }
  module.module.FS.chdir('/pob')

  const lua = await factory.createEngine({ injectObjects: false, enableProxy: false })
  lua.global.set('doctorCompress', compress)
  try {
    lua.doFileSync('/pob/bridge.lua')
  } catch (error) {
    lua.global.close()
    throw error
  }

  return {
    loadBuildCode(code: string, name: string) {
      lua.global.get('doctorLoadXml')(decodeBuildCode(code), name)
    },
    dps(): number {
      return lua.global.get('doctorDps')()
    },
    close() {
      lua.global.close()
    },
  }
}
