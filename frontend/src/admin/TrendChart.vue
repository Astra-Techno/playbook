<script setup>
// One measure over days: a 2px line on a 10% wash, clean ticks, a crosshair with a tooltip on
// hover or touch, and the latest value labelled at the end. One measure only: two measures of
// different scales get a switch, never two y-axes.
import { ref, computed, onMounted, onBeforeUnmount } from 'vue'
import { ticks, day } from './format'

const props = defineProps({
    points: { type: Array, required: true },     // [{ date: 'YYYY-MM-DD', value: number }]
    format: { type: Function, required: true },  // value -> words for tooltip and end label
    axisFormat: { type: Function, required: true },
    label: { type: String, required: true },     // what is plotted, for the tooltip and screen readers
    height: { type: Number, default: 260 },
})

const box = ref(null)
const width = ref(640)
const hover = ref(null)
let observer
onMounted(() => {
    observer = new ResizeObserver(([e]) => { width.value = Math.max(280, Math.round(e.contentRect.width)) })
    observer.observe(box.value)
})
onBeforeUnmount(() => observer?.disconnect())

const pad = computed(() => ({ top: 16, right: 56, bottom: 28, left: 48 }))
const plotW = computed(() => width.value - pad.value.left - pad.value.right)
const plotH = computed(() => props.height - pad.value.top - pad.value.bottom)
const yTicks = computed(() => ticks(Math.max(0, ...props.points.map(p => p.value))))
const top = computed(() => yTicks.value[yTicks.value.length - 1] || 1)
const x = (i) => pad.value.left + (props.points.length <= 1 ? plotW.value / 2 : (i / (props.points.length - 1)) * plotW.value)
const y = (v) => pad.value.top + plotH.value - (v / top.value) * plotH.value

const line = computed(() => props.points.map((p, i) => `${i ? 'L' : 'M'}${x(i).toFixed(1)},${y(p.value).toFixed(1)}`).join(''))
const area = computed(() => props.points.length
    ? `${line.value}L${x(props.points.length - 1).toFixed(1)},${y(0)}L${x(0).toFixed(1)},${y(0)}Z` : '')
// About six date labels, always the first and the last.
const xLabels = computed(() => {
    const n = props.points.length
    if (!n) return []
    const every = Math.max(1, Math.ceil(n / (width.value < 480 ? 4 : 6)))
    return props.points.map((p, i) => ({ i, text: day(p.date) })).filter(l => l.i === n - 1 || (l.i % every === 0 && n - 1 - l.i >= every / 2))
})
const last = computed(() => props.points.length ? { i: props.points.length - 1, ...props.points[props.points.length - 1] } : null)

const pick = (evt) => {
    const rect = box.value.getBoundingClientRect()
    const cx = (evt.touches?.[0]?.clientX ?? evt.clientX) - rect.left
    const n = props.points.length
    if (!n) return
    const i = Math.round(((cx - pad.value.left) / plotW.value) * (n - 1))
    hover.value = Math.min(n - 1, Math.max(0, i))
}
const tip = computed(() => {
    if (hover.value === null) return null
    const p = props.points[hover.value]
    const left = x(hover.value)
    return { ...p, left, flip: left > width.value - 150 }
})
const summary = computed(() => {
    if (!props.points.length) return `${props.label}: no data`
    const total = props.points.reduce((s, p) => s + p.value, 0)
    return `${props.label} per day, ${day(props.points[0].date)} to ${day(last.value.date)}. Total ${props.format(total)}; latest ${props.format(last.value.value)}.`
})
</script>

<template>
    <div ref="box" class="relative w-full select-none" :style="{ height: `${height}px` }"
        @mousemove="pick" @mouseleave="hover = null" @touchstart.passive="pick" @touchmove.passive="pick" @touchend="hover = null">
        <svg :width="width" :height="height" role="img" :aria-label="summary" class="block overflow-visible">
            <g>
                <line v-for="t in yTicks" :key="t" :x1="pad.left" :x2="width - pad.right" :y1="y(t)" :y2="y(t)" stroke="#E2E8F0" stroke-width="1" />
                <text v-for="t in yTicks" :key="`l${t}`" :x="pad.left - 8" :y="y(t)" dy="0.32em" text-anchor="end"
                    class="fill-slate-500 text-[11px] tabular-nums">{{ axisFormat(t) }}</text>
            </g>
            <text v-for="l in xLabels" :key="l.i" :x="x(l.i)" :y="height - 8" text-anchor="middle" class="fill-slate-500 text-[11px]">{{ l.text }}</text>
            <path :d="area" fill="#6D28D9" fill-opacity="0.1" />
            <path :d="line" fill="none" stroke="#6D28D9" stroke-width="2" stroke-linejoin="round" stroke-linecap="round" />
            <g v-if="last">
                <circle :cx="x(last.i)" :cy="y(last.value)" r="4.5" fill="#6D28D9" stroke="#fff" stroke-width="2" />
                <text :x="x(last.i) + 8" :y="y(last.value)" dy="0.32em" class="fill-slate-700 text-[12px] font-semibold">{{ format(last.value) }}</text>
            </g>
            <g v-if="tip">
                <line :x1="tip.left" :x2="tip.left" :y1="pad.top" :y2="pad.top + plotH" stroke="#94A3B8" stroke-width="1" />
                <circle :cx="tip.left" :cy="y(tip.value)" r="5" fill="#6D28D9" stroke="#fff" stroke-width="2" />
            </g>
        </svg>
        <div v-if="tip" class="pointer-events-none absolute top-2 z-10 rounded-lg border border-slate-200 bg-white px-3 py-2 text-xs shadow-lg"
            :style="tip.flip ? { right: `${width - tip.left + 10}px` } : { left: `${tip.left + 10}px` }">
            <p class="font-semibold text-slate-900">{{ day(tip.date) }}</p>
            <p class="mt-0.5 text-slate-600">{{ label }}: <span class="font-semibold text-slate-900">{{ format(tip.value) }}</span></p>
        </div>
    </div>
</template>
