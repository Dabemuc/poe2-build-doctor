import type { AnalysisReport, CalculationConfig, DamageSnapshot, ProbeResult } from '../shared/analysis.ts'

type Probe = Pick<ProbeResult, 'id' | 'modifier'>

const standardProbes: readonly Probe[] = [
  { id: 'increased', modifier: '10% increased Damage' },
  { id: 'more', modifier: '10% more Damage' },
  { id: 'speed', modifier: '10% increased Attack and Cast Speed' },
  { id: 'crit-chance', modifier: '+5% to Critical Hit Chance' },
  { id: 'crit-bonus', modifier: '+20% to Critical Damage Bonus' },
]

function modifiers(snapshot: DamageSnapshot): Probe[] {
  const probes = [...standardProbes]
  if (snapshot.penetrationType) {
    probes.push({
      id: 'penetration',
      modifier: `Damage Penetrates 10% ${snapshot.penetrationType} Resistance`,
    })
  }
  if (snapshot.attack) probes.push({ id: 'accuracy', modifier: '+100 to Accuracy Rating' })
  return probes
}

export function analyseDamage(
  config: CalculationConfig,
  snapshot: DamageSnapshot,
  probe: (modifier: string) => number,
  start: number,
): AnalysisReport {
  const probes = snapshot.dps > 0
    ? modifiers(snapshot)
      .map((test) => {
        const gain = 100 * (probe(test.modifier) / snapshot.dps - 1)
        return { ...test, gain: Math.abs(gain) < 1e-9 ? 0 : gain }
      })
      .filter(({ gain }) => Number.isFinite(gain))
      .sort((a, b) => b.gain - a.gain)
    : []
  const middle = Math.floor(probes.length / 2)
  const median = probes.length === 0 ? 0 : probes.length % 2 === 1
    ? probes[middle].gain
    : (probes[middle - 1].gain + probes[middle].gain) / 2
  const outliers = probes.filter(({ gain }) => gain > Math.max(0, 2 * median)).map(({ id }) => id)

  return {
    ...snapshot,
    config,
    probes,
    outliers,
    calculationMs: performance.now() - start,
  }
}
