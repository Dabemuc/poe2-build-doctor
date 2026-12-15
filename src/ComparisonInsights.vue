<script setup lang="ts">
import { computed, useId, watch } from 'vue'
import type { AnalysedBuild } from './analysis-store'
import { damageGroups, damageMix, largestDamageGaps, mechanicDifferences } from './comparison-insights'
import { formatLayerValue } from './layer-format'

const props = defineProps<{ builds: AnalysedBuild[] }>()
const selectedId = defineModel<number>()
const id = useId()
const baseline = computed(() => props.builds[0])
const alternatives = computed(() => props.builds.slice(1))
const selected = computed(() => alternatives.value.find((build) => build.id === selectedId.value) ?? alternatives.value[0])

watch(selected, (build) => { selectedId.value = build?.id }, { immediate: true })

function buildName(build: AnalysedBuild) {
  const { planner, skill, character } = build.report
  return planner?.title || `${skill} ${character.ascendancy || character.className} · Level ${character.level}`
}

const pair = computed(() => [baseline.value, selected.value] as const)
const gaps = computed(() => largestDamageGaps(baseline.value.report, selected.value.report))
const mechanics = computed(() => mechanicDifferences(baseline.value.report, selected.value.report))
const mixes = computed(() => pair.value.map(({ report }) => damageMix(report)))
const showMix = computed(() => {
  const [before, after] = mixes.value
  return before && after && damageGroups.some(({ id: group }) => Math.abs(before[group] - after[group]) >= 0.05)
})
const dpsChange = computed(() => {
  const before = baseline.value.report.dps
  const difference = selected.value.report.dps - before
  if (before > 0) return formatLayerValue(difference / before * 100, 'modifier')
  const prefix = difference > 0 ? '+' : ''
  return `${prefix}${formatLayerValue(difference)} DPS`
})
</script>

<template>
  <section class="panel report-panel comparison-insights" :aria-labelledby="`${id}-heading`">
    <div class="insights-heading">
      <h2 :id="`${id}-heading`">Key differences</h2>
      <label v-if="alternatives.length > 1">
        Compare with baseline
        <select v-model="selectedId">
          <option v-for="(build, index) in alternatives" :key="build.id" :value="build.id">
            Build {{ index + 2 }} · {{ buildName(build) }}
          </option>
        </select>
      </label>
    </div>

    <table class="insights-table">
      <thead>
        <tr><th scope="col">Metric</th><th scope="col">Baseline</th><th scope="col">Compared build</th></tr>
      </thead>
      <tbody>
        <tr>
          <th scope="row">Hit DPS <small>{{ dpsChange }} vs baseline</small></th>
          <td>{{ formatLayerValue(baseline.report.dps) }}</td>
          <td>{{ formatLayerValue(selected.report.dps) }}</td>
        </tr>
        <tr v-for="gap in gaps" :key="gap.id">
          <th scope="row">{{ gap.label }}</th><td>{{ gap.before }}</td><td>{{ gap.after }}</td>
        </tr>
      </tbody>
    </table>
    <p v-if="baseline.report.assumptions.enemyLevel !== selected.report.assumptions.enemyLevel" class="insights-note">
      Enemy levels differ ({{ baseline.report.assumptions.enemyLevel }} and {{ selected.report.assumptions.enemyLevel }}).
    </p>
    <p v-if="!gaps.length" class="insights-note">
      {{ baseline.report.dps <= 0 || selected.report.dps <= 0 ? 'Both skills need hit DPS to rank damage layers.' : 'The modeled damage layers are close.' }}
    </p>

    <div v-if="showMix" class="insights-mix">
      <h3>Hit damage mix after mitigation</h3>
      <div class="insights-pair">
        <div v-for="(mix, index) in mixes" :key="index">
          <p>{{ index === 0 ? 'Baseline' : 'Compared build' }}</p>
          <div v-if="mix" class="damage-mix-bar" aria-hidden="true">
            <span v-for="group in damageGroups" :key="group.id" :class="group.id" :style="{ width: `${mix[group.id] * 100}%` }"></span>
          </div>
          <ul v-if="mix" class="damage-mix-labels">
            <li v-for="group in damageGroups" :key="group.id">
              <strong>{{ Math.round(mix[group.id] * 100) }}%</strong> {{ group.label }}
            </li>
          </ul>
        </div>
      </div>
    </div>

    <div v-if="mechanics.length" class="insights-mechanics">
      <h3>Mechanics</h3>
      <p class="insights-note">These entries show build investment. Activation and uptime depend on the fight.</p>
      <details v-for="mechanic in mechanics" :key="`${selected.id}-${mechanic.id}`" class="mechanic-card">
        <summary>
          <strong>{{ mechanic.label }}</strong>
          <span v-for="(side, index) in [mechanic.before, mechanic.after]" :key="index">
            <small>{{ index === 0 ? 'Baseline' : 'Compared build' }}</small>
            <template v-if="side.rows.length">
              {{ side.passiveCount }} {{ side.passiveCount === 1 ? 'passive' : 'passives' }} ·
              {{ side.applicationCount ? `${side.applicationCount} application ${side.applicationCount === 1 ? 'source' : 'sources'}` : 'Application source unconfirmed' }}
              <template v-if="side.extractionCount"> · {{ side.extractionCount }} {{ side.extractionCount === 1 ? 'extractor' : 'extractors' }}</template>
              <template v-if="side.payoffCount"> · {{ side.payoffCount }} {{ side.payoffCount === 1 ? 'payoff' : 'payoffs' }}</template>
            </template>
            <template v-else>No sources found</template>
          </span>
        </summary>
        <div class="insights-pair mechanic-evidence">
          <div v-for="(side, index) in [mechanic.before, mechanic.after]" :key="index">
            <h4>{{ index === 0 ? 'Baseline' : 'Compared build' }}</h4>
            <ul v-if="side.rows.length">
              <li v-for="(entry, entryIndex) in side.rows" :key="entryIndex">
                <strong>{{ entry.source }}</strong>
                <small>{{ entry.kind }} · {{ entry.role }}<template v-if="entry.unsupported"> · DPS unmeasured</template></small>
                <span>{{ entry.text }}</span>
              </li>
            </ul>
            <p v-else class="insights-note">No sources found.</p>
          </div>
        </div>
      </details>
    </div>
  </section>
</template>
