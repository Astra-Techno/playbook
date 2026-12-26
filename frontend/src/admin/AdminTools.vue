<script setup>
// The earlier admin page (users, claims, payouts, demand, refunds), kept whole inside the new
// frame until each part gets its own dashboard page (docs/admin/DASHBOARD.md).
import AdminView from '../views/AdminView.vue'
</script>

<template>
    <div class="mx-auto max-w-2xl overflow-hidden rounded-xl border border-slate-200 bg-surface shadow-sm">
        <AdminView />
    </div>
</template>
