<script setup lang="ts">
import { computed } from 'vue'
import { layerLabels, type BreakdownUnit, type DamageSnapshot, type LayerId } from '../shared/analysis'

const props = defineProps<{ report: DamageSnapshot }>()
const number = new Intl.NumberFormat(undefined, { maximumFractionDigits: 2 })
const signed = new Intl.NumberFormat(undefined, { maximumFractionDigits: 2, signDisplay: 'exceptZero' })

const explanations: Record<LayerId, string> = {
  base: 'Average base and added damage before conversion. Local weapon damage is part of the weapon base.',
  conversion: 'PoB compares the base damage after conversion and gain as extra with the original base damage.',
  increased: 'PoB adds increases and reductions for each damage type. Overall contributions are weighted by post-conversion base damage.',
  more: 'PoB multiplies more and less modifiers and applies game rounding. The layer weights each result by its damage after increases.',
  speed: 'The rate comes from the weapon or skill and can be adjusted by speed modifiers, cooldowns or skill-specific timing.',
  crit: 'PoB weights the critical hit multiplier by the effective chance to crit.',
  accuracy: 'PoB compares accuracy with enemy evasion and applies effects such as distance penalties or guaranteed hits.',
  mitigation: 'Damage remaining after armour, resistances and penetration, weighted by damage before mitigation.',
  taken: 'Damage after damage-taken modifiers divided by damage after mitigation.',
}

const layers = computed(() => Object.entries(layerLabels).flatMap(([key, label]) => {
  const id = key as LayerId
  const value = props.report.layers[id]
  if (id === 'accuracy' && !props.report.attack) return []
  const factor = id !== 'base' && id !== 'speed'
  const unit = id === 'base' ? 'number' : id === 'speed' ? 'rate' : id === 'accuracy' ? 'percent' : 'factor'
  const display = value == null ? 'Unavailable' : format(unit === 'percent' ? 100 * value : value, unit)
  return [{ id, label, value, factor, display, sections: props.report.layerBreakdowns[id] }]
}))

function format(value: number, unit: BreakdownUnit) {
  if (!Number.isFinite(value)) return 'Unavailable'
  if (unit === 'factor') return `×${number.format(value)}`
  if (unit === 'rate') return `${number.format(value)} / sec`
  if (unit === 'percent') return `${number.format(value)}%`
  if (unit === 'modifier') return `${signed.format(value)}%`
  if (unit === 'points') return `${signed.format(value)} pp`
  return number.format(value)
}

function factorBar(value: number) {
  const width = Math.min(50, Math.abs(Math.log2(Math.max(0.0625, value))) * 12.5)
  return { left: `${value < 1 ? 50 - width : 50}%`, width: `${width}%` }
}
</script>

<template>
  <section class="panel report-panel" aria-labelledby="layers-title">
    <h2 id="layers-title">Damage layers</h2>
    <p class="section-description">Open a layer to see its calculation. The centre line marks ×1.</p>
    <div class="layer-list">
      <details v-for="layer in layers" :key="layer.id" class="layer">
        <summary class="layer-row">
          <span class="layer-label">{{ layer.label }}</span>
          <span class="layer-result">
            <span v-if="layer.factor && layer.value != null" class="factor-track" aria-hidden="true">
              <span :class="{ penalty: layer.value < 1 }" :style="factorBar(layer.value)" />
            </span>
            <span v-else aria-hidden="true"></span>
            <strong class="layer-value">{{ layer.display }}</strong>
          </span>
        </summary>
        <div class="layer-body">
          <p>{{ explanations[layer.id] }}</p>
          <p v-if="!layer.sections?.length">PoB has no further breakdown for this skill and layer.</p>
          <details
            v-for="(section, index) in layer.sections"
            :key="section.title"
            :open="index === 0"
            class="layer-section"
          >
            <summary>{{ section.title }}</summary>
            <dl v-if="section.metrics.length" class="layer-metrics">
              <div v-for="metric in section.metrics" :key="metric.label">
                <dt>{{ metric.label }}</dt>
                <dd>{{ format(metric.value, metric.unit) }}</dd>
              </div>
            </dl>
            <ul v-if="section.steps.length" class="layer-steps">
              <li v-for="(step, stepIndex) in section.steps" :key="stepIndex">{{ step }}</li>
            </ul>
            <details v-for="source in section.sources" :key="source.label" class="modifier-group">
              <summary>
                <span>{{ source.label }}</span>
                <strong v-if="source.total != null">{{ format(source.total, source.unit) }}</strong>
              </summary>
              <ul>
                <li v-for="(entry, entryIndex) in source.entries" :key="entryIndex">
                  <span>{{ entry.label }} <small>{{ entry.stat }}</small></span>
                  <strong>{{ format(entry.value, source.unit) }}</strong>
                </li>
              </ul>
            </details>
          </details>
        </div>
      </details>
    </div>
  </section>
</template>
