// v-swipe-close="close" on a bottom sheet's panel: drag it down with a finger to close it.
// The panel follows the finger and can be caught mid-way; let go past a third of its height
// (or with a quick flick) and it slides away, otherwise it springs back. A drag starts only
// when the sheet's list is scrolled to the top, and never from a text field.
const NO_DRAG = 'input, textarea, select, [contenteditable], [data-no-swipe]'

export const swipeClose = {
    mounted(el, binding) {
        let startY = 0, startT = 0, dy = 0, active = false, moved = false
        const reduce = () => window.matchMedia?.('(prefers-reduced-motion: reduce)').matches

        const start = (e) => {
            if (e.touches.length !== 1 || e.target.closest(NO_DRAG)) return
            const list = e.target.closest('.overflow-y-auto, .overflow-auto')
            if (list && list !== el && list.scrollTop > 0) return
            startY = e.touches[0].clientY
            startT = Date.now()
            dy = 0
            moved = false
            active = true
        }
        const move = (e) => {
            if (!active) return
            const d = e.touches[0].clientY - startY
            if (!moved && d < 8) { if (d < -4) active = false; return }
            moved = true
            dy = Math.max(0, d)
            e.preventDefault() // the sheet moves, the page under it does not scroll
            el.style.transition = 'none'
            el.style.transform = `translateY(${dy}px)`
        }
        const end = () => {
            if (!active) return
            active = false
            if (!moved) return
            const speed = dy / Math.max(1, Date.now() - startT)
            if (dy > el.offsetHeight / 3 || (speed > 0.6 && dy > 40)) {
                el.style.transition = reduce() ? 'none' : 'transform .2s ease-out'
                el.style.transform = 'translateY(100%)'
                setTimeout(() => {
                    binding.value?.()
                    setTimeout(() => { el.style.transition = ''; el.style.transform = '' }, 400)
                }, reduce() ? 0 : 180)
            } else {
                el.style.transition = reduce() ? 'none' : 'transform .28s cubic-bezier(.2, .9, .3, 1.15)'
                el.style.transform = ''
            }
        }
        el.addEventListener('touchstart', start, { passive: true })
        el.addEventListener('touchmove', move, { passive: false })
        el.addEventListener('touchend', end)
        el.addEventListener('touchcancel', end)
    },
}
