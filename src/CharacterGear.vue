<script setup lang="ts">
import { computed, ref, useId, watch } from 'vue'
import type { CharacterOverview } from '../shared/analysis'
import GearSlot from './GearSlot.vue'

const props = defineProps<{ character: CharacterOverview }>()
const titleId = useId()
const selectedSet = ref<number>()
watch(() => props.character.weaponSet, () => { selectedSet.value = undefined })

const armourSlots = [
  { id: 'Weapon 1', label: 'Main hand', area: 'main' },
  { id: 'Helmet', label: 'Helmet', area: 'helmet' },
  { id: 'Weapon 2', label: 'Off hand', area: 'off' },
  { id: 'Amulet', label: 'Amulet', area: 'amulet' },
  { id: 'Ring 1', label: 'Left ring', area: 'ring-left' },
  { id: 'Body Armour', label: 'Body armour', area: 'body' },
  { id: 'Ring 2', label: 'Right ring', area: 'ring-right' },
  { id: 'Gloves', label: 'Gloves', area: 'gloves' },
  { id: 'Belt', label: 'Belt', area: 'belt' },
  { id: 'Boots', label: 'Boots', area: 'boots' },
  { id: 'Ring 3', label: 'Extra ring', area: 'ring-extra', optional: true },
]

const utilitySlots = [
  { id: 'Flask 1', label: 'Life flask' },
  { id: 'Charm 1', label: 'Charm 1' },
  { id: 'Charm 2', label: 'Charm 2' },
  { id: 'Charm 3', label: 'Charm 3' },
  { id: 'Flask 2', label: 'Mana flask' },
]

const slottedIds = new Set([...armourSlots, ...utilitySlots].map(({ id }) => id))
const weaponSets = computed(() => {
  const sets = new Set([props.character.weaponSet])
  for (const item of props.character.gear) {
    if (item.weaponSet != null) sets.add(item.weaponSet)
  }
  return [...sets].sort((a, b) => a - b)
})
const displayedSet = computed(() => selectedSet.value != null && weaponSets.value.includes(selectedSet.value)
  ? selectedSet.value
  : props.character.weaponSet)

const gear = computed(() => props.character.gear.filter((item) => item.weaponSet == null || item.weaponSet === displayedSet.value))
const equippedBySlot = computed(() => new Map(gear.value.map((item) => [item.slot, item])))
const equipment = computed(() => armourSlots.filter((slot) => !slot.optional || equippedBySlot.value.has(slot.id)))
const jewels = computed(() => gear.value.filter((item) => item.socket))
const other = computed(() => gear.value.filter((item) => !item.socket && !slottedIds.has(item.slot)))
</script>

<template>
  <section class="panel report-panel character-overview" :aria-labelledby="titleId">
    <div class="character-header">
      <h2 :id="titleId">Character overview</h2>
      <dl class="character-identity">
        <div><dt>Class</dt><dd>{{ character.className }}</dd></div>
        <div><dt>Ascendancy</dt><dd>{{ character.ascendancy || 'None selected' }}</dd></div>
        <div v-if="character.alternateAscendancy">
          <dt>Alternate ascendancy</dt><dd>{{ character.alternateAscendancy }}</dd>
        </div>
      </dl>
    </div>

    <p v-if="!character.gear.length" class="section-description">This build has no equipped gear.</p>
    <div v-else class="equipment">
      <div v-if="weaponSets.length > 1" class="equipment-controls">
        <div class="segmented" role="group" aria-label="Inspect weapon set">
          <button
            v-for="set in weaponSets"
            :key="set"
            type="button"
            :aria-pressed="set === displayedSet"
            @click="selectedSet = set"
          >
            Weapon set {{ set }}
          </button>
        </div>
        <small>Set {{ character.weaponSet }} used in this calculation</small>
      </div>
      <div class="equipment-slots" role="group" aria-label="Weapons, armour and accessories">
        <GearSlot
          v-for="{ id, label, area } in equipment"
          :key="equippedBySlot.get(id)?.slotId ?? id"
          :style="{ gridArea: area }"
          :label="label"
          :item="equippedBySlot.get(id)"
        />
      </div>
      <div class="utility-slots" role="group" aria-label="Flasks and charms">
        <GearSlot
          v-for="{ id, label } in utilitySlots"
          :key="id"
          :label="label"
          :item="equippedBySlot.get(id)"
        />
      </div>
      <div v-if="jewels.length" class="extra-equipment">
        <h3>Socketed jewels</h3>
        <div class="extra-equipment-slots">
          <GearSlot v-for="item in jewels" :key="item.slotId" :label="item.slot" :item="item" />
        </div>
      </div>
      <div v-if="other.length" class="extra-equipment">
        <h3>Other equipment</h3>
        <div class="extra-equipment-slots">
          <GearSlot v-for="item in other" :key="item.slotId" :label="item.slot" :item="item" />
        </div>
      </div>
    </div>
  </section>
</template>
