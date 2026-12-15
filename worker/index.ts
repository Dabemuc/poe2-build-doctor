import { Hono } from 'hono'
import { isBuildCode, maxCodeLength, ninjaExportInstructions, parseBuildLink } from '../shared/build-input'

interface Bindings {
  BUILD_FETCH_CONTACT?: string
}

const app = new Hono<{ Bindings: Bindings }>()

async function readCode(response: Response) {
  if (!response.body) return
  const reader = response.body.getReader()
  const decoder = new TextDecoder()
  let length = 0
  let code = ''
  try {
    while (true) {
      const { done, value } = await reader.read()
      if (done) break
      length += value.byteLength
      if (length > maxCodeLength + 16) {
        await reader.cancel()
        return
      }
      code += decoder.decode(value, { stream: true })
    }
    code = (code + decoder.decode()).trim()
    if (isBuildCode(code)) return code
  } finally {
    reader.releaseLock()
  }
}

app.get('/api/build', async (context) => {
  const link = parseBuildLink(context.req.query('url') ?? '')
  if (!link) return context.json({ error: 'Enter a public pobb.in share link.' }, 400)
  if (link.provider === 'poe.ninja') return context.json({ error: ninjaExportInstructions }, 422)

  const cacheUrl = new URL('/api/build', context.req.url)
  cacheUrl.searchParams.set('url', link.url.href)
  const key = new Request(cacheUrl)
  const cache = await caches.open('poe2-build-links-v1')
  const cached = await cache.match(key).catch(() => undefined)
  if (cached) return cached

  try {
    const upstream = await fetch(link.url, {
      redirect: 'manual',
      signal: AbortSignal.timeout(8000),
      headers: {
        Accept: 'text/plain',
        'User-Agent': `PoE2 Build Doctor/0.1.0 (${context.env.BUILD_FETCH_CONTACT || 'https://github.com/Dabemuc/poe2-build-doctor'})`,
      },
    })
    if (!upstream.ok) {
      await upstream.body?.cancel()
      if (upstream.status === 404 || upstream.status === 410) {
        return context.json({ error: 'That pobb.in paste could not be found.' }, 404)
      }
      if (upstream.status === 429) {
        const retryAfter = upstream.headers.get('Retry-After')
        if (retryAfter) context.header('Retry-After', retryAfter)
        return context.json({ error: 'pobb.in is rate limiting imports. Try again later or paste a PoB code.' }, 429)
      }
      return context.json({ error: 'pobb.in could not provide this export. Try pasting the PoB code.' }, 502)
    }
    const code = await readCode(upstream)
    if (!code) return context.json({ error: 'This link did not return a Path of Building code.' }, 422)

    const result = context.json({ code }, 200, { 'Cache-Control': 'public, max-age=86400' })
    context.executionCtx.waitUntil(cache.put(key, result.clone()).catch(() => undefined))
    return result
  } catch {
    return context.json({ error: 'Could not reach pobb.in. Try again or paste the PoB code.' }, 502)
  }
})

export default app
