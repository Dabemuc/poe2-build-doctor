import { defineStore } from 'pinia'
import { ref, shallowRef } from 'vue'
import type { AnalysisReport, CalculationConfig } from '../shared/analysis'
import { engine } from './engine-client'

export const useAnalysisStore = defineStore('analysis', () => {
  const report = shallowRef<AnalysisReport>()
  const version = ref('')
  const config = ref<CalculationConfig>({ preset: 'boss' })
  const busy = ref(false)
  const error = ref('')

  async function warmUp() {
    try {
      version.value = await engine.init()
    } catch {
      if (!busy.value && !report.value) error.value = 'Path of Building could not start. Submit a build to retry.'
    }
  }

  async function calculate(next: CalculationConfig) {
    const { version: engineVersion, ...result } = await engine.calc({ preset: next.preset, group: next.group })
    version.value = engineVersion
    config.value = { ...next, group: result.selectedGroup || undefined }
    report.value = result
  }

  async function recalculate(next: CalculationConfig) {
    if (busy.value) return
    busy.value = true
    error.value = ''
    try {
      await calculate(next)
    } catch (cause) {
      error.value = cause instanceof Error ? cause.message : 'The build could not be recalculated.'
    } finally {
      busy.value = false
    }
  }

  function reset() {
    report.value = undefined
    config.value = { preset: 'boss' }
    error.value = ''
  }

  return { report, version, config, busy, error, warmUp, calculate, recalculate, reset }
})
