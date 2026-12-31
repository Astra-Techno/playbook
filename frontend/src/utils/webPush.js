// Browser push (Firebase) is off for now: the firebase package is removed and nothing here
// talks to Firebase. The site still shows every notice in the bell, and the business pages'
// new-order popup still checks the server while they are open. To bring push back, restore
// this file, public/push-sw.js and the firebase package from git history.

import { ref } from 'vue'

export const webPushAvailable = false
export const pushPermission = ref('unsupported')

export const savedPushToken = () => null

/** Off: never asks for permission and sends no token. */
export async function enableWebPush() {
    return false
}

export const forgetWebPush = () => {}

/** Off: there are no pushes to listen for. */
export function listenForPushes() {}
