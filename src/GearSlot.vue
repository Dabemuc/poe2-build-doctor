<script setup lang="ts">
import { onBeforeUnmount, ref, useId, useTemplateRef } from 'vue'
import type { EquippedItem } from '../shared/analysis'

defineProps<{ label: string; item?: EquippedItem }>()

const id = useId()
const trigger = useTemplateRef<HTMLButtonElement>('trigger')
const tooltip = useTemplateRef<HTMLElement>('tooltip')
const visible = ref(false)
const pinned = ref(false)
let dismissTimer: ReturnType<typeof setTimeout> | undefined

function positionTooltip() {
  const panel = tooltip.value
  const anchor = trigger.value?.getBoundingClientRect()
  if (!panel || !anchor) return

  const edge = 12
  const width = document.documentElement.clientWidth
  const height = document.documentElement.clientHeight
  const panelWidth = panel.offsetWidth
  const panelHeight = panel.offsetHeight
  if (width <= 600) {
    panel.style.left = `${(width - panelWidth) / 2}px`
    panel.style.top = `${height - panelHeight - edge}px`
    return
  }

  const fitsRight = anchor.right + panelWidth + edge <= width
  const fitsLeft = anchor.left - panelWidth >= edge
  const left = fitsRight ? anchor.right : fitsLeft ? anchor.left - panelWidth : anchor.left
  const top = fitsRight || fitsLeft || anchor.bottom + panelHeight + edge <= height
    ? (fitsRight || fitsLeft ? anchor.top : anchor.bottom)
    : anchor.top - panelHeight
  panel.style.left = `${Math.max(edge, Math.min(left, width - panelWidth - edge))}px`
  panel.style.top = `${Math.max(edge, Math.min(top, height - panelHeight - edge))}px`
}

function startPreview(event: PointerEvent) {
  cancelDismiss()
  if (event.pointerType === 'mouse' && !tooltip.value?.matches(':popover-open')) showTooltip()
}

function focusPreview(event: FocusEvent) {
  if (event.target instanceof HTMLElement && event.target.matches(':focus-visible')) showTooltip()
}

function showTooltip() {
  if (!tooltip.value?.matches(':popover-open')) tooltip.value?.showPopover()
  positionTooltip()
}

function togglePinned() {
  if (pinned.value) {
    tooltip.value?.hidePopover()
  } else {
    pinned.value = true
    showTooltip()
  }
}

function cancelDismiss() {
  clearTimeout(dismissTimer)
}

function scheduleDismiss(event: PointerEvent | FocusEvent) {
  if (event.relatedTarget instanceof Node && event.currentTarget instanceof Node &&
      event.currentTarget.contains(event.relatedTarget)) return
  cancelDismiss()
  dismissTimer = setTimeout(() => {
    if (!pinned.value && !trigger.value?.matches(':focus-visible') && !tooltip.value?.matches(':hover')) {
      tooltip.value?.hidePopover()
    }
  }, 140)
}

function stopPositioning() {
  window.removeEventListener('resize', positionTooltip)
  window.removeEventListener('scroll', positionTooltip, true)
}

function handleToggle(event: ToggleEvent) {
  visible.value = event.newState === 'open'
  if (visible.value) {
    window.addEventListener('resize', positionTooltip)
    window.addEventListener('scroll', positionTooltip, true)
  } else {
    pinned.value = false
    stopPositioning()
  }
}

onBeforeUnmount(() => {
  cancelDismiss()
  stopPositioning()
})
</script>

<template>
  <div class="gear-slot-cell" @pointerleave="scheduleDismiss" @focusout="scheduleDismiss">
    <button
      v-if="item"
      ref="trigger"
      type="button"
      :class="['gear-slot', `gear-${item.rarity.toLowerCase()}`]"
      :popovertarget="id"
      :aria-controls="id"
      :aria-expanded="visible"
      @pointermove="startPreview"
      @focus="focusPreview"
      @click.prevent="togglePinned"
    >
      <span class="gear-slot-label">{{ label }}</span>
      <strong class="gear-name">{{ item.name }}</strong>
    </button>
    <div v-else class="gear-slot gear-slot-empty">
      <span class="gear-slot-label">{{ label }}</span>
      <span>Empty</span>
    </div>

    <section
      v-if="item"
      :id="id"
      ref="tooltip"
      popover="auto"
      :class="['gear-tooltip', `gear-${item.rarity.toLowerCase()}`]"
      :aria-labelledby="`${id}-title`"
      @toggle="handleToggle"
      @pointerenter="cancelDismiss"
    >
      <header class="gear-tooltip-header">
        <h4 :id="`${id}-title`">{{ item.name }}</h4>
        <p v-if="item.base">{{ item.base }}</p>
        <small>{{ [item.rarity.toLowerCase(), item.details.category].filter(Boolean).join(' · ') }}</small>
        <button v-if="pinned" type="button" class="gear-tooltip-close" aria-label="Close item details" @click="tooltip?.hidePopover()">×</button>
      </header>
      <dl v-if="item.details.properties.length" class="gear-properties">
        <div v-for="{ label: property, value } in item.details.properties" :key="property">
          <dt>{{ property }}</dt>
          <dd>{{ value }}</dd>
        </div>
      </dl>
      <p v-if="item.details.requirements.length" class="gear-requirements">
        <span>Requires</span> {{ item.details.requirements.join(', ') }}
      </p>
      <div v-for="group in item.details.modifiers" :key="group.label" class="gear-modifiers">
        <h5>{{ group.label }}</h5>
        <ul>
          <li v-for="(line, index) in group.lines" :key="index">
            {{ line.text }}
            <small v-if="line.unsupported">Unsupported by PoB</small>
          </li>
        </ul>
      </div>
      <p v-if="item.details.status.length" class="gear-status">{{ item.details.status.join(' · ') }}</p>
    </section>
  </div>
</template>
