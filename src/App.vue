<script setup lang="ts">
import { onMounted, ref } from 'vue'
import fixture from '../fixtures/spell.build.json'
import { useBuildStore } from './build-store'
import { engine } from './engine-client'

const build = useBuildStore()
const version = ref('')
const dps = ref<number>()

onMounted(() => {
  engine.init().then((value) => { version.value = value }).catch(() => {
    build.error = 'Could not start Path of Building. Submit a build to retry.'
  })
})

async function analyse(example = false) {
  if (build.busy) return
  build.busy = true
  build.error = ''
  dps.value = undefined
  try {
    const code = example ? fixture.code : await build.resolveCode()
    build.name = example ? fixture.name : 'Imported build'
    await engine.loadBuild(code, build.name)
    const result = await engine.calc()
    version.value = result.version
    dps.value = result.dps
  } catch (error) {
    build.error = error instanceof Error ? error.message : 'The build could not be analysed.'
  } finally {
    build.busy = false
  }
}
</script>

<template>
  <main>
    <h1>PoE2 Build Doctor</h1>
    <form @submit.prevent="analyse()">
      <label for="build-input">Path of Building 2 code or pobb.in link</label>
      <textarea id="build-input" v-model="build.input" rows="5" spellcheck="false" :disabled="build.busy" />
      <button type="submit" :disabled="build.busy || !build.input.trim()">Analyse build</button>
      <button type="button" :disabled="build.busy" @click="analyse(true)">Analyse Fireball example</button>
    </form>
    <p role="status">{{ build.busy ? 'Analysing build…' : version ? `Path of Building ${version}` : 'Preparing Path of Building…' }}</p>
    <p v-if="dps !== undefined">{{ dps.toFixed(2) }} hit DPS</p>
    <p v-if="build.error" role="alert">{{ build.error }}</p>
  </main>
</template>
