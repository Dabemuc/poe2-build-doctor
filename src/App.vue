<script setup lang="ts">
import { onMounted, ref } from 'vue'
import fixture from '../fixtures/spell.build.json'
import { engine } from './engine-client'

const version = ref('')
const error = ref('')
const dps = ref<number>()
const busy = ref(false)

onMounted(async () => {
  try {
    version.value = await engine.init()
  } catch (cause) {
    error.value = String(cause)
  }
})

async function runExample() {
  busy.value = true
  error.value = ''
  try {
    await engine.loadBuild(fixture.code, fixture.name)
    dps.value = (await engine.calc()).dps
  } catch (cause) {
    error.value = String(cause)
  } finally {
    busy.value = false
  }
}
</script>

<template>
  <main>
    <h1>PoE2 Build Doctor</h1>
    <p>{{ version ? `Path of Building ${version}` : 'Preparing Path of Building…' }}</p>
    <button :disabled="busy || !version" @click="runExample">Analyse Fireball example</button>
    <p v-if="dps !== undefined" role="status">{{ dps.toFixed(2) }} hit DPS</p>
    <p v-if="error" role="alert">{{ error }}</p>
  </main>
</template>
