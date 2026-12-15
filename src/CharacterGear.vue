<script setup lang="ts">
import { computed } from 'vue'
import type { CharacterOverview, EquippedItem } from '../shared/analysis'

const props = defineProps<{ character: CharacterOverview }>()

const groups = computed(() => {
  const grouped = new Map<number, EquippedItem[]>()
  for (const item of props.character.gear) {
    const key = item.weaponSet ?? 0
    const items = grouped.get(key) ?? []
    items.push(item)
    grouped.set(key, items)
  }
  return [...grouped].sort(([a], [b]) => Number(a === 0) - Number(b === 0) || a - b)
})
</script>

<template>
  <section class="panel report-panel character-overview" aria-labelledby="character-title">
    <div class="character-header">
      <h2 id="character-title">Character overview</h2>
      <dl class="character-identity">
        <div><dt>Class</dt><dd>{{ character.className }}</dd></div>
        <div><dt>Ascendancy</dt><dd>{{ character.ascendancy || 'None selected' }}</dd></div>
        <div v-if="character.alternateAscendancy">
          <dt>Alternate ascendancy</dt><dd>{{ character.alternateAscendancy }}</dd>
        </div>
      </dl>
    </div>

    <p v-if="!groups.length" class="section-description">This build has no equipped gear.</p>
    <div v-for="[set, items] in groups" :key="set" class="gear-group">
      <h3>
        {{ set ? `Weapon set ${set}` : 'Equipment' }}
        <small v-if="set && set === character.weaponSet">Used in this calculation</small>
      </h3>
      <ul class="gear-list">
        <li v-for="(item, index) in items" :key="`${item.slot}-${index}`">
          <span class="gear-slot">{{ item.slot }}</span>
          <strong :class="['gear-name', `gear-${item.rarity.toLowerCase()}`]">{{ item.name }}</strong>
          <span v-if="item.base" class="gear-base">{{ item.base }}</span>
        </li>
      </ul>
    </div>
  </section>
</template>
