/** @type {import('tailwindcss').Config} */
export default {
    content: [
        "./index.html",
        "./src/**/*.{vue,js,ts,jsx,tsx}",
    ],
    theme: {
        extend: {
            fontFamily: {
                // Matchday type system, same roles as kocourt_shared/lib/core/fonts.dart
                sans:    ['"Noto Sans"', '"Noto Sans Tamil"', 'system-ui', 'sans-serif'],
                display: ['"Noto Sans"', '"Noto Sans Tamil"', 'system-ui', 'sans-serif'],
                score:   ['"Barlow Condensed"', '"Arial Narrow"', 'system-ui', 'sans-serif'],
            },
            colors: {
                // Navy, cream and amber palette, the same as the apps: white page, a neutral light grey for soft fills (named cream from the earlier look) (BrandTokens.player in kocourt_shared/lib/core/theme.dart)
                primary:                    '#16284C',
                'primary-dark':             '#0E1A33',
                'on-primary':               '#ffffff',
                'primary-container':        '#2A4479',
                'on-primary-container':     '#fffbff',
                'inverse-primary':          '#FFB547',
                // Amber highlight: offers, banner buttons, pins. Always with navy text.
                amber:                      { brand: '#FFB547' },
                cream:                      '#F4F5F7',
                'cream-deep':               '#ECEEF1',
                // The old violet and purple classes now draw the navy scale.
                violet:                     { 50: '#EEF1F7', 100: '#DCE3EF', 200: '#B9C6DE', 300: '#8FA3C7', 400: '#5F7AAA', 500: '#3A578C', 600: '#22396B', 700: '#16284C', 800: '#101E3A', 900: '#0B1529' },
                purple:                     { 50: '#EEF1F7', 100: '#DCE3EF', 200: '#B9C6DE', 300: '#8FA3C7', 400: '#5F7AAA', 500: '#3A578C', 600: '#22396B', 700: '#16284C', 800: '#101E3A', 900: '#0B1529' },
                secondary:                  '#047857',
                'on-secondary':             '#ffffff',
                'secondary-container':      '#E7F8F0',
                'on-secondary-container':   '#047857',
                tertiary:                   '#5B6475',
                surface:                    '#ffffff',
                'surface-dim':              '#E6E8F0',
                'surface-bright':           '#ffffff',
                'surface-container-lowest': '#ffffff',
                'surface-container-low':    '#F4F5F7',
                'surface-container':        '#F0F1F5',
                'surface-container-high':   '#ECEEF4',
                'surface-container-highest':'#E6E8F0',
                'surface-variant':          '#E6E8F0',
                'on-surface':               '#14213D',
                'on-surface-variant':       '#5B6475',
                'inverse-surface':          '#14213D',
                'inverse-on-surface':       '#f0f1f2',
                outline:                    '#6B7280',
                'outline-variant':          '#E5E7EB',
                error:                      '#B91C1C',
                'on-error':                 '#ffffff',
                'error-container':          '#FEECEC',
                // v4 status tones (tags): free / ending / due
                'free':                     '#047857',
                'free-container':           '#E7F8F0',
                'ending':                   '#B45309',
                'ending-container':         '#FFF4E5',
                'due':                      '#B91C1C',
                'due-container':            '#FEECEC',
                // Legacy aliases so existing components don't break
                ink: {
                    base:  '#14213D',
                    muted: '#5B6475',
                    light: '#6B7280',
                },
            },
            boxShadow: {
                'card':    '0 1px 2px rgba(17,24,39,0.04)',
                'card-lg': '0 8px 24px rgba(0,0,0,0.08)',
                'nav':     '0 -10px 30px rgba(0,0,0,0.06)',
                'fab':     '0 8px 20px rgba(22,40,76,0.25)',
                'premium': '0 1px 2px rgba(17,24,39,0.04)',
                'float':   '0 8px 20px rgba(22,40,76,0.25)',
                'soft':    '0 2px 8px rgba(0,0,0,0.04)',
            },
            borderRadius: {
                DEFAULT: '0.5rem',
                sm:      '0.25rem',
                md:      '0.75rem',
                lg:      '1rem',
                xl:      '1.5rem',
                '2xl':   '1rem',
                '3xl':   '1.5rem',
                full:    '9999px',
            },
        },
    },
    plugins: [],
}
