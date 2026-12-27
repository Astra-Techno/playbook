<script setup>
import { t } from '../i18n'
import { rupees } from '../utils/format'
import { ref, onMounted } from 'vue'
import { useRoute } from 'vue-router'
import axios from 'axios'
import { useToastStore } from '../stores/toast'
import {
    Plus, Tag, Calendar,
    IndianRupee, Check, Trash2, Info, Sun, Moon, Layers3, Infinity
} from 'lucide-vue-next'

const route = useRoute()
const toast = useToastStore()

const courtId   = route.params.id
const spaceId   = route.params.spaceId || null
const spaceName = ref('')
const courtName = ref('')
const plans = ref([])
const loading = ref(true)
const addLoading = ref(false)
const showForm = ref(false)

const newPlan = ref({
    name: '',
    description: '',
    slot_type: 'unlimited',
    duration_days: 30,
    price: '',
})

const slotOptions = [
    { id: 'morning',   label: 'Morning Batch', desc: 'Access during morning peak', icon: Sun,      cls: 'text-ending',  bg: 'bg-amber-50 border-amber-300' },
    { id: 'evening',   label: 'Evening Batch', desc: 'Access during evening peak', icon: Moon,     cls: 'text-indigo-600', bg: 'bg-indigo-50 border-indigo-300' },
    { id: 'full_day',  label: 'Full Day',      desc: 'Both morning & evening',     icon: Layers3,  cls: 'text-on-surface',bg: 'bg-gray-100 border-black/30' },
    { id: 'unlimited', label: 'Unlimited',     desc: 'Any time, any slot',         icon: Infinity, cls: 'text-on-surface-variant',  bg: 'bg-white border-slate-300' },
]

const slotMeta = {
    morning:   { label: 'Morning',   cls: 'bg-amber-100 text-ending' },
    evening:   { label: 'Evening',   cls: 'bg-indigo-100 text-indigo-700' },
    full_day:  { label: 'Full Day',  cls: 'bg-gray-100 text-on-surface' },
    unlimited: { label: 'Unlimited', cls: 'bg-gray-100 text-on-surface-variant' },
}

const durationPresets = [
    { label: '1 Month', days: 30 },
    { label: '3 Months', days: 90 },
    { label: '6 Months', days: 180 },
    { label: '1 Year', days: 365 },
]

const plansUrl = () => spaceId
    ? `/plans?court_id=${courtId}&sub_court_id=${spaceId}`
    : `/plans?court_id=${courtId}`

const fetchPlans = async () => {
    try {
        const res = await axios.get(plansUrl())
        plans.value = res.data.records || []
    } catch {
        plans.value = []
    } finally {
        loading.value = false
    }
}

onMounted(async () => {
    fetchPlans()
    try {
        const reqs = [axios.get(`/courts/${courtId}`)]
        if (spaceId) reqs.push(axios.get(`/sub-courts/${spaceId}`))
        const [courtRes, spaceRes] = await Promise.all(reqs)
        courtName.value = courtRes.data.court?.name ?? ''
        spaceName.value = spaceRes?.data.space?.name ?? ''
    } catch {}
})

const deletingId = ref(null)

const deletePlan = async (id) => {
    if (!confirm('Delete this plan? This cannot be undone.')) return
    deletingId.value = id
    try {
        await axios.delete(`/plans/${id}`)
        toast.success('Plan deleted')
        plans.value = plans.value.filter(p => p.id !== id)
    } catch (err) {
        const msg = err.response?.data?.message || 'Failed to delete plan'
        toast.error(msg)
    } finally {
        deletingId.value = null
    }
}

const addPlan = async () => {
    if (!newPlan.value.name || !newPlan.value.price) {
        toast.error('Plan name and price are required')
        return
    }
    addLoading.value = true
    try {
        await axios.post('/plans', { ...newPlan.value, court_id: courtId, sub_court_id: spaceId || undefined })
        toast.success('Membership plan created!')
        newPlan.value = { name: '', description: '', slot_type: 'unlimited', duration_days: 30, price: '' }
        showForm.value = false
        fetchPlans()
    } catch {
        toast.error('Failed to create plan')
    } finally {
        addLoading.value = false
    }
}
</script>

<template>
    <Teleport to="#header-subject">{{ spaceName || courtName || t('Plans') }}</Teleport>
    <Teleport to="#header-subtitle">{{ spaceId ? spaceName + ' · Plans' : t('Membership Plans') }}</Teleport>

    <div class="min-h-full bg-white">

        <!-- Header -->
        <div class="bg-white px-5 pt-5 pb-5 border-b border-gray-100">
            <h1 class="text-lg font-bold text-on-surface">{{ t('Membership Plans') }}</h1>
            <p class="text-xs text-on-surface-variant">{{ spaceId ? `Plans for ${spaceName || 'this space'}` : t('Create & manage subscription plans for your court') }}</p>
        </div>

        <!-- Content -->
        <div class="px-5 py-5 pb-8">

            <!-- Add Plan Button -->
            <button
                v-if="!showForm"
                @click="showForm = true"
                class="w-full flex items-center justify-center gap-2 bg-white border-2 border-dashed border-black/30 text-on-surface font-semibold py-4 rounded-2xl mb-5 hover:bg-gray-100 transition-colors">
                <Plus :size="18" :stroke-width="2.5" />
                {{ t('Create New Plan') }}
            </button>

            <!-- Add Plan Form -->
            <div v-if="showForm" class="card p-5 mb-5">
                <h3 class="font-bold text-on-surface mb-4">{{ t('New Membership Plan') }}</h3>
                <div class="space-y-4">
                    <div>
                        <label class="block text-xs font-semibold text-on-surface-variant uppercase tracking-wider mb-2">{{ t('Plan Name *') }}</label>
                        <input v-model="newPlan.name" type="text" :placeholder="t('e.g. Monthly Gold, Weekend Pass')" class="input-field" />
                    </div>
                    <div>
                        <label class="block text-xs font-semibold text-on-surface-variant uppercase tracking-wider mb-2">{{ t('Access Type') }}</label>
                        <div class="grid grid-cols-2 gap-2">
                            <button
                                v-for="opt in slotOptions"
                                :key="opt.id"
                                @click="newPlan.slot_type = opt.id"
                                :class="newPlan.slot_type === opt.id
                                    ? opt.bg + ' border-2'
                                    : 'bg-white border-2 border-gray-200'"
                                class="flex items-center gap-2 p-3 rounded-xl transition-all text-left">
                                <component :is="opt.icon" :size="16" :class="opt.cls" />
                                <div>
                                    <p class="text-xs font-bold text-on-surface">{{ t(opt.label) }}</p>
                                    <p class="text-[10px] text-outline">{{ t(opt.desc) }}</p>
                                </div>
                            </button>
                        </div>
                    </div>
                    <div>
                        <label class="block text-xs font-semibold text-on-surface-variant uppercase tracking-wider mb-2">{{ t('Duration') }}</label>
                        <div class="grid grid-cols-4 gap-2 mb-2">
                            <button
                                v-for="p in durationPresets"
                                :key="p.days"
                                @click="newPlan.duration_days = p.days"
                                :class="newPlan.duration_days === p.days
                                    ? 'bg-primary text-white border-black'
                                    : 'bg-white text-on-surface-variant border-gray-200'"
                                class="py-2 rounded-xl border-2 text-xs font-semibold transition-all">
                                {{ t(p.label) }}
                            </button>
                        </div>
                        <div class="flex items-center gap-2">
                            <input
                                v-model.number="newPlan.duration_days"
                                type="number"
                                :placeholder="t('Or enter custom days')"
                                class="input-field text-sm" />
                            <span class="text-sm text-on-surface-variant shrink-0 font-medium">{{ t('days') }}</span>
                        </div>
                    </div>
                    <div>
                        <label class="block text-xs font-semibold text-on-surface-variant uppercase tracking-wider mb-2">{{ t('Price (₹) *') }}</label>
                        <input v-model="newPlan.price" type="number" placeholder="e.g. 1500" class="input-field" />
                    </div>
                    <div>
                        <label class="block text-xs font-semibold text-on-surface-variant uppercase tracking-wider mb-2">{{ t('Description') }}</label>
                        <textarea v-model="newPlan.description" rows="2" :placeholder="t('What\'s included in this plan...')" class="input-field resize-none text-sm"></textarea>
                    </div>

                    <div class="flex gap-3">
                        <button @click="showForm = false" class="btn-ghost flex-1">{{ t('Cancel') }}</button>
                        <button
                            @click="addPlan"
                            :disabled="addLoading"
                            class="btn-primary flex-1 flex items-center justify-center gap-2">
                            <span v-if="addLoading" class="w-4 h-4 border-2 border-white/30 border-t-white rounded-full animate-spin"></span>
                            <template v-else>
                                <Check :size="16" />
                                {{ t('Create Plan') }}
                            </template>
                        </button>
                    </div>
                </div>
            </div>

            <!-- Plans List -->
            <h2 class="section-title mb-3">{{ t('Active Plans') }}</h2>

            <div v-if="loading" class="space-y-3">
                <div v-for="i in 2" :key="i" class="card p-4 animate-pulse">
                    <div class="h-4 bg-slate-200 rounded w-2/3 mb-2"></div>
                    <div class="h-3 bg-slate-200 rounded w-1/2"></div>
                </div>
            </div>

            <div v-else-if="plans.length === 0" class="text-center py-12">
                <div class="w-16 h-16 bg-gray-100 rounded-full flex items-center justify-center mx-auto mb-4">
                    <Tag :size="28" class="text-gray-300" />
                </div>
                <p class="font-semibold text-on-surface-variant">{{ t('No plans yet') }}</p>
                <p class="text-sm text-outline mt-1">{{ t('Create membership plans to offer subscriptions to players.') }}</p>
            </div>

            <div v-else class="space-y-4">
                <div
                    v-for="(plan, index) in plans"
                    :key="plan.id"
                    class="card p-5 relative overflow-hidden">
                    <!-- Popular badge -->
                    <div v-if="index === 0" class="absolute top-0 right-0 bg-primary text-white text-[10px] font-bold px-3 py-1 rounded-bl-xl">
                        {{ t('POPULAR') }}
                    </div>

                    <div class="flex items-start justify-between gap-3 mb-3">
                        <div>
                            <h3 class="font-bold text-on-surface text-base">{{ plan.name }}</h3>
                            <p v-if="plan.description" class="text-sm text-on-surface-variant mt-0.5">{{ plan.description }}</p>
                        </div>
                        <div class="text-right shrink-0">
                            <p class="text-2xl font-bold text-on-surface">{{ rupees(plan.price) }}</p>
                        </div>
                    </div>

                    <div class="flex items-center gap-3 flex-wrap text-sm text-on-surface-variant">
                        <span class="flex items-center gap-1.5">
                            <Calendar :size="14" class="text-outline" />
                            {{ plan.duration_days }} {{ t('days validity') }}
                        </span>
                        <span class="flex items-center gap-1.5 text-on-surface font-medium">
                            <IndianRupee :size="13" />
                            {{ Math.round(plan.price / plan.duration_days) }}/day
                        </span>
                        <span v-if="plan.slot_type" :class="(slotMeta[plan.slot_type] || slotMeta.unlimited).cls"
                            class="text-[11px] font-bold px-2 py-0.5 rounded-full">
                            {{ (slotMeta[plan.slot_type] || slotMeta.unlimited).label }}
                        </span>
                    </div>

                    <div class="mt-3 pt-3 border-t border-gray-100 flex justify-end">
                        <button
                            @click="deletePlan(plan.id)"
                            :disabled="deletingId === plan.id"
                            class="flex items-center gap-1.5 text-xs font-semibold text-due hover:text-due disabled:opacity-50 transition-colors">
                            <span v-if="deletingId === plan.id" class="w-3 h-3 border-2 border-red-300 border-t-red-500 rounded-full animate-spin"></span>
                            <Trash2 v-else :size="14" />
                            {{ t('Delete Plan') }}
                        </button>
                    </div>
                </div>
            </div>

            <!-- Info note -->
            <div class="mt-5 flex items-start gap-2 bg-blue-50 border border-blue-100 rounded-2xl p-4">
                <Info :size="15" class="text-blue-500 shrink-0 mt-0.5" />
                <p class="text-xs text-blue-700">{{ t('Plans are visible to players on your court\'s booking page. Players can subscribe for unlimited access during the plan period.') }}</p>
            </div>
        </div>
    </div>
</template>
