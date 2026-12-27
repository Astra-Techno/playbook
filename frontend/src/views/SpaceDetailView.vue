<script setup>
import { t } from '../i18n'
import { rupees } from '../utils/format'
import { ref, computed, onMounted } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { useToastStore } from '../stores/toast'
import {
    Tag, Award, Ban, CalendarCheck, CalendarDays, Users, Lock,
    ChevronRight, Loader2, LayoutGrid, UserCheck
} from 'lucide-vue-next'

const route  = useRoute()
const router = useRouter()
const toast  = useToastStore()

const venueId = route.params.id
const spaceId = route.params.spaceId

const space   = ref(null)
const loading = ref(true)

onMounted(async () => {
    try {
        const res = await axios.get(`/sub-courts/${spaceId}`)
        space.value = res.data.space
    } catch {
        toast.error('Failed to load space')
        router.replace(`/my-venues/${venueId}/spaces`)
    } finally {
        loading.value = false
    }
})

const menuItems = computed(() => [
    {
        label: 'Calendar',
        desc:  'Day & week view for this space',
        icon:  CalendarDays,
        to:    `/my-venues/${venueId}/calendar?space=${spaceId}`,
    },
    {
        label: 'Pricing Rules',
        desc:  'Set peak hour rates and special prices',
        icon:  Tag,
        to:    `/my-venues/${venueId}/spaces/${spaceId}/pricing`,
    },
    {
        label: 'Membership Plans',
        desc:  'Create subscription plans for this space',
        icon:  Award,
        to:    `/my-venues/${venueId}/spaces/${spaceId}/plans`,
    },
    {
        label: 'Block Slots',
        desc:  'Mark time slots as unavailable',
        icon:  Ban,
        to:    `/my-venues/${venueId}/spaces/${spaceId}/block`,
    },
    {
        label: 'Bookings',
        desc:  'View all bookings for this space',
        icon:  CalendarCheck,
        to:    `/my-venues/${venueId}/spaces/${spaceId}/bookings`,
    },
    {
        label: 'Members',
        desc:  'Active subscribers for this space',
        icon:  UserCheck,
        to:    `/my-venues/${venueId}/spaces/${spaceId}/members`,
    },
])
</script>

<template>
    <Teleport to="#header-subject">{{ space?.name || t('Space') }}</Teleport>
    <Teleport to="#header-subtitle">{{ t('Space Settings') }}</Teleport>

    <div class="min-h-full bg-white">

        <div v-if="loading" class="flex items-center justify-center h-64">
            <Loader2 :size="28" class="text-on-surface animate-spin" />
        </div>

        <template v-else-if="space">
            <!-- Space info card -->
            <div class="mx-4 mt-5 bg-white rounded-2xl overflow-hidden shadow-sm ring-1 ring-slate-100 mb-5">
                <!-- Image or placeholder -->
                <div class="relative h-36 bg-gray-100">
                    <img v-if="space.image_url" :src="space.image_url"
                        class="w-full h-full object-cover"
                        onerror="this.style.display='none'" />
                    <div v-else class="w-full h-full flex items-center justify-center">
                        <LayoutGrid :size="40" :stroke-width="1.5" class="text-gray-300" />
                    </div>
                    <!-- Mode badge -->
                    <div class="absolute top-3 left-3 flex items-center gap-1 px-2.5 py-1 rounded-full text-[11px] font-bold shadow-sm"
                        :class="space.booking_mode === 'shared'
                            ? 'bg-blue-500 text-white'
                            : 'bg-emerald-500 text-white'">
                        <Users v-if="space.booking_mode === 'shared'" :size="10" :stroke-width="3" />
                        <Lock v-else :size="10" :stroke-width="3" />
                        {{ space.booking_mode === 'shared' ? `Shared · ${space.capacity} cap` : t('Exclusive') }}
                    </div>
                </div>

                <div class="p-4">
                    <h1 class="text-xl font-bold text-on-surface">{{ space.name }}</h1>
                    <p v-if="space.description" class="text-sm text-on-surface-variant mt-0.5">{{ space.description }}</p>
                    <div class="mt-3 flex items-end justify-between">
                        <div v-if="space.hourly_rate">
                            <span class="text-xs text-outline font-medium block">{{ t('Rate') }}</span>
                            <span class="text-on-surface font-bold text-lg">{{ rupees(space.hourly_rate) }}<span class="text-sm font-normal text-on-surface-variant">{{ t('/hr') }}</span></span>
                        </div>
                        <div v-else>
                            <span class="text-xs text-outline">{{ t('Uses venue base rate') }}</span>
                        </div>
                        <button @click="router.push(`/my-venues/${venueId}/spaces`)"
                            class="text-xs font-bold text-on-surface bg-gray-100 px-3 py-1.5 rounded-full">
                            {{ t('All Spaces') }}
                        </button>
                    </div>
                </div>
            </div>

            <!-- Menu -->
            <div class="px-4 pb-8">
                <p class="text-[11px] font-bold text-outline uppercase tracking-widest mb-2 px-1">{{ t('Configure') }}</p>
                <div class="bg-white rounded-2xl overflow-hidden divide-y divide-slate-50" style="box-shadow:0 1px 6px rgba(0,0,0,0.06)">
                    <button
                        v-for="item in menuItems"
                        :key="item.label"
                        @click="router.push(item.to)"
                        class="w-full flex items-center gap-3 px-4 py-3.5 hover:bg-white active:bg-gray-100 transition-colors">
                        <div class="w-9 h-9 bg-gray-100 rounded-xl flex items-center justify-center shrink-0">
                            <component :is="item.icon" :size="17" class="text-on-surface-variant" />
                        </div>
                        <div class="flex-1 text-left">
                            <p class="text-sm font-semibold text-on-surface">{{ t(item.label) }}</p>
                            <p class="text-xs text-outline">{{ t(item.desc) }}</p>
                        </div>
                        <ChevronRight :size="15" class="text-gray-300" />
                    </button>
                </div>
            </div>
        </template>

    </div>
</template>
