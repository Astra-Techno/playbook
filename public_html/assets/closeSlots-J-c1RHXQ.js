import{c,m as o}from"./index-NC8hboew.js";/**
 * @license lucide-vue-next v0.575.0 - ISC
 *
 * This source code is licensed under the ISC license.
 * See the LICENSE file in the root directory of this source tree.
 */const h=c("calendar-off",[["path",{d:"M4.2 4.2A2 2 0 0 0 3 6v14a2 2 0 0 0 2 2h14a2 2 0 0 0 1.82-1.18",key:"16swn3"}],["path",{d:"M21 15.5V6a2 2 0 0 0-2-2H9.5",key:"yhw86o"}],["path",{d:"M16 2v4",key:"4m81vk"}],["path",{d:"M3 10h7",key:"1wap6i"}],["path",{d:"M21 10h-5.5",key:"quycpq"}],["path",{d:"m2 2 20 20",key:"1ooewy"}]]);/**
 * @license lucide-vue-next v0.575.0 - ISC
 *
 * This source code is licensed under the ISC license.
 * See the LICENSE file in the root directory of this source tree.
 */const l=c("repeat",[["path",{d:"m17 2 4 4-4 4",key:"nntrym"}],["path",{d:"M3 11v-1a4 4 0 0 1 4-4h14",key:"84bu3i"}],["path",{d:"m7 22-4-4 4-4",key:"1wqhfi"}],["path",{d:"M21 13v1a4 4 0 0 1-4 4H3",key:"1rx37r"}]]);async function d(s){var n,r;try{return await o.post("/blocked-slots",s),!0}catch(t){const a=(n=t.response)==null?void 0:n.data;if(((r=t.response)==null?void 0:r.status)!==409||!Array.isArray(a==null?void 0:a.bookings))throw t;const i=a.bookings.map(e=>`• ${e.player} · ${String(e.start_time).slice(0,16)}${e.space_name?" · "+e.space_name:""}`);if(!window.confirm(`${a.message}

${i.join(`
`)}

OK: cancel ${a.bookings.length===1?"it":"them"} with a full refund (players are told) and close.
Cancel: go back.`))return!1;for(const e of a.bookings)await o.delete(`/bookings/${e.id}`);return await o.post("/blocked-slots",{...s,bookings_ack:!0}),!0}}export{h as C,l as R,d as c};
