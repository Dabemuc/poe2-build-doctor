import { defineStore } from 'pinia'
import { ref, shallowRef } from 'vue'
import { isBuildCode, maxCodeLength, type BuildSource } from '../shared/build-input'
import type { AnalysedBuild } from './analysis-store'

const keyPrefix = 'poe2-build-doctor:saved-build:v1:'
export const maxSavedBuildNameLength = 100

export interface SavedBuild {
  id: string
  name: string
  source: BuildSource
  group?: number
  savedAt: number
}

function record(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null
}

function validSource(value: unknown): value is BuildSource {
  if (!record(value)) return false
  if (typeof value.code === 'string') return isBuildCode(value.code)
  return typeof value.planner === 'string' && value.planner.length > 0 && value.planner.length <= maxCodeLength &&
    (value.level === undefined || (typeof value.level === 'number' && Number.isInteger(value.level) && value.level >= 1 && value.level <= 100))
}

function readEntry(raw: string, id: string): SavedBuild | undefined {
  try {
    const value: unknown = JSON.parse(raw)
    if (!record(value) || typeof value.name !== 'string' || !value.name.trim() ||
        typeof value.savedAt !== 'number' || !Number.isFinite(value.savedAt) || !validSource(value.source)) return

    const group = typeof value.group === 'number' && Number.isSafeInteger(value.group) && value.group > 0
      ? value.group
      : undefined
    return { id, name: value.name, source: value.source, group, savedAt: value.savedAt }
  } catch {
    return undefined
  }
}

function sameSource(first: BuildSource, second: BuildSource) {
  if ('code' in first) {
    return 'code' in second && first.code.trim().replace(/=+$/, '') === second.code.trim().replace(/=+$/, '')
  }
  return 'planner' in second && first.level === second.level && first.planner.trim() === second.planner.trim()
}

export const useSavedBuildsStore = defineStore('saved-builds', () => {
  const entries = shallowRef<SavedBuild[]>([])
  const error = ref('')

  function findSaved(build: AnalysedBuild) {
    return entries.value.find((entry) => entry.id === build.savedId)
      ?? entries.value.find((entry) => sameSource(entry.source, build.source))
  }

  function refresh() {
    try {
      const storage = window.localStorage
      const next: SavedBuild[] = []
      for (let index = 0; index < storage.length; index++) {
        const key = storage.key(index)
        if (!key?.startsWith(keyPrefix)) continue
        const raw = storage.getItem(key)
        const entry = raw && readEntry(raw, key.slice(keyPrefix.length))
        if (entry) next.push(entry)
      }
      entries.value = next.sort((a, b) => b.savedAt - a.savedAt)
      error.value = ''
    } catch {
      error.value = 'Saved builds are unavailable. This browser profile may be blocking local storage.'
    }
  }

  function save(build: AnalysedBuild, inputName: string) {
    const name = inputName.trim()
    if (!name || name.length > maxSavedBuildNameLength) {
      throw new Error(`Enter a build name between 1 and ${maxSavedBuildNameLength} characters.`)
    }

    try {
      const id = window.crypto.randomUUID()
      const entry = { name, source: build.source, group: build.report.selectedGroup || undefined, savedAt: Date.now() }
      window.localStorage.setItem(keyPrefix + id, JSON.stringify(entry))
    } catch {
      throw new Error('Could not save this build. Browser storage may be full or unavailable.')
    }
    refresh()
  }

  function remove(id: string) {
    try {
      window.localStorage.removeItem(keyPrefix + id)
      refresh()
    } catch {
      error.value = 'Could not remove this build. Browser storage is unavailable.'
    }
  }

  function onStorage(event: StorageEvent) {
    if (event.key === null || event.key.startsWith(keyPrefix)) refresh()
  }

  return { entries, error, findSaved, refresh, save, remove, onStorage }
})
