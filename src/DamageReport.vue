<script setup lang="ts">
import { computed, useId } from 'vue'
import { layerLabels, type AnalysisReport, type EnemyPreset, type LayerId, type ProbeId } from '../shared/analysis'
import advice from './advice.v1.json'
import CharacterGear from './CharacterGear.vue'
import DamageLayers from './DamageLayers.vue'
import EnemyPresetControls from './EnemyPresetControls.vue'
import { buildTitle } from './build-title'

type ReportPanel = 'assumptions' | 'unsupported'

const props = defineProps<{
  report: AnalysisReport
  busy: boolean
  savedName?: string
  comparison?: {
    index: number
    baseline: number
    layerIds: readonly LayerId[]
    expanded: ReadonlySet<LayerId>
    panels: Readonly<Record<ReportPanel, boolean>>
    probeIds: readonly ProbeId[]
    probeScale: number
  }
}>()
const emit = defineEmits<{
  changePreset: [preset: EnemyPreset]
  changeSkill: [group: number]
  remove: []
  save: []
  toggleLayer: [id: LayerId]
  togglePanel: [panel: ReportPanel]
}>()
const idPrefix = useId()
const number = new Intl.NumberFormat(undefined, { maximumFractionDigits: 2 })
const signed = new Intl.NumberFormat(undefined, { signDisplay: 'exceptZero', maximumFractionDigits: 2 })
const probeLayers: Record<ProbeId, keyof typeof advice> = {
  increased: 'increased',
  more: 'more',
  speed: 'speed',
  'crit-chance': 'crit',
  'crit-bonus': 'crit',
  penetration: 'mitigation',
  accuracy: 'accuracy',
}

const probeNames: Record<ProbeId, string> = {
  increased: 'Increased damage',
  more: 'More damage',
  speed: 'Attack and cast speed',
  'crit-chance': 'Critical hit chance',
  'crit-bonus': 'Critical damage bonus',
  penetration: 'Resistance penetration',
  accuracy: 'Accuracy rating',
}
const probes = computed(() => {
  if (!props.comparison) return props.report.probes
  const byId = new Map(props.report.probes.map((probe) => [probe.id, probe]))
  return props.comparison.probeIds.map((id) => byId.get(id) ?? { id, modifier: probeNames[id], gain: undefined })
})
const biggestGain = computed(() => props.comparison?.probeScale ??
  Math.max(0.01, ...props.report.probes.map(({ gain }) => Math.abs(gain))))
const flaggedLayers = computed(() => Array.from(new Set(props.report.outliers.map((id) => probeLayers[id]))))

const delta = computed(() => {
  const baseline = props.comparison?.baseline ?? 0
  return props.report.dps - baseline
})

function changeSkill(event: Event) {
  if (event.target instanceof HTMLSelectElement) {
    emit('changeSkill', Number(event.target.value))
  }
}

function togglePanel(event: MouseEvent, panel: ReportPanel) {
  if (props.comparison) {
    event.preventDefault()
    emit('togglePanel', panel)
  }
}
</script>

<template>
  <div class="damage-report">
    <div class="report-hero panel">
      <div v-if="comparison" class="comparison-build-tools">
        <span>{{ comparison.index === 0 ? 'Baseline' : `Build ${comparison.index + 1}` }}</span>
        <div class="saved-build-actions">
          <span v-if="savedName" class="saved-build-label">Saved</span>
          <button v-else type="button" class="button button-subtle" :disabled="busy"
            :aria-label="`Save build ${comparison.index + 1}`" @click="emit('save')">Save build</button>
          <button type="button" class="button button-subtle" :disabled="busy"
            :aria-label="`Remove build ${comparison.index + 1}`" @click="emit('remove')">Remove</button>
        </div>
      </div>
      <div class="report-summary">
        <h2>
          {{ savedName || buildTitle(report) }}
          <small v-if="report.planner" class="planner-estimate">Build Planner estimate · Level {{ report.character.level }}</small>
        </h2>
        <p v-if="report.dps > 0" class="dps-number">{{ number.format(report.dps) }} <span>hit DPS</span></p>
        <p v-else-if="comparison" class="dps-number">0 <span>hit DPS</span></p>
        <p v-else class="no-damage">PoB returned no hit DPS for this skill.</p>
        <p v-if="comparison && comparison.index > 0" class="comparison-delta" :class="{ gain: delta > 0, loss: delta < 0 }">
          {{ comparison.baseline > 0 ? `${signed.format(delta / comparison.baseline * 100)}%` : `${signed.format(delta)} DPS` }} vs baseline
        </p>
      </div>
      <div class="report-controls">
        <template v-if="!comparison">
          <span v-if="savedName" class="saved-build-label report-save">Saved</span>
          <button v-else type="button" class="button button-subtle report-save" :disabled="busy" @click="emit('save')">
            Save build
          </button>
        </template>
        <EnemyPresetControls v-if="!comparison" :preset="report.config.preset" :disabled="busy" @change="emit('changePreset', $event)" />
        <label v-if="report.choices.length" :for="`${idPrefix}-main-skill`">
          Main skill
          <select :id="`${idPrefix}-main-skill`" :value="report.selectedGroup" :disabled="busy" @change="changeSkill">
            <option v-for="group in report.choices" :key="group.id" :value="group.id">{{ group.name }}</option>
          </select>
        </label>
      </div>
    </div>

    <CharacterGear :character="report.character" />

    <div v-if="report.dps > 0 || comparison" class="report-columns">
      <DamageLayers :report="report" :comparison="comparison" @toggle="emit('toggleLayer', $event)" />

      <section class="panel report-panel sensitivity-panel" :aria-labelledby="`${idPrefix}-probes`">
        <header>
          <h2 :id="`${idPrefix}-probes`">Damage sensitivity</h2>
          <p v-if="!report.probes.length" class="section-description">No hit damage for this skill.</p>
          <p v-else class="section-description">Change in hit DPS when each modifier is added on its own. Test sizes vary.</p>
        </header>
        <ol v-if="probes.length" class="probe-list">
          <li v-for="probe in probes" :key="probe.id" class="probe-row">
            <div class="probe-result">
              <span>{{ probe.modifier }}</span>
              <strong v-if="probe.gain != null" :class="{ penalty: probe.gain < 0 }">{{ signed.format(probe.gain) }}%</strong>
              <span v-else class="probe-unavailable" aria-label="Not applicable">—</span>
            </div>
            <div v-if="probe.gain != null" class="probe-track" aria-hidden="true">
              <span :class="{ penalty: probe.gain < 0 }" :style="{ width: `${100 * Math.abs(probe.gain) / biggestGain}%` }" />
            </div>
          </li>
        </ol>
      </section>
    </div>

    <section v-if="flaggedLayers.length || comparison" class="panel report-panel advice-panel" :aria-labelledby="`${idPrefix}-advice`">
      <h2 :id="`${idPrefix}-advice`">Layers to investigate</h2>
      <p v-if="!flaggedLayers.length" class="section-description">No layers flagged for this skill.</p>
      <template v-else>
        <p class="section-description">These tests gained more than twice the median DPS change.</p>
        <div class="advice-list">
          <article v-for="id in flaggedLayers" :key="id">
            <h3>{{ layerLabels[id] }}</h3>
            <p>{{ advice[id] }}</p>
          </article>
        </div>
      </template>
    </section>

    <details class="panel report-details assumptions-panel" :open="comparison?.panels.assumptions || undefined">
      <summary @click="togglePanel($event, 'assumptions')">Calculation assumptions</summary>
      <div class="details-body">
        <dl class="assumptions-list">
          <div v-if="report.planner"><dt>Character level</dt><dd>{{ report.character.level }}{{ report.planner.inferredLevel ? ' (estimated)' : '' }}</dd></div>
          <div><dt>Enemy</dt><dd>{{ report.config.preset === 'boss' ? 'Standard boss' : 'Normal map monster' }}</dd></div>
          <div><dt>Enemy level</dt><dd>{{ report.assumptions.enemyLevel }}</dd></div>
          <div><dt>Enemy armour</dt><dd>{{ number.format(report.assumptions.armour) }}</dd></div>
          <div><dt>Enemy evasion</dt><dd>{{ number.format(report.assumptions.evasion) }}</dd></div>
          <div><dt>Enemy base resistance</dt><dd>{{ report.config.preset === 'boss' ? '30% elemental, 0% chaos' : '0%' }}</dd></div>
          <div v-if="report.totem"><dt>Totem count</dt><dd>One active totem</dd></div>
        </dl>
        <p>PoB default combat settings and automatic skill effects apply. Imported manual configuration, custom modifiers, and party buffs are cleared. Hit DPS covers the selected skill’s direct hits.</p>
        <template v-if="report.planner">
          <p>Build Planner estimates use available gem levels and gear that can be reconstructed from the file’s hints.</p>
          <ul v-if="report.planner.warnings.length" class="unsupported-list">
            <li v-for="(warning, index) in report.planner.warnings" :key="index">{{ warning }}</li>
          </ul>
          <ul v-if="report.planner.notes.length" class="unsupported-list">
            <li v-for="(note, index) in report.planner.notes" :key="index">
              <strong>{{ note.slot }} · {{ note.modelled ? 'Estimated gear' : 'Gear hint only' }}</strong>
              <span class="planner-note">{{ note.text }}</span>
            </li>
          </ul>
        </template>
      </div>
    </details>

    <details class="panel report-details unsupported-panel" :open="comparison?.panels.unsupported || undefined">
      <summary @click="togglePanel($event, 'unsupported')">Unsupported modifiers <span class="mod-count">{{ report.unsupported.length }}</span></summary>
      <div class="details-body">
        <p v-if="!report.unsupported.length">PoB flagged no unsupported modifiers on equipped items or allocated passives.</p>
        <template v-else>
          <p>PoB excluded these modifier lines from the calculation.</p>
          <ul class="unsupported-list">
            <li v-for="(modifier, index) in report.unsupported" :key="index">
              <strong>{{ modifier.source }}</strong>
              <span>{{ modifier.text }}</span>
            </li>
          </ul>
        </template>
      </div>
    </details>
  </div>
</template>
