<script setup lang="ts">
import type { LayerId, LayerSection } from '../shared/analysis'
import { damageUnits, formatLayerValue, formatStageFactor } from './layer-format'

defineProps<{ section: LayerSection; layer: LayerId }>()
</script>

<template>
  <div v-if="section.stage" class="stage-flow">
    <template v-if="section.stage.input != null">
      <span>{{ formatLayerValue(section.stage.input) }} <small>{{ damageUnits[section.stage.inputUnit ?? section.stage.unit] }}</small></span>
      <span class="stage-flow-arrow" aria-hidden="true">→</span>
    </template>
    <strong>{{ formatLayerValue(section.stage.output) }} <small>{{ damageUnits[section.stage.unit] }}</small></strong>
    <small v-if="section.stage.factor != null" class="stage-flow-factor">{{ formatStageFactor(section.stage, layer) }}</small>
  </div>
  <dl v-if="section.metrics.length" class="layer-metrics">
    <div v-for="metric in section.metrics" :key="metric.label">
      <dt>{{ metric.label }}</dt>
      <dd>{{ formatLayerValue(metric.value, metric.unit) }}</dd>
    </div>
  </dl>
  <ul v-if="section.steps.length" class="layer-steps">
    <li v-for="(step, stepIndex) in section.steps" :key="stepIndex">{{ step }}</li>
  </ul>
  <details
    v-for="source in section.sources"
    :key="source.label"
    :open="section.component != null && section.sources.length === 1"
    class="modifier-group"
  >
    <summary>
      <span>{{ source.label }}</span>
      <strong v-if="source.total != null">{{ formatLayerValue(source.total, source.unit === 'modifier' ? 'factor' : source.unit) }}</strong>
    </summary>
    <ul>
      <li v-for="(entry, entryIndex) in source.entries" :key="entryIndex">
        <span>{{ entry.label }} <small>{{ entry.stat }}</small></span>
        <strong>{{ formatLayerValue(entry.value, source.unit) }}</strong>
      </li>
    </ul>
    <p v-if="source.unit === 'modifier'" class="source-note">Product of the listed modifiers before PoB applies rounding.</p>
  </details>
</template>
