export type EnemyPreset = 'boss' | 'map'
export type LayerId =
  | 'base'
  | 'conversion'
  | 'increased'
  | 'more'
  | 'hitEffects'
  | 'crit'
  | 'mitigation'
  | 'taken'
  | 'accuracy'
  | 'speed'
  | 'dpsEffects'

export type ProbeId = 'increased' | 'more' | 'speed' | 'crit-chance' | 'crit-bonus' | 'penetration' | 'accuracy'

export interface CalculationConfig {
  preset: EnemyPreset
  group?: number
}

export interface EquippedItem {
  slotId: string
  slot: string
  name: string
  base?: string
  rarity: string
  weaponSet?: number
  socket?: boolean
  details: {
    category?: string
    properties: { label: string; value: string }[]
    requirements: string[]
    modifiers: { label: string; lines: { text: string; unsupported?: boolean }[] }[]
    status: string[]
  }
}

export interface CharacterOverview {
  className: string
  level: number
  ascendancy?: string
  alternateAscendancy?: string
  weaponSet: number
  gear: EquippedItem[]
}

export type BreakdownUnit = 'number' | 'percent' | 'points' | 'modifier' | 'factor' | 'rate'

export type DamageUnit = 'hit' | 'attempt' | 'dps'

export interface DamageStage {
  input?: number
  inputUnit?: DamageUnit
  factor?: number
  output: number
  unit: DamageUnit
}

export interface LayerSection {
  title: string
  stage?: DamageStage
  component?: { hand?: string; type: string }
  contribution?: { value: number; unit: BreakdownUnit }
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
  damageStages: Partial<Record<LayerId, DamageStage>>
  damageHandMode?: 'combined' | 'average'
  layerBreakdowns: Record<LayerId, LayerSection[]>
  assumptions: { enemyLevel: number; armour: number; evasion: number }
  unsupported: { source: string; text: string }[]
  mechanicEvidence?: MechanicEvidence[]
}

export interface MechanicEvidence {
  source: string
  text: string
  kind: 'passive' | 'item' | 'skill' | 'support'
  nodeId?: number
  unsupported?: boolean
}

export interface ProbeResult {
  id: ProbeId
  modifier: string
  gain: number
}

export interface AnalysisReport extends DamageSnapshot {
  planner?: PlannerImport
  config: CalculationConfig
  probes: ProbeResult[]
  outliers: ProbeId[]
  calculationMs: number
}

export interface PlannerImport {
  title: string
  inferredLevel: boolean
  notes: { slot: string; text: string; modelled: boolean }[]
  warnings: string[]
}

export const layerLabels: Record<LayerId, string> = {
  base: 'Base and added damage',
  conversion: 'Conversion and gain as extra',
  increased: 'Increased damage',
  more: 'More damage',
  hitEffects: 'Other hit effects',
  crit: 'Critical hits',
  mitigation: 'Enemy mitigation',
  taken: 'Enemy damage taken',
  accuracy: 'Hit chance',
  speed: 'Hit rate',
  dpsEffects: 'Skill DPS scaling',
}
