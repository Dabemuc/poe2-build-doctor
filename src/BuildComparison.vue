<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, onMounted, reactive, ref, useTemplateRef, watch } from 'vue'
import { layerLabels, type LayerId, type ProbeId } from '../shared/analysis'
import { useAnalysisStore, type AnalysedBuild } from './analysis-store'
import { maxSavedBuildNameLength, useSavedBuildsStore } from './saved-builds-store'
import { buildTitle } from './build-title'
import { reportStage } from './layer-format'
import DamageReport from './DamageReport.vue'
import EnemyPresetControls from './EnemyPresetControls.vue'
import ComparisonInsights from './ComparisonInsights.vue'

const props = defineProps<{ importing: boolean }>()
const analysis = useAnalysisStore()
const saved = useSavedBuildsStore()
const saveDialog = useTemplateRef<HTMLDialogElement>('saveDialog')
const savingBuild = ref<AnalysedBuild>()
const saveName = ref('')
const saveError = ref('')
const saveStatus = ref('')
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
const savedNames = computed(() => {
  const names = new Map<number, string>()
  for (const build of analysis.builds) {
    const entry = saved.findSaved(build)
    if (entry) names.set(build.id, entry.name)
  }
  return names
})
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

async function openSaveDialog(build: AnalysedBuild) {
  if (savedNames.value.has(build.id)) return
  savingBuild.value = build
  saveName.value = buildTitle(build.report).slice(0, maxSavedBuildNameLength)
  saveError.value = ''
  saveStatus.value = ''
  await nextTick()
  saveDialog.value?.showModal()
}

function saveBuild() {
  if (!savingBuild.value) return
  try {
    saved.save(savingBuild.value, saveName.value)
    saveStatus.value = `Saved “${saveName.value.trim()}” in this browser.`
    saveDialog.value?.close()
  } catch (error) {
    saveError.value = error instanceof Error ? error.message : 'Could not save this build.'
  }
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
    <p v-if="saveStatus" class="update-message" role="status">{{ saveStatus }}</p>
    <ComparisonInsights v-if="comparing" v-model="insightBuildId" :builds="analysis.builds" :saved-names="savedNames" />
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
          v-for="(build, index) in analysis.builds"
          :key="build.id"
          :data-build-id="build.id"
          :report="build.report"
          :saved-name="savedNames.get(build.id)"
          :busy="disabled"
          :comparison="comparing ? { index, baseline, layerIds, expanded, panels, probeIds, probeScale } : undefined"
          @change-preset="analysis.changePreset"
          @change-skill="(group) => analysis.changeSkill(build.id, group)"
          @remove="removeBuild(build.id)"
          @save="openSaveDialog(build)"
          @toggle-layer="toggleLayer"
          @toggle-panel="(panel) => panels[panel] = !panels[panel]"
        />
      </div>
    </div>
    <dialog ref="saveDialog" class="panel report-panel save-build-dialog" aria-labelledby="save-build-title">
      <form @submit.prevent="saveBuild">
        <h2 id="save-build-title">Save build</h2>
        <p id="save-build-note" class="saved-builds-note">Saved in this browser profile only. Clearing this site’s data removes your saves.</p>
        <label for="saved-build-name">Build name</label>
        <input id="saved-build-name" v-model="saveName" type="text" :maxlength="maxSavedBuildNameLength"
          aria-describedby="save-build-note" required autofocus>
        <p v-if="saveError" class="error" role="alert">{{ saveError }}</p>
        <div class="saved-build-actions">
          <button type="button" class="button button-subtle" @click="saveDialog?.close()">Cancel</button>
          <button type="submit" class="button button-primary" :disabled="!saveName.trim()">Save build</button>
        </div>
      </form>
    </dialog>
  </div>
</template>
