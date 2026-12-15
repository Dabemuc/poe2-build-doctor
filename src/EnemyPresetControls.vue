<script setup lang="ts">
import type { EnemyPreset } from '../shared/analysis'

defineProps<{ preset: EnemyPreset; disabled: boolean }>()
const emit = defineEmits<{ change: [preset: EnemyPreset] }>()
</script>

<template>
  <fieldset class="enemy-preset" :disabled="disabled">
    <legend>Enemy preset</legend>
    <div class="segmented">
      <button type="button" :aria-pressed="preset === 'boss'" @click="emit('change', 'boss')">Boss</button>
      <button type="button" :aria-pressed="preset === 'map'" @click="emit('change', 'map')">Map mob</button>
    </div>
  </fieldset>
</template>
