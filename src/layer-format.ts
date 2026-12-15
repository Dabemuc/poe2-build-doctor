import type { BreakdownUnit, DamageSnapshot, DamageStage, DamageUnit, LayerId } from '../shared/analysis'

const number = new Intl.NumberFormat(undefined, { maximumFractionDigits: 2 })
const signed = new Intl.NumberFormat(undefined, { maximumFractionDigits: 2, signDisplay: 'exceptZero' })

export const damageUnits: Record<DamageUnit, string> = {
  hit: '/ hit',
  attempt: '/ attempt',
  dps: 'DPS',
}

export function reportStage(report: DamageSnapshot, id: LayerId) {
  const stage = report.damageStages[id]
  if (id === 'accuracy' && !report.attack && stage?.factor === 1) return
  return stage
}

export function formatLayerValue(value: number, unit: BreakdownUnit = 'number') {
  if (!Number.isFinite(value)) return 'Unavailable'
  if (unit === 'factor') return `×${number.format(value)}`
  if (unit === 'rate') return `${number.format(value)} / sec`
  if (unit === 'percent') return `${number.format(value)}%`
  if (unit === 'modifier') return `${signed.format(value)}%`
  if (unit === 'points') return `${signed.format(value)} pp`
  return number.format(value)
}

export function formatStageFactor(stage: DamageStage, layer: LayerId) {
  if (stage.factor == null) return ''
  if (layer === 'speed') return formatLayerValue(stage.factor, 'rate')
  if (layer === 'accuracy') return formatLayerValue(100 * stage.factor, 'percent')
  return formatLayerValue(stage.factor, 'factor')
}
