// English or Tamil for the customer and business web pages, chosen in the header and remembered
// per browser (docs/admin/DASHBOARD.md, "Tamil is a choice"). Admin pages stay in English.
// Server words come with their own Tamil (label_ta); the words below are the pages' own.
// The Tamil here needs a native speaker's review before go-live.
import { ref } from 'vue'

const KEY = 'kocourt_lang'
export const lang = ref(localStorage.getItem(KEY) === 'ta' ? 'ta' : 'en')

export function setLang(value) {
    lang.value = value === 'ta' ? 'ta' : 'en'
    localStorage.setItem(KEY, lang.value)
    document.documentElement.lang = lang.value
}
document.documentElement.lang = lang.value

const TA = {
    'Sports': 'விளையாட்டு',
    'Halls': 'மண்டபங்கள்',
    'Wedding services': 'திருமண சேவைகள்',
    'Vehicles': 'வாகனங்கள்',
    'Home services': 'வீட்டு சேவைகள்',
    'Beauty': 'அழகு',
    'Health': 'உடல்நலம்',
    'Classes': 'வகுப்புகள்',
    'Repairs': 'பழுது நீக்கம்',
    'Everyday': 'அன்றாடம்',
    'Pets': 'செல்லப்பிராணிகள்',
    'All': 'அனைத்தும்',
    'On KoCourt near you': 'உங்கள் அருகில் KoCourt-இல்',
    'Not on KoCourt yet': 'இன்னும் KoCourt-இல் இல்லை',
    'Found on Google Maps. Call them, or ask them to join KoCourt.': 'Google Maps-இல் கிடைத்தவை. அவர்களை அழைக்கலாம், அல்லது KoCourt-இல் சேரச் சொல்லலாம்.',
    'Nothing here takes bookings on KoCourt near you yet.': 'உங்கள் அருகில் இதில் இன்னும் யாரும் KoCourt-இல் முன்பதிவு ஏற்கவில்லை.',
    'Nothing found nearby.': 'அருகில் எதுவும் கிடைக்கவில்லை.',
    'Upcoming': 'வரவிருப்பவை',
    'All bookings': 'அனைத்து முன்பதிவுகள்',
    'km away': 'கி.மீ தொலைவில்',
    'From': 'தொடக்க விலை',
    'Call': 'அழைக்க',
    'Directions': 'வழி',
    'Ask to join': 'சேரச் சொல்லுங்கள்',
    'Asked': 'கேட்டாயிற்று',
    'Licence checked by KoCourt': 'உரிமம் KoCourt சரிபார்த்தது',
    'Book on the KoCourt app': 'KoCourt செயலியில் முன்பதிவு செய்யுங்கள்',
    'Booking on the website is coming soon. Book now in the KoCourt app.': 'இணையதளத்தில் முன்பதிவு விரைவில் வரும். இப்போது KoCourt செயலியில் முன்பதிவு செய்யுங்கள்.',
    'Menu and prices': 'சேவைகளும் விலைகளும்',
    'Batches': 'வகுப்பு நேரங்கள்',
    'seats left': 'இடங்கள் உள்ளன',
    'seat left': 'இடம் உள்ளது',
    'Full': 'நிறைந்தது',
    'a month': 'மாதத்திற்கு',
    'Open': 'திறந்திருக்கும் நேரம்',
    'Closed on': 'விடுமுறை நாள்',
    'Comes to you within': 'உங்கள் இடத்திற்கு வரும் தூரம்',
    'Serves within': 'சேவை செய்யும் தூரம்',
    'About': 'விவரம்',
    'Details': 'சிறப்பம்சங்கள்',
    'Halls and spaces': 'அரங்குகள்',
    'guests': 'விருந்தினர்',
    'min': 'நிமிடம்',
    'Starts': 'தொடக்கம்',
    'Online': 'ஆன்லைன்',
    'In person': 'நேரில்',
    'Pay at the shop after the service.': 'சேவைக்குப் பிறகு கடையில் பணம் செலுத்துங்கள்.',
    'Pay after the work is done.': 'வேலை முடிந்த பிறகு பணம் செலுத்துங்கள்.',
    'Send your date and get a price.': 'உங்கள் தேதியை அனுப்பி விலையைப் பெறுங்கள்.',
    'This business could not be loaded.': 'இந்த வணிகத்தைத் திறக்க முடியவில்லை.',
    'Loading…': 'ஏற்றுகிறது…',
    'Try again': 'மீண்டும் முயலுங்கள்',
    'Price ready · pay to book': 'விலை தயார் · முன்பதிவு செய்ய பணம் செலுத்துங்கள்',
    'Balance due': 'மீதித் தொகை செலுத்த வேண்டியது',
    'On the way now': 'இப்போது வழியில் உள்ளார்',
    'Fee due': 'கட்டணம் செலுத்த வேண்டியது',
    'Yes': 'ஆம்',
    'No': 'இல்லை',
    'Sun': 'ஞாயிறு', 'Mon': 'திங்கள்', 'Tue': 'செவ்வாய்', 'Wed': 'புதன்', 'Thu': 'வியாழன்', 'Fri': 'வெள்ளி', 'Sat': 'சனி',
}

/** The page's words in the chosen language; English when there is no Tamil yet. */
export const t = (en) => (lang.value === 'ta' ? TA[en] || en : en)

/** A server label in the chosen language: label_ta when Tamil is picked and the server has one. */
export const label = (item, field = 'label') => (lang.value === 'ta' && item?.[`${field}_ta`]) || item?.[field] || ''

/** For tests: every word above has Tamil. */
export const tamilWords = TA
