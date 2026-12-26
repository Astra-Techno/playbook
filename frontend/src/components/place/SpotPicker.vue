<script setup>
// Where a home visit should come: drag the pin (or tap the map). The business's travel area
// shows as a circle. Leaflet with OpenStreetMap tiles, as on the map page; loaded only here.
import { onBeforeUnmount, onMounted, ref, watch } from 'vue'

const props = defineProps({
    lat: { type: Number, default: null },
    lng: { type: Number, default: null },
    placeLat: { type: Number, default: null },
    placeLng: { type: Number, default: null },
    areaKm: { type: Number, default: null },
})
const emit = defineEmits(['pick'])
const box = ref(null)
let map = null
let pin = null

onMounted(async () => {
    const L = (await import('leaflet')).default
    await import('leaflet/dist/leaflet.css')
    const start = props.lat != null ? [props.lat, props.lng] : props.placeLat != null ? [props.placeLat, props.placeLng] : [11.0, 78.5]
    map = L.map(box.value, { zoomControl: true, attributionControl: true }).setView(start, props.lat != null || props.placeLat != null ? 15 : 7)
    L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', { attribution: '© OpenStreetMap contributors', maxZoom: 19 }).addTo(map)
    if (props.placeLat != null && props.areaKm) {
        L.circle([props.placeLat, props.placeLng], { radius: props.areaKm * 1000, color: '#047857', weight: 1.5, fillOpacity: 0.06 }).addTo(map)
    }
    pin = L.circleMarker(start, { radius: 10, color: '#fff', weight: 3, fillColor: '#a93100', fillOpacity: 1 }).addTo(map)
    const move = (ll) => { pin.setLatLng(ll); emit('pick', { lat: Math.round(ll.lat * 1e6) / 1e6, lng: Math.round(ll.lng * 1e6) / 1e6 }) }
    // Only the customer's own moves count: a tap, or dragging the map under the pin.
    map.on('click', (e) => move(e.latlng))
    map.on('dragend', () => move(map.getCenter()))
})
watch(() => [props.lat, props.lng], ([lat, lng]) => {
    if (map && lat != null && pin && (Math.abs(pin.getLatLng().lat - lat) > 1e-5 || Math.abs(pin.getLatLng().lng - lng) > 1e-5)) {
        pin.setLatLng([lat, lng]); map.setView([lat, lng], Math.max(map.getZoom(), 15))
    }
})
onBeforeUnmount(() => { map?.remove(); map = null })
</script>

<template>
    <div class="relative overflow-hidden rounded-2xl border border-surface-variant/60">
        <div ref="box" class="h-56 w-full bg-surface-container" role="application" aria-label="Map: move it or tap to set where they should come" />
        <p class="pointer-events-none absolute inset-x-2 bottom-2 z-[500] rounded-lg bg-white/90 px-2 py-1 text-center text-[11.5px] font-semibold text-on-surface-variant">Move the map or tap to set the spot</p>
    </div>
</template>
