<script setup lang="ts">
import { computed, reactive, useId } from 'vue'
import { layerLabels, type DamageSnapshot, type LayerId, type LayerSection } from '../shared/analysis'
import LayerSectionDetails from './LayerSectionDetails.vue'
import { damageUnits, formatLayerValue, formatStageFactor, reportStage } from './layer-format'

const props = defineProps<{
  report: DamageSnapshot
  comparison?: { layerIds: readonly LayerId[]; expanded: ReadonlySet<LayerId> }
}>()
const emit = defineEmits<{ toggle: [id: LayerId] }>()
const idPrefix = useId()
const selectedComponents = reactive<Partial<Record<LayerId, string>>>({})

const explanations: Record<LayerId, string> = {
  base: 'Average base and added damage before conversion. Local weapon damage is part of the weapon base.',
  conversion: 'PoB moves damage between types and adds any gain-as-extra damage.',
  increased: 'PoB adds increases and reductions for each damage type. Overall contributions are weighted by post-conversion base damage.',
  more: 'PoB multiplies more and less modifiers, applies any min/max damage modifiers, then rounds the hit.',
  hitEffects: 'Skill-specific effects, lucky rolls, double damage and damage restrictions can change the non-critical hit.',
  crit: 'PoB averages normal and critical hits using the effective critical hit chance.',
  mitigation: 'Armour, resistances and penetration change the average damage that gets through.',
  taken: 'Damage-taken modifiers apply to the damage left after mitigation.',
  accuracy: 'PoB averages the damage over all attempts, including misses.',
  speed: 'Multiplying damage per attempt by the effective hit rate converts it to damage per second.',
  dpsEffects: 'PoB applies skill-specific DPS or quantity multipliers to the result.',
}

const layers = computed(() => (props.comparison?.layerIds ?? Object.keys(layerLabels) as LayerId[]).flatMap((id) => {
  const label = layerLabels[id]
  const stage = props.report.dps > 0 ? reportStage(props.report, id) : undefined
  if (!stage && !props.comparison) return []
  const groups = new Map<string, LayerSection[]>()
  const sections: LayerSection[] = []
  for (const section of stage ? props.report.layerBreakdowns[id] : []) {
    if (!section.component || !section.stage) {
      sections.push(section)
      continue
    }
    const hand = section.component.hand ?? ''
    const group = groups.get(hand) ?? []
    group.push(section)
    groups.set(hand, group)
  }

  const cards = [...groups.values()].flat()
  const selected = cards.find((card) => card.title === selectedComponents[id]) ?? cards[0]
  return [{ id, label, stage, sections, groups: [...groups], selected }]
}))

function toggleLayer(event: MouseEvent, id: LayerId) {
  if (!props.comparison) return
  event.preventDefault()
  emit('toggle', id)
}
</script>

<template>
  <section class="panel report-panel damage-layers" :aria-labelledby="`${idPrefix}-title`">
    <header>
      <h2 :id="`${idPrefix}-title`">Damage layers</h2>
      <p v-if="report.dps > 0" class="section-description">
        Each row shows the damage after that step.
        <template v-if="report.damageHandMode === 'average'">The totals average the two hands.</template>
        <template v-if="report.damageHandMode === 'combined'">The totals add both hands.</template>
      </p>
      <p v-else class="section-description">No hit damage for this skill.</p>
    </header>
    <div class="layer-list">
      <template v-for="layer in layers" :key="layer.id">
        <details v-if="layer.stage" class="layer" :open="comparison?.expanded.has(layer.id) || undefined">
          <summary class="layer-row" @click="toggleLayer($event, layer.id)">
            <span class="layer-label">{{ layer.label }}</span>
            <span class="layer-result">
              <small v-if="layer.stage.factor != null" class="layer-factor">{{ formatStageFactor(layer.stage, layer.id) }}</small>
              <strong class="layer-value">{{ formatLayerValue(layer.stage.output) }} <small>{{ damageUnits[layer.stage.unit] }}</small></strong>
            </span>
          </summary>
          <div class="layer-body">
            <p>{{ explanations[layer.id] }}</p>
            <template v-if="layer.groups.length">
              <div v-for="[hand, cards] in layer.groups" :key="hand" class="damage-card-group">
                <h3 v-if="hand">{{ hand }}</h3>
                <div class="damage-cards" role="group" :aria-label="hand || 'Damage types'">
                  <button
                    v-for="card in cards"
                    :key="card.title"
                    class="damage-card"
                    type="button"
                    :aria-label="card.title"
                    :aria-pressed="layer.selected?.title === card.title"
                    :aria-controls="`${idPrefix}-layer-card-detail-${layer.id}`"
                    @click="selectedComponents[layer.id] = card.title"
                  >
                    <span>{{ card.component?.type }}</span>
                    <span v-if="card.stage" class="damage-card-values">
                      <strong>{{ formatLayerValue(card.stage.output) }}</strong>
                      <small v-if="card.stage.factor != null">{{ formatStageFactor(card.stage, layer.id) }}</small>
                    </span>
                  </button>
                </div>
              </div>
              <section
                v-if="layer.selected"
                :id="`${idPrefix}-layer-card-detail-${layer.id}`"
                class="layer-card-detail"
                :aria-label="`${layer.selected.title} calculation`"
              >
                <h3>{{ layer.selected.title }}</h3>
                <LayerSectionDetails :key="layer.selected.title" :section="layer.selected" :layer="layer.id" />
                <p v-if="!layer.selected.metrics.length && !layer.selected.steps.length && !layer.selected.sources.length">
                  PoB reported no further modifiers for this component.
                </p>
              </section>
            </template>
            <details
              v-for="(section, index) in layer.sections"
              :key="section.title"
              :open="index === 0"
              class="layer-section"
            >
              <summary>
                <span>{{ section.title }}</span>
                <span v-if="section.stage" class="section-stage">
                  <small v-if="section.stage.factor != null">{{ formatStageFactor(section.stage, layer.id) }}</small>
                  <strong>{{ formatLayerValue(section.stage.output) }} <small>{{ damageUnits[section.stage.unit] }}</small></strong>
                </span>
                <strong v-else-if="section.contribution" class="section-stage">{{ formatLayerValue(section.contribution.value, section.contribution.unit) }}</strong>
              </summary>
              <LayerSectionDetails :section="section" :layer="layer.id" />
            </details>
            <p v-if="!layer.groups.length && !layer.sections.length">PoB has no further breakdown for this skill and layer.</p>
          </div>
        </details>
        <div v-else class="layer-row layer-unavailable">
          <span>{{ layer.label }}</span><span aria-label="Not applicable">—</span>
        </div>
      </template>
    </div>
  </section>
</template>
