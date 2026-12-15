<script setup lang="ts">
import { computed } from 'vue'
import { layerLabels, type EnemyPreset, type ProbeId } from '../shared/analysis'
import advice from './advice.v1.json'
import { useAnalysisStore } from './analysis-store'
import CharacterGear from './CharacterGear.vue'
import DamageLayers from './DamageLayers.vue'

const analysis = useAnalysisStore()
const report = computed(() => analysis.report)
const number = new Intl.NumberFormat(undefined, { maximumFractionDigits: 2 })
const dpsNumber = new Intl.NumberFormat(undefined, { maximumFractionDigits: 2 })
const percent = new Intl.NumberFormat(undefined, { signDisplay: 'exceptZero', maximumFractionDigits: 2 })
const probeLayers: Record<ProbeId, keyof typeof advice> = {
  increased: 'increased',
  more: 'more',
  speed: 'speed',
  'crit-chance': 'crit',
  'crit-bonus': 'crit',
  penetration: 'mitigation',
  accuracy: 'accuracy',
}

const biggestGain = computed(() => Math.max(0.01, ...report.value?.probes.map(({ gain }) => Math.abs(gain)) ?? []))
const flaggedLayers = computed(() => Array.from(new Set(report.value?.outliers.map((id) => probeLayers[id]) ?? [])))

function changePreset(preset: EnemyPreset) {
  void analysis.recalculate({ ...analysis.config, preset })
}

function changeSkill(event: Event) {
  if (event.target instanceof HTMLSelectElement) {
    void analysis.recalculate({ ...analysis.config, group: Number(event.target.value) })
  }
}
</script>

<template>
  <div v-if="report" class="damage-report" :aria-busy="analysis.busy">
    <div class="report-hero panel">
      <div class="report-summary">
        <h2>{{ report.skill }} {{ report.character.ascendancy || report.character.className }} · Level {{ report.character.level }}</h2>
        <p v-if="report.dps > 0" class="dps-number">{{ dpsNumber.format(report.dps) }} <span>hit DPS</span></p>
        <p v-else class="no-damage">PoB returned no hit DPS for this skill.</p>
      </div>
      <div class="report-controls">
        <fieldset :disabled="analysis.busy">
          <legend>Enemy preset</legend>
          <div class="segmented">
            <button type="button" :aria-pressed="analysis.config.preset === 'boss'" @click="changePreset('boss')">Boss</button>
            <button type="button" :aria-pressed="analysis.config.preset === 'map'" @click="changePreset('map')">Map mob</button>
          </div>
        </fieldset>
        <label v-if="report.choices.length" for="main-skill">
          Main skill
          <select id="main-skill" :value="report.selectedGroup" :disabled="analysis.busy" @change="changeSkill">
            <option v-for="group in report.choices" :key="group.id" :value="group.id">{{ group.name }}</option>
          </select>
        </label>
      </div>
    </div>

    <p v-if="analysis.busy" class="update-message" role="status">Recalculating…</p>
    <p v-if="analysis.error" class="error" role="alert">{{ analysis.error }}</p>

    <CharacterGear :character="report.character" />

    <div v-if="report.dps > 0" class="report-columns">
      <DamageLayers :report="report" />

      <section class="panel report-panel" aria-labelledby="probes-title">
        <h2 id="probes-title">Damage sensitivity</h2>
        <p class="section-description">Change in hit DPS when each modifier is added on its own. Test sizes vary.</p>
        <ol class="probe-list">
          <li v-for="probe in report.probes" :key="probe.id" class="probe-row">
            <div class="probe-result">
              <span>{{ probe.modifier }}</span>
              <strong :class="{ penalty: probe.gain < 0 }">{{ percent.format(probe.gain) }}%</strong>
            </div>
            <div class="probe-track" aria-hidden="true">
              <span :class="{ penalty: probe.gain < 0 }" :style="{ width: `${100 * Math.abs(probe.gain) / biggestGain}%` }" />
            </div>
          </li>
        </ol>
      </section>
    </div>

    <section v-if="flaggedLayers.length" class="panel report-panel advice-panel" aria-labelledby="advice-title">
      <h2 id="advice-title">Layers to investigate</h2>
      <p class="section-description">These tests gained more than twice the median DPS change.</p>
      <div class="advice-list">
        <article v-for="id in flaggedLayers" :key="id">
          <h3>{{ layerLabels[id] }}</h3>
          <p>{{ advice[id] }}</p>
        </article>
      </div>
    </section>

    <details class="panel report-details">
      <summary>Calculation assumptions</summary>
      <div class="details-body">
        <dl class="assumptions-list">
          <div><dt>Enemy</dt><dd>{{ report.config.preset === 'boss' ? 'Standard boss' : 'Normal map monster' }}</dd></div>
          <div><dt>Enemy level</dt><dd>{{ report.assumptions.enemyLevel }}</dd></div>
          <div><dt>Enemy armour</dt><dd>{{ number.format(report.assumptions.armour) }}</dd></div>
          <div><dt>Enemy evasion</dt><dd>{{ number.format(report.assumptions.evasion) }}</dd></div>
          <div><dt>Enemy base resistance</dt><dd>{{ report.config.preset === 'boss' ? '30% elemental, 0% chaos' : '0%' }}</dd></div>
          <div v-if="report.totem"><dt>Totem count</dt><dd>One active totem</dd></div>
        </dl>
        <p>PoB default combat settings and automatic skill effects apply. Imported manual configuration, custom modifiers, and party buffs are cleared. Hit DPS covers the selected skill’s direct hits.</p>
      </div>
    </details>

    <details class="panel report-details">
      <summary>Unsupported modifiers <span class="mod-count">{{ report.unsupported.length }}</span></summary>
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
