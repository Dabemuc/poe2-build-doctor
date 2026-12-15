import { layerLabels, type DamageSnapshot, type LayerId, type MechanicEvidence } from '../shared/analysis.ts'
import { formatLayerValue } from './layer-format.ts'

const comparableLayers: LayerId[] = [
  'base', 'conversion', 'increased', 'more', 'hitEffects', 'crit', 'mitigation', 'taken', 'accuracy', 'speed', 'dpsEffects',
]
const neutralWhenAbsent = new Set<LayerId>(['hitEffects', 'dpsEffects'])

export function largestDamageGaps(baseline: DamageSnapshot, compared: DamageSnapshot) {
  if (baseline.dps <= 0 || compared.dps <= 0) return []

  return comparableLayers.flatMap((id) => {
    const value = (report: DamageSnapshot) => {
      const stage = report.damageStages[id]
      if (id === 'base') return stage?.output
      return stage?.factor ?? (!stage && neutralWhenAbsent.has(id) ? 1 : undefined)
    }
    const before = value(baseline)
    const after = value(compared)
    if (before == null || after == null || before < 0 || after < 0 || before === after) return []
    const score = Math.abs(after - before) / Math.max(before, after)
    if (score < 0.075) return []

    const format = (amount: number) => {
      if (id === 'base') return `${formatLayerValue(amount)} / hit`
      if (id === 'accuracy') return formatLayerValue(amount * 100, 'percent')
      return formatLayerValue(amount, id === 'speed' ? 'rate' : 'factor')
    }
    return [{ id, label: layerLabels[id], before: format(before), after: format(after), score }]
  }).sort((a, b) => b.score - a.score).slice(0, 3)
}

export const damageGroups = [
  { id: 'physical', label: 'Physical' },
  { id: 'elemental', label: 'Elemental' },
  { id: 'chaos', label: 'Chaos' },
] as const

export function damageMix(report: DamageSnapshot) {
  const values = { physical: 0, elemental: 0, chaos: 0 }
  for (const section of report.layerBreakdowns.taken) {
    if (!section.component || !section.stage) continue
    const type = section.component.type
    const group = type === 'Physical' ? 'physical' : type === 'Chaos' ? 'chaos' : 'elemental'
    values[group] += section.stage.output
  }
  const total = values.physical + values.elemental + values.chaos
  if (total <= 0 || report.dps <= 0) return
  return { physical: values.physical / total, elemental: values.elemental / total, chaos: values.chaos / total }
}

type EvidenceRole = 'Application' | 'Extraction' | 'Scaling' | 'Payoff' | 'Restriction'
type MechanicRow = MechanicEvidence & { role: EvidenceRole }
interface MechanicSide {
  rows: MechanicRow[]
  passiveCount: number
  applicationCount: number
  extractionCount: number
  payoffCount: number
}

const mechanicRules: { id: string; label: string; role: (text: string) => EvidenceRole | undefined }[] = [
  {
    id: 'armour-break',
    label: 'Armour break',
    role(text) {
      if (/cannot break armour/.test(text)) return 'Restriction'
      if (/\bbreaks? (?:enemy |their |additional |up to |\d[^\na-z]* )*armour\b|\bbreaks? \d[\d,]* armour\b/.test(text)) return 'Application'
      if (/against (?:targets|enemies) with (?:fully )?broken armour|when (?:you fully break armour|hitting.*broken armour)|damage taken.*broken armour/.test(text)) return 'Payoff'
      if (/armour break|fully broken armour|breaking armour/.test(text)) return 'Scaling'
    },
  },
  {
    id: 'impale',
    label: 'Impale',
    role(text) {
      if (/extracting impales? (?:coats|grants)|if your hits have extracted impale|per impale you have extracted/.test(text)) return 'Payoff'
      if (/cannot (?:inflict|extract) impale|unable to extract impales/.test(text) && !/impale on hit/.test(text)) return 'Restriction'
      if (/\bimpales? on hit|\binflicts? (?:an? |[\w]+ )?impales?\b|damaging and impaling|\bhits impale\b/.test(text)) return 'Application'
      if (/\bextract(?:s|ing)? impales? from /.test(text)) return 'Extraction'
      if (/impale (?:magnitude|duration|effect)|maximum impales|impales? inflicted with|extract.*additional impale/.test(text)) return 'Scaling'
    },
  },
  {
    id: 'stun',
    label: 'Stun',
    role(text) {
      if (/heavy stuns? (?:enemies|targets)|hits (?:always )?stun|stun enemies on hit/.test(text)) return 'Application'
      if (/against (?:heavy |heavily )?stunned|when you (?:heavy )?stun|after (?:you )?stunning/.test(text)) return 'Payoff'
      if (/stun build-?up|chance to (?:heavy )?stun|stun duration on enemies/.test(text)) return 'Scaling'
    },
  },
  {
    id: 'poison',
    label: 'Poison',
    role(text) {
      if (/chance to poison|poisons? (?:enemies|targets|on hit)|inflicts? (?:an? )?poison\b/.test(text)) return 'Application'
      if (/against poisoned|when you poison|if .*poisoned/.test(text)) return 'Payoff'
      if (/poison (?:magnitude|you inflict|duration)|maximum poisons|damage with poison/.test(text)) return 'Scaling'
    },
  },
]

function mechanicSide(report: DamageSnapshot, role: (text: string) => EvidenceRole | undefined): MechanicSide {
  const rows = (report.mechanicEvidence ?? []).flatMap((entry) => {
    const identified = role(entry.text.toLowerCase())
    return identified ? [{ ...entry, role: identified }] : []
  })
  return {
    rows,
    passiveCount: new Set(rows.filter((row) => row.kind === 'passive').map((row) => row.nodeId)).size,
    applicationCount: new Set(rows.filter((row) => row.role === 'Application').map((row) => row.source)).size,
    extractionCount: new Set(rows.filter((row) => row.role === 'Extraction' && row.kind !== 'passive').map((row) => row.source)).size,
    payoffCount: new Set(rows.filter((row) => row.role === 'Payoff').map((row) => row.source)).size,
  }
}

function evidenceSignature(side: MechanicSide) {
  return JSON.stringify(side.rows.map(({ kind, source, text, unsupported }) => [kind, source, text, !!unsupported]).sort())
}

export function mechanicDifferences(baseline: DamageSnapshot, compared: DamageSnapshot) {
  return mechanicRules.flatMap(({ id, label, role }) => {
    const before = mechanicSide(baseline, role)
    const after = mechanicSide(compared, role)
    if (evidenceSignature(before) === evidenceSignature(after)) return []
    return [{ id, label, before, after }]
  })
}
