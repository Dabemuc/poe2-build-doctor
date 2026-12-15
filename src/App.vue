<script setup lang="ts">
import { computed, nextTick, onMounted, ref, useTemplateRef } from 'vue'
import fixture from '../fixtures/spell.build.json'
import { maxCodeLength } from '../shared/build-input'
import { useAnalysisStore } from './analysis-store'
import { useBuildStore } from './build-store'
import BuildComparison from './BuildComparison.vue'

const build = useBuildStore()
const analysis = useAnalysisStore()
const inputField = ref<HTMLTextAreaElement>()
const reportHeading = ref<HTMLElement>()
const addButton = ref<HTMLButtonElement>()
const comparison = useTemplateRef<InstanceType<typeof BuildComparison>>('comparison')
const adding = ref(false)
const hasReport = computed(() => analysis.builds.length > 0)
const busy = computed(() => build.busy || analysis.busy)
const importError = computed(() => build.error || (!hasReport.value ? analysis.error : ''))

onMounted(analysis.warmUp)

async function analyse(example = false) {
  if (busy.value) return
  build.busy = true
  build.error = ''
  let id: number | undefined
  try {
    const code = example ? fixture.code : await build.resolveCode()
    id = await analysis.add(code, example ? fixture.name : 'Imported build')
  } catch (error) {
    build.error = error instanceof Error ? error.message : 'The build could not be analysed.'
  } finally {
    build.busy = false
  }
  if (id == null) return

  const wasAdding = adding.value
  adding.value = false
  build.input = ''
  await nextTick()
  if (wasAdding) {
    addButton.value?.focus({ preventScroll: true })
    comparison.value?.scrollToBuild(id)
  } else {
    reportHeading.value?.focus()
  }
}

async function openImport() {
  adding.value = true
  build.error = ''
  await nextTick()
  inputField.value?.focus()
}

async function cancelImport() {
  adding.value = false
  build.error = ''
  await nextTick()
  addButton.value?.focus()
}

async function startOver() {
  analysis.reset()
  adding.value = false
  build.input = ''
  build.error = ''
  await nextTick()
  inputField.value?.focus()
}
</script>

<template>
  <div class="app">
    <header class="site-header">
      <div class="frame header-inner">
        <a class="brand" href="/" aria-label="PoE2 Build Doctor home">
          <span class="brand-symbol" aria-hidden="true">✦</span>
          <span>PoE2 <strong>Build Doctor</strong></span>
        </a>
        <span v-if="analysis.version" class="engine-version">PoB2 <span>{{ analysis.version }}</span></span>
      </div>
    </header>

    <main class="frame main-content" :class="{ 'with-report': hasReport }">
      <template v-if="hasReport">
        <div class="report-actions">
          <button class="back-button" type="button" :disabled="busy" @click="startOver">
            <span aria-hidden="true">←</span> Start over
          </button>
          <button
            ref="addButton"
            class="button button-primary"
            type="button"
            :aria-expanded="adding"
            :disabled="busy"
            @click="adding ? cancelImport() : openImport()"
          >{{ analysis.builds.length > 1 ? 'Add another build' : 'Compare another build' }}</button>
        </div>
        <h1 ref="reportHeading" class="sr-only" tabindex="-1">{{ analysis.builds.length > 1 ? 'Compare builds' : 'Damage report' }}</h1>
      </template>

      <section v-if="!hasReport || adding" class="import-view" :class="{ 'comparison-import': adding }" aria-labelledby="input-title">
        <div v-if="!hasReport" class="intro">
          <h1 id="input-title">Find what’s holding<br class="wide-break"> your damage back.</h1>
          <p>See how your main skill scales and which damage modifiers give it the biggest lift.</p>
        </div>
        <h2 v-else id="input-title" class="sr-only">Add a build to compare</h2>

        <form class="import-panel panel" @submit.prevent="analyse()">
          <label for="build-input">Import a Path of Building 2 build</label>
          <textarea
            id="build-input"
            ref="inputField"
            v-model="build.input"
            rows="4"
            :maxlength="maxCodeLength"
            spellcheck="false"
            autocapitalize="off"
            autocomplete="off"
            aria-describedby="input-help"
            placeholder="Paste a PoB2 code or a https://pobb.in/… link"
            :disabled="build.busy"
          />
          <p id="input-help" class="field-help">From poe.ninja, use the character page’s <strong>Import Code for Path of Building</strong>.</p>
          <div class="import-actions">
            <button type="submit" class="button button-primary" :disabled="busy || !build.input.trim()">
              {{ adding ? 'Add to comparison' : 'Analyse build' }} <span aria-hidden="true">→</span>
            </button>
            <button type="button" class="button button-subtle" :disabled="busy" @click="analyse(true)">
              {{ adding ? 'Add the Fireball example' : 'Try the Fireball example' }}
            </button>
            <button v-if="adding" type="button" class="button button-subtle" :disabled="busy" @click="cancelImport">Cancel</button>
          </div>
          <p v-if="importError" role="alert" class="error">{{ importError }}</p>
        </form>

        <p class="engine-status" role="status">
          <span class="status-dot" :class="{ ready: analysis.version && !build.busy }" aria-hidden="true"></span>
          {{ build.busy ? 'Analysing build…' : analysis.version ? 'Calculations run in this browser' :
            analysis.error ? 'Engine unavailable' : 'Preparing Path of Building…' }}
        </p>
      </section>

      <BuildComparison v-if="hasReport" ref="comparison" :importing="build.busy" />
    </main>

    <footer class="site-footer">
      <div class="frame footer-inner">
        <p>This product isn’t affiliated with or endorsed by Grinding Gear Games.</p>
        <a href="/engine/engine-licenses.txt">Engine licenses</a>
      </div>
    </footer>
  </div>
</template>
