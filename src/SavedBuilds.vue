<script setup lang="ts">
import { useId } from 'vue'
import { useSavedBuildsStore, type SavedBuild } from './saved-builds-store'

defineProps<{ comparing: boolean; busy: boolean }>()
const emit = defineEmits<{ open: [entry: SavedBuild] }>()
const saved = useSavedBuildsStore()
const id = useId()
</script>

<template>
  <section class="panel report-panel saved-builds" :aria-labelledby="id">
    <h2 :id="id">Saved builds</h2>
    <p class="saved-builds-note">Saved in this browser profile only. Clearing this site’s data removes your saves.</p>
    <p v-if="saved.error" class="error" role="alert">{{ saved.error }}</p>
    <ul v-if="saved.entries.length" class="saved-build-list">
      <li v-for="entry in saved.entries" :key="entry.id">
        <span>{{ entry.name }}</span>
        <div class="saved-build-actions">
          <button type="button" class="button button-subtle" :disabled="busy" @click="emit('open', entry)">
            {{ comparing ? 'Add to comparison' : 'Open build' }}<span class="sr-only"> {{ entry.name }}</span>
          </button>
          <button type="button" class="button button-subtle" :disabled="busy" @click="saved.remove(entry.id)">
            Remove<span class="sr-only"> {{ entry.name }}</span>
          </button>
        </div>
      </li>
    </ul>
  </section>
</template>
