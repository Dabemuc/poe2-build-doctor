export type EnemyPreset = 'boss' | 'map'
export type LayerId =
  | 'base'
  | 'conversion'
  | 'increased'
  | 'more'
  | 'speed'
  | 'crit'
  | 'accuracy'
  | 'mitigation'
  | 'taken'

export type ProbeId = 'increased' | 'more' | 'speed' | 'crit-chance' | 'crit-bonus' | 'penetration' | 'accuracy'

export interface CalculationConfig {
  preset: EnemyPreset
  group?: number
}

export interface EquippedItem {
  slot: string
  name: string
  base?: string
  rarity: string
  weaponSet?: number
}

export interface CharacterOverview {
  className: string
  ascendancy?: string
  alternateAscendancy?: string
  weaponSet: number
  gear: EquippedItem[]
}

export type BreakdownUnit = 'number' | 'percent' | 'points' | 'modifier' | 'factor' | 'rate'

export interface LayerSection {
  title: string
  metrics: { label: string; value: number; unit: BreakdownUnit }[]
  steps: string[]
  sources: {
    label: string
    unit: BreakdownUnit
    total?: number
    entries: { label: string; stat: string; value: number }[]
  }[]
}

export interface DamageSnapshot {
  dps: number
  skill: string
  character: CharacterOverview
  attack: boolean
  totem: boolean
  selectedGroup: number
  choices: { id: number; name: string }[]
  penetrationType?: 'Fire' | 'Cold' | 'Lightning' | 'Chaos'
  layers: Partial<Record<LayerId, number | null>>
  layerBreakdowns: Record<LayerId, LayerSection[]>
  assumptions: { enemyLevel: number; armour: number; evasion: number }
  unsupported: { source: string; text: string }[]
}

export interface ProbeResult {
  id: ProbeId
  modifier: string
  gain: number
}

export interface AnalysisReport extends DamageSnapshot {
  config: CalculationConfig
  probes: ProbeResult[]
  outliers: ProbeId[]
  calculationMs: number
}

export const layerLabels: Record<LayerId, string> = {
  base: 'Base and added damage',
  conversion: 'Conversion and gain as extra',
  increased: 'Increased damage',
  more: 'More damage',
  speed: 'Hit rate',
  crit: 'Critical hits',
  accuracy: 'Hit chance',
  mitigation: 'Enemy mitigation',
  taken: 'Enemy damage taken',
}
