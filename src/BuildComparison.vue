<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, onMounted, reactive, ref, useTemplateRef, watch } from 'vue'
import { layerLabels, type LayerId, type ProbeId } from '../shared/analysis'
import { useAnalysisStore } from './analysis-store'
import { reportStage } from './layer-format'
import DamageReport from './DamageReport.vue'
import EnemyPresetControls from './EnemyPresetControls.vue'
import ComparisonInsights from './ComparisonInsights.vue'

const props = defineProps<{ importing: boolean }>()
const analysis = useAnalysisStore()
const scroller = useTemplateRef<HTMLElement>('scroller')
const track = useTemplateRef<HTMLElement>('track')
const expanded = reactive(new Set<LayerId>())
const panels = reactive({ assumptions: false, unsupported: false })
const canGoBack = ref(false)
const canGoForward = ref(false)
const insightBuildId = ref<number>()
const comparing = computed(() => analysis.builds.length > 1)
const disabled = computed(() => analysis.busy || props.importing)
const baseline = computed(() => analysis.builds[0]?.report.dps ?? 0)
const probeOrder: ProbeId[] = ['increased', 'more', 'speed', 'crit-chance', 'crit-bonus', 'penetration', 'accuracy']
const probeIds = computed(() => probeOrder.filter((id) =>
  analysis.builds.some(({ report }) => report.probes.some((probe) => probe.id === id)),
))
const probeScale = computed(() => Math.max(0.01,
  ...analysis.builds.flatMap(({ report }) => report.probes.map(({ gain }) => Math.abs(gain))),
))
const layerIds = computed(() => (Object.keys(layerLabels) as LayerId[]).filter((id) =>
  analysis.builds.some(({ report }) => report.dps > 0 && reportStage(report, id)),
))

function refreshNavigation() {
  const view = scroller.value
  canGoBack.value = !!view && view.scrollLeft > 1
  canGoForward.value = !!view && view.scrollLeft < view.scrollWidth - view.clientWidth - 1
}

function scrollToBuild(id: number) {
  insightBuildId.value = id
  const view = scroller.value
  const column = track.value?.querySelector<HTMLElement>(`[data-build-id="${id}"]`)
  if (view && column && comparing.value) view.scrollTo({ left: column.offsetLeft, behavior: 'instant' })
}

function navigate(step: -1 | 1) {
  const view = scroller.value
  if (!view) return
  const columns = [...(track.value?.children ?? [])] as HTMLElement[]
  const next = step > 0
    ? columns.find((column) => column.offsetLeft > view.scrollLeft + 1)
    : columns.reverse().find((column) => column.offsetLeft < view.scrollLeft - 1)
  if (next) view.scrollTo({ left: next.offsetLeft, behavior: 'instant' })
}

function toggleLayer(id: LayerId) {
  if (expanded.has(id)) expanded.delete(id)
  else expanded.add(id)
}

async function removeBuild(id: number) {
  analysis.remove(id)
  await nextTick()
  scroller.value?.focus({ preventScroll: true })
}

let observer: ResizeObserver | undefined
onMounted(() => {
  observer = new ResizeObserver(refreshNavigation)
  if (scroller.value) observer.observe(scroller.value)
  if (track.value) observer.observe(track.value)
})
onBeforeUnmount(() => observer?.disconnect())
watch(() => analysis.builds.length, async () => {
  await nextTick()
  if (!comparing.value) {
    expanded.clear()
    panels.assumptions = false
    panels.unsupported = false
    scroller.value?.scrollTo({ left: 0 })
  }
  refreshNavigation()
})

defineExpose({ scrollToBuild })
</script>

<template>
  <div class="build-comparison" :aria-busy="disabled">
    <div v-if="comparing" class="comparison-toolbar" :class="{ 'can-scroll': canGoBack || canGoForward }">
      <EnemyPresetControls :preset="analysis.preset" :disabled="disabled" @change="analysis.changePreset" />
      <div v-if="canGoBack || canGoForward" class="comparison-navigation" aria-label="Scroll builds" role="group">
        <button type="button" class="button button-subtle" :disabled="!canGoBack" @click="navigate(-1)">← Previous build</button>
        <button type="button" class="button button-subtle" :disabled="!canGoForward" @click="navigate(1)">Next build →</button>
      </div>
    </div>
    <p v-if="analysis.busy && !importing" class="update-message" role="status">Recalculating…</p>
    <p v-if="analysis.error" class="error" role="alert">{{ analysis.error }}</p>
    <ComparisonInsights v-if="comparing" v-model="insightBuildId" :builds="analysis.builds" />
    <div
      ref="scroller"
      :class="{ 'comparison-scroll': comparing }"
      :tabindex="comparing ? 0 : -1"
      :role="comparing ? 'region' : undefined"
      :aria-label="comparing ? 'Build comparison' : undefined"
      @scroll.passive="refreshNavigation"
    >
      <div
        ref="track"
        :class="{ 'comparison-grid': comparing }"
        :style="{ '--damage-layer-count': Math.max(1, layerIds.length), '--probe-count': Math.max(1, probeIds.length) }"
      >
        <DamageReport
          v-for="({ id, report }, index) in analysis.builds"
          :key="id"
          :data-build-id="id"
          :report="report"
          :busy="disabled"
          :comparison="comparing ? { index, baseline, layerIds, expanded, panels, probeIds, probeScale } : undefined"
          @change-preset="analysis.changePreset"
          @change-skill="(group) => analysis.changeSkill(id, group)"
          @remove="removeBuild(id)"
          @toggle-layer="toggleLayer"
          @toggle-panel="(panel) => panels[panel] = !panels[panel]"
        />
      </div>
    </div>
  </div>
</template>
