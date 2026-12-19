import { defineStore } from 'pinia'
import { ref, shallowRef } from 'vue'
import type { AnalysisReport, CalculationConfig, EnemyPreset } from '../shared/analysis'
import type { BuildSource } from '../shared/build-input'
import { engine } from './engine-client'

export interface AnalysedBuild {
  id: number
  source: BuildSource
  name: string
  savedName?: string
  report: AnalysisReport
}

export const useAnalysisStore = defineStore('analysis', () => {
  const builds = shallowRef<AnalysedBuild[]>([])
  const version = ref('')
  const preset = ref<EnemyPreset>('boss')
  const busy = ref(false)
  const error = ref('')
  let nextId = 1

  async function warmUp() {
    try {
      version.value = await engine.init()
    } catch {
      if (!busy.value && !builds.value.length) error.value = 'Path of Building could not start. Submit a build to retry.'
    }
  }

  async function calculate({ id, source, name }: Omit<AnalysedBuild, 'report'>, config: CalculationConfig) {
    const { version: engineVersion, ...report } = await engine.analyse({ id, source, name }, config)
    version.value = engineVersion
    return report
  }

  async function add(source: BuildSource, name: string, saved?: { name: string; group?: number }) {
    if (busy.value) return
    busy.value = true
    error.value = ''
    try {
      const id = nextId++
      const report = await calculate({ id, source, name }, { preset: preset.value, group: saved?.group })
      builds.value = [...builds.value, { id, source, name, savedName: saved?.name, report }]
      return id
    } finally {
      busy.value = false
    }
  }

  async function recalculate(update: () => Promise<void>) {
    if (busy.value) return
    busy.value = true
    error.value = ''
    try {
      await update()
    } catch (cause) {
      error.value = cause instanceof Error ? cause.message : 'The build could not be recalculated.'
    } finally {
      busy.value = false
    }
  }

  function changeSkill(id: number, group: number) {
    return recalculate(async () => {
      const build = builds.value.find((entry) => entry.id === id)
      if (!build) return
      const report = await calculate(build, { preset: preset.value, group })
      builds.value = builds.value.map((entry) => entry.id === id ? { ...entry, report } : entry)
    })
  }

  function changePreset(next: EnemyPreset) {
    if (preset.value === next) return
    return recalculate(async () => {
      const updated: AnalysedBuild[] = []
      for (const build of builds.value) {
        const report = await calculate(build, { preset: next, group: build.report.selectedGroup || undefined })
        updated.push({ ...build, report })
      }
      builds.value = updated
      preset.value = next
    })
  }

  function remove(id: number) {
    if (!busy.value) builds.value = builds.value.filter((build) => build.id !== id)
  }

  function reset() {
    builds.value = []
    preset.value = 'boss'
    error.value = ''
  }

  return { builds, version, preset, busy, error, warmUp, add, changeSkill, changePreset, remove, reset }
})
