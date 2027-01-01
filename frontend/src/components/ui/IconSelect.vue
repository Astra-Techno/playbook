<script setup>
// A dropdown whose rows carry a coloured icon square, like the business app's category list.
// options: [{ value, label, icon (component), bg, fg }]
import { computed, onBeforeUnmount, onMounted, ref } from 'vue'
import { ChevronDown, Check } from 'lucide-vue-next'

const props = defineProps({
    modelValue: { type: [String, Number], default: '' },
    options: { type: Array, default: () => [] },
    placeholder: { type: String, default: '' },
    label: { type: String, default: '' },
    disabled: { type: Boolean, default: false },
})
const emit = defineEmits(['update:modelValue', 'change'])
const open = ref(false)
const root = ref(null)
const picked = computed(() => props.options.find(o => o.value === props.modelValue) || null)

function choose(o) {
    open.value = false
    if (o.value === props.modelValue) return
    emit('update:modelValue', o.value)
    emit('change', o.value)
}
const away = (e) => { if (root.value && !root.value.contains(e.target)) open.value = false }
onMounted(() => document.addEventListener('pointerdown', away))
onBeforeUnmount(() => document.removeEventListener('pointerdown', away))
</script>

<template>
    <div ref="root" class="relative">
        <span v-if="label" class="block text-xs font-semibold text-on-surface-variant mb-1">{{ label }}</span>
        <button type="button" :aria-label="label" aria-haspopup="listbox" :aria-expanded="open" :disabled="disabled" @click="open = !open"
            class="w-full flex items-center gap-3 rounded-xl border border-gray-200 bg-white px-3 py-2.5 text-left focus:outline-none focus:ring-2" :class="disabled && 'bg-gray-50 cursor-not-allowed opacity-90'">
            <span v-if="picked" class="w-8 h-8 rounded-[9px] flex items-center justify-center shrink-0" :style="{ background: picked.bg, color: picked.fg }">
                <component :is="picked.icon" :size="17" />
            </span>
            <span class="flex-1 truncate text-sm" :class="picked ? 'font-semibold text-on-surface' : 'text-outline'">{{ picked ? picked.label : placeholder }}</span>
            <ChevronDown v-if="!disabled" :size="18" class="text-on-surface-variant shrink-0 transition-transform" :class="open && 'rotate-180'" />
        </button>
        <ul v-if="open" role="listbox"
            class="absolute z-40 mt-1 w-full max-h-80 overflow-auto rounded-2xl bg-white py-1.5 shadow-xl ring-1 ring-black/5">
            <li v-for="o in options" :key="o.value" role="option" :aria-selected="o.value === modelValue">
                <button type="button" @click="choose(o)"
                    class="w-full flex items-center gap-3 px-3 py-2 text-left text-sm hover:bg-gray-50"
                    :class="o.value === modelValue && 'bg-gray-100'">
                    <span class="w-8 h-8 rounded-[9px] flex items-center justify-center shrink-0" :style="{ background: o.bg, color: o.fg }">
                        <component :is="o.icon" :size="17" />
                    </span>
                    <span class="flex-1 truncate font-semibold text-on-surface">{{ o.label }}</span>
                    <Check v-if="o.value === modelValue" :size="16" class="text-primary" />
                </button>
            </li>
        </ul>
    </div>
</template>
