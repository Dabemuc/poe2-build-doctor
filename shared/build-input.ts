export const maxCodeLength = 256 * 1024
export type BuildSource = { code: string } | { planner: string; level?: number }
const codePattern = /^[A-Za-z0-9_-]+={0,2}$/

export function isBuildCode(value: string) {
  return value.length >= 16 && value.length <= maxCodeLength && codePattern.test(value)
}

export type BuildLink = { provider: 'pobb.in' | 'poe.ninja'; url: URL }

export function parseBuildLink(value: string): BuildLink | undefined {
  if (value.length > 2048) return
  const bareDomain = /^(?:pobb\.in|poe2?\.ninja)\//i
  const url = URL.parse(bareDomain.test(value) ? `https://${value}` : value)
  if (!url || url.protocol !== 'https:' || url.username || url.password || url.port) return

  if (url.hostname === 'pobb.in') {
    const paste = url.pathname.match(/^\/(?:pob\/)?([\w-]{1,128})\/?$/)
    if (!paste) return
    return { provider: 'pobb.in', url: new URL(`https://pobb.in/pob/${paste[1]}`) }
  }

  if (url.hostname === 'poe.ninja' || url.hostname === 'poe2.ninja') {
    const isPoe2 = url.hostname === 'poe2.ninja' || url.pathname.startsWith('/poe2/')
    if (isPoe2) return { provider: 'poe.ninja', url }
  }
}

export const ninjaExportInstructions = 'Open the build on poe.ninja, copy its Path of Building import code, then paste that code here.'
