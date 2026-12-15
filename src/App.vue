<script setup lang="ts">
import { nextTick, onMounted, ref } from 'vue'
import fixture from '../fixtures/spell.build.json'
import { maxCodeLength } from '../shared/build-input'
import { useAnalysisStore } from './analysis-store'
import { useBuildStore } from './build-store'
import { engine } from './engine-client'
import DamageReport from './DamageReport.vue'

const build = useBuildStore()
const analysis = useAnalysisStore()
const inputField = ref<HTMLTextAreaElement>()
const reportHeading = ref<HTMLElement>()

onMounted(analysis.warmUp)

async function analyse(example = false) {
  if (build.busy) return
  build.busy = true
  build.error = ''
  analysis.reset()
  try {
    const code = example ? fixture.code : await build.resolveCode()
    build.name = example ? fixture.name : 'Imported build'
    await engine.loadBuild(code, build.name)
    await analysis.calculate(analysis.config)
    await nextTick()
    reportHeading.value?.focus()
  } catch (error) {
    build.error = error instanceof Error ? error.message : 'The build could not be analysed.'
  } finally {
    build.busy = false
  }
}

async function startOver() {
  analysis.reset()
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

    <main class="frame main-content" :class="{ 'with-report': analysis.report }">
      <template v-if="analysis.report">
        <button class="back-button" type="button" :disabled="build.busy || analysis.busy" @click="startOver">
          <span aria-hidden="true">←</span> Import another build
        </button>
        <h1 ref="reportHeading" class="sr-only" tabindex="-1">Damage report</h1>
        <DamageReport />
      </template>

      <section v-else class="import-view" aria-labelledby="input-title">
        <div class="intro">
          <h1 id="input-title">Find what’s holding<br class="wide-break"> your damage back.</h1>
          <p>See how your main skill scales and which damage modifiers give it the biggest lift.</p>
        </div>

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
            <button type="submit" class="button button-primary" :disabled="build.busy || !build.input.trim()">
              Analyse build <span aria-hidden="true">→</span>
            </button>
            <button type="button" class="button button-subtle" :disabled="build.busy" @click="analyse(true)">
              Try the Fireball example
            </button>
          </div>
          <p v-if="build.error || analysis.error" role="alert" class="error">{{ build.error || analysis.error }}</p>
        </form>

        <p class="engine-status" role="status">
          <span class="status-dot" :class="{ ready: analysis.version && !build.busy }" aria-hidden="true"></span>
          {{ build.busy ? 'Analysing build…' : analysis.version ? 'Calculations run in this browser' :
            analysis.error ? 'Engine unavailable' : 'Preparing Path of Building…' }}
        </p>
      </section>
    </main>

    <footer class="site-footer">
      <div class="frame footer-inner">
        <p>This product isn’t affiliated with or endorsed by Grinding Gear Games.</p>
        <a href="/engine/engine-licenses.txt">Engine licenses</a>
      </div>
    </footer>
  </div>
</template>
