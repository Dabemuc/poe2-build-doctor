import { defineStore } from 'pinia'
import { ref } from 'vue'
import { isBuildCode, ninjaExportInstructions, parseBuildLink } from '../shared/build-input'

export const useBuildStore = defineStore('build', () => {
  const input = ref('')
  const name = ref('Imported build')
  const error = ref('')
  const busy = ref(false)

  async function resolveCode() {
    const value = input.value.trim()
    if (isBuildCode(value)) return value
    const link = parseBuildLink(value)
    if (link?.provider === 'poe.ninja') throw new Error(ninjaExportInstructions)
    if (!link) throw new Error('Paste a Path of Building 2 code or a public pobb.in link.')

    const query = new URLSearchParams({ url: link.url.href })
    const response = await fetch(`/api/build?${query}`)
    const body = await response.json().catch(() => ({}))
    if (response.ok && typeof body.code === 'string' && isBuildCode(body.code)) return body.code
    throw new Error(body.error || 'Could not import that link. Try pasting the PoB code.')
  }

  return { input, name, error, busy, resolveCode }
})
