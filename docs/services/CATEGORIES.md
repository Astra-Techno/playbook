# Service categories: one engine, worldwide

Draft for review, 25 Dec 2026. This lists every kind of business the app could take bookings for, and how they fit one engine that can work in any country.

## 1. How the list is built

Three levels:

| Level | Example | Who defines it |
|---|---|---|
| **Sector** | Vehicles | We do. Used for the home screen and browsing. |
| **Category** | Car service | We do, in one registry (`BusinessCategory`). This is what a business picks when it signs up. |
| **Service** | General service, oil change, wheel alignment | The business, starting from a template we give per category. |

Each category says five things, and the code follows those, never the category's name:

1. **key:** a stable English id (`car_service`). It never changes and is never translated.
2. **method:** how it is booked (section 2).
3. **where:** at the business, at the customer's place, or online. A category can allow more than one: a physiotherapist can see you at the clinic, at home or on a video call.
4. **price:** fixed, per hour, per day, per unit, or by quote.
5. **regions:** `all`, or the countries it makes sense in. Nadaswaram bands are India only; MOT tests are UK only.

It can also list its **details** (fields and filters, as halls do today) and whether it needs a **licence check** (doctors, electricians, gas fitters), which differs by country.

## 2. Booking methods

Seven methods cover everything below. Each method's booking code is written once; every category using it reuses it.

| Method | What the customer books | Free time comes from | Built |
|---|---|---|---|
| **slot** | a resource by the hour | the resource's hours (court, table, room) | yes (sports) |
| **session** | a place by the session or day | the place's sessions and dates | yes (halls) |
| **appointment** | a person's time for a service | staff × service length | yes (salons, garages: `APPOINTMENTS.md`) |
| **visit** | a job at the customer's place | staff, service area and a time window | server (AC, plumbing, cleaning: `VISITS.md`) |
| **quote** | a job priced by the business | an enquiry, then a quote, then the advance | partly (halls' enquiry and quote) |
| **rental** | a number of items for some days | stock per item, per day | no |
| **class** | a seat in a class or a batch | the batch's seats; often paid monthly | built: server and both apps (CLASSES.md) |

**Monthly plans** (a maid every day, a tiffin service, a gym membership) are a way of paying over any method, not a method of their own. Memberships already exist.

## 3. The categories

**Method** is the main method; a second one is in brackets. **Where:** P = at the business, C = at the customer's place, O = online. **Regions:** All = every country.

### 3.1 Home services
| Category | Method | Where | Regions |
|---|---|---|---|
| Home cleaning (regular) | visit | C | All |
| Deep cleaning (move-in, move-out, festival) | visit | C | All |
| Kitchen and bathroom cleaning | visit | C | All |
| Sofa, carpet and mattress cleaning | visit | C | All |
| Water tank and sump cleaning | visit | C | All |
| Window and facade cleaning | visit | C | All |
| Maids and house help (daily, monthly) | visit | C | All |
| Cooks and home chefs | visit | C | All |
| Laundry and ironing (pickup and drop) | visit | C | All |
| Dry cleaning | visit (appointment) | C, P | All |
| Pest control | visit | C | All |
| Termite treatment | visit | C | All |
| Gardening and lawn care | visit | C | All |
| Pool cleaning | visit | C | All |
| Snow removal | visit | C | Cold countries |
| Garbage and junk removal | visit | C | All |
| Home disinfection | visit | C | All |

### 3.2 Repairs and installation
| Category | Method | Where | Regions |
|---|---|---|---|
| Electrician | visit | C | All |
| Plumber | visit | C | All |
| Carpenter | visit | C | All |
| Painter (home painting) | quote | C | All |
| Mason and tiling | quote | C | All |
| Welding and fabrication | quote | C, P | All |
| AC service, repair and gas refill | visit | C | All |
| Refrigerator repair | visit | C | All |
| Washing machine repair | visit | C | All |
| TV and home theatre repair | visit | C | All |
| Water purifier (RO) service | visit | C | All |
| Geyser and water heater repair | visit | C | All |
| Microwave, mixer and small appliance repair | visit (appointment) | C, P | All |
| Chimney and hob service | visit | C | All |
| Inverter and battery service | visit | C | All |
| Solar panel installation and cleaning | quote (visit) | C | All |
| CCTV and security systems | quote | C | All |
| Locksmith | visit | C | All |
| Door, window and grill repair | visit | C | All |
| Waterproofing and leak repair | quote | C | All |
| Furniture assembly | visit | C | All |
| Curtain and blind fitting | visit | C | All |
| Gas stove repair and pipeline | visit | C | All (licensed in some) |
| Borewell and motor pump repair | visit | C | All |
| Lift and elevator service | quote | C | All |
| Handyman (small jobs) | visit | C | All |

### 3.3 Vehicles
| Category | Method | Where | Regions |
|---|---|---|---|
| Car service (general service) | appointment | P (C pickup) | All |
| Bike and scooter service | appointment | P, C | All |
| Car wash | appointment | P, C | All |
| Bike wash | appointment | P, C | All |
| Car detailing, polish and ceramic coating | appointment | P | All |
| Denting and painting | quote | P | All |
| Tyres: fitting and puncture repair | appointment | P, C | All |
| Wheel alignment and balancing | appointment | P | All |
| Car battery replacement | visit | C, P | All |
| Car AC service | appointment | P | All |
| Car electricals and accessories fitting | appointment | P | All |
| Windscreen and glass replacement | appointment | P, C | All |
| EV service and battery check | appointment | P | All |
| Pollution and emission test (PUC) | appointment | P | IN, and similar tests elsewhere |
| Roadworthiness test (MOT) | appointment | P | GB |
| Vehicle inspection (TÜV and similar) | appointment | P | DE and others |
| Truck and bus service | appointment | P | All |
| Auto-rickshaw service | appointment | P | IN and South Asia |
| Tractor service | appointment | P, C | All |
| Roadside help and towing | visit | C | All |
| Driving school | class | P | All |
| Driver on call (hourly or a day) | visit | C | All |

### 3.4 Beauty and personal care
| Category | Method | Where | Regions |
|---|---|---|---|
| Salon (unisex) | appointment | P, C | All |
| Barber shop | appointment | P | All |
| Beauty parlour | appointment | P, C | All |
| Bridal makeup | quote | C, P | All |
| Mehendi and henna | appointment | C | IN, Middle East, South Asia |
| Spa and massage | appointment | P, C | All |
| Nail studio | appointment | P | All |
| Tattoo and piercing | appointment | P | All |
| Threading and waxing | appointment | P, C | All |
| Skin and hair clinic (non-medical) | appointment | P | All |
| Grooming for men at home | appointment | C | All |

### 3.5 Health and wellness
| Category | Method | Where | Regions |
|---|---|---|---|
| General doctor (GP) | appointment | P, O | All (licence check) |
| Specialist doctor | appointment | P, O | All (licence check) |
| Dentist | appointment | P | All (licence check) |
| Eye clinic and optician | appointment | P | All |
| Physiotherapy | appointment | P, C, O | All |
| Lab tests and blood sample collection | appointment | P, C | All |
| Scans and diagnostics | appointment | P | All |
| Siddha, Ayurveda, homeopathy, Unani | appointment | P, O | IN and others |
| Acupuncture and traditional medicine | appointment | P | All |
| Chiropractor | appointment | P | All |
| Dietitian and nutritionist | appointment | P, O | All |
| Counsellor and therapist | appointment | P, O | All |
| Speech and occupational therapy | appointment | P, O | All |
| Home nursing | visit | C | All |
| Elder care and attendants | visit | C | All |
| Vaccination | appointment | P, C | All |
| Hearing clinic | appointment | P | All |
| Veterinary clinic | appointment | P, C | All (licence check) |

### 3.6 Sports and fitness
| Category | Method | Where | Regions |
|---|---|---|---|
| Sports courts and turfs (badminton, football, cricket, tennis, pickleball, basketball) | slot | P | All (built) |
| Cricket nets | slot | P | All |
| Swimming pool (lanes or sessions) | slot (class) | P | All |
| Gym (day pass, membership) | class | P | All |
| Yoga studio | class | P, O | All |
| Martial arts (karate, silambam, taekwondo) | class | P | All |
| Dance fitness and Zumba | class | P, O | All |
| Personal trainer | appointment | P, C, O | All |
| Snooker and pool tables | slot | P | All |
| Bowling | slot | P | All |
| Golf (tee times, ranges) | slot | P | All |
| Skating and ice rinks | slot | P | All |
| Climbing walls | slot | P | All |
| Gaming cafés and esports | slot | P | All |
| Escape rooms | slot | P | All |
| Go-karting and adventure parks | slot | P | All |
| Sports coaching | class | P | All |

### 3.7 Learning and classes
| Category | Method | Where | Regions |
|---|---|---|---|
| School tuition | class (appointment) | P, C, O | All |
| Entrance exam coaching | class | P, O | All |
| Music lessons (vocal, instruments) | class (appointment) | P, C, O | All |
| Dance classes (Bharatanatyam, western) | class | P | All |
| Art and drawing | class | P, O | All |
| Spoken English and languages | class | P, O | All |
| Abacus and mental maths | class | P | All |
| Computer courses and coding | class | P, O | All |
| Cooking classes | class | P, O | All |
| Swimming lessons | class | P | All |
| Summer camps | class | P | All |
| Chess coaching | class | P, O | All |
| Exam centre and certification tests | slot | P | All |

### 3.8 Weddings and events
| Category | Method | Where | Regions |
|---|---|---|---|
| Caterers | quote | C | All |
| Decorators | quote | C | All |
| Flower decoration and garlands | quote | C | All |
| Shamiana, pandal and tents | quote (rental) | C | All |
| Lighting and generators | quote (rental) | C | All |
| Sound, DJ and stage | quote | C | All |
| Photographers and videographers | quote | C | All |
| Wedding planners | quote | C | All |
| Invitation cards and printing | quote | P | All (a Sivakasi strength) |
| Nadaswaram, thavil and melam | quote | C | IN |
| Bands and live music | quote | C | All |
| Priests and pujas | quote (visit) | C | All (by religion) |
| Event anchors and emcees | quote | C | All |
| Kids' party entertainers and magicians | quote | C | All |
| Cakes and bulk sweets | quote | P | All |
| Return gifts | quote | P | All |
| Fireworks for functions | quote | P | Where legal (licence check) |
| Wedding cars | rental | C | All |
| Bridal wear and jewellery rental | rental | P | All |

### 3.9 Venues and spaces
| Category | Method | Where | Regions |
|---|---|---|---|
| Marriage and party halls | session | P | All (built) |
| Farm houses | session | P | All (built) |
| Photo studios | session | P | All (built) |
| Community halls | session | P | All |
| Banquet halls in hotels | session | P | All |
| Rooftop and garden venues | session | P | All |
| Meeting and conference rooms | slot | P | All |
| Co-working desks | slot (class) | P | All |
| Music practice and recording studios | slot | P | All |
| Dance practice rooms | slot | P | All |
| Podcast and video studios | slot | P | All |
| Kitchens for hire | slot | P | All |
| Restaurant tables | slot | P | All |
| Private dining rooms | session | P | All |
| Temple wedding halls | session | P | IN |

### 3.10 Stays
| Category | Method | Where | Regions |
|---|---|---|---|
| Homestays | session (by night) | P | All |
| Guest houses and lodges | session (by night) | P | All |
| Hostels and dorm beds | session (by night) | P | All |
| Paying guest and student rooms (monthly) | class (monthly seat) | P | All |
| Service apartments | session (by night) | P | All |
| Camping and glamping | session (by night) | P | All |

### 3.11 Rentals
| Category | Method | Where | Regions |
|---|---|---|---|
| Car rental (self-drive) | rental | P, C | All |
| Car with driver and outstation cabs | rental | C | All |
| Bike and scooter rental | rental | P | All |
| Bicycle rental | rental | P | All |
| Vans, buses and tempo travellers | rental | C | All |
| Goods vehicles (mini trucks) | rental (visit) | C | All |
| Chairs, tables and utensils | rental | C | All |
| Generators | rental | C | All |
| Cameras and lenses | rental | P | All |
| Costumes | rental | P | All |
| Furniture and appliances (monthly) | rental | C | All |
| Party supplies and bouncy castles | rental | C | All |
| Sports equipment | rental | P | All |
| Tools and machinery | rental | P | All |
| Medical equipment (wheelchairs, oxygen) | rental | C | All |
| Boats and kayaks | rental | P | Coastal and lake areas |

### 3.12 Moving and delivery
| Category | Method | Where | Regions |
|---|---|---|---|
| Packers and movers | quote | C | All |
| House shifting (in town) | quote | C | All |
| Office relocation | quote | C | All |
| Vehicle transport | quote | C | All |
| Local courier and parcel pickup | visit | C | All |
| Storage units | rental | P | All |

### 3.13 Pets
| Category | Method | Where | Regions |
|---|---|---|---|
| Pet grooming | appointment | P, C | All |
| Pet boarding | session (by night) | P | All |
| Dog walking | visit | C | All |
| Pet training | class (visit) | P, C | All |
| Pet sitting | visit | C | All |

### 3.14 Professional services
| Category | Method | Where | Regions |
|---|---|---|---|
| Lawyers and notaries | appointment | P, O | All (licence check) |
| Accountants, auditors and tax filing | appointment (quote) | P, O | All |
| Company registration and licences | quote | O | All (rules by country) |
| Document and government services help (e-sevai and similar) | appointment | P | IN, and similar elsewhere |
| Real estate agents and property visits | appointment | P | All |
| Insurance advisers | appointment | P, O | All |
| Financial planners | appointment | P, O | All |
| Astrologers and horoscope matching | appointment | P, O | IN, South Asia |
| Translators | quote | O | All |
| Architects | quote | P, O | All |
| Interior designers | quote | C | All |
| Surveyors and valuers | visit | C | All |

### 3.15 Tech and digital
| Category | Method | Where | Regions |
|---|---|---|---|
| Mobile phone repair | appointment | P, C | All |
| Laptop and computer repair | appointment (visit) | P, C | All |
| Printer repair | visit | C | All |
| Wi-Fi and network setup | visit | C | All |
| Data recovery | quote | P | All |
| Website and app design | quote | O | All |
| Photography (portraits, products) | appointment | P, C | All |
| Video editing | quote | O | All |

### 3.16 Tailoring and fashion
| Category | Method | Where | Regions |
|---|---|---|---|
| Tailors (measurement, trial) | appointment | P, C | All |
| Blouse and bridal stitching | appointment | P | IN, South Asia |
| Alterations | appointment | P | All |
| Shoe and bag repair | appointment | P | All |
| Personal stylist | appointment | P, C, O | All |

### 3.17 Food
| Category | Method | Where | Regions |
|---|---|---|---|
| Tiffin and meal subscriptions | visit (monthly) | C | All |
| Home chef for an event | quote | C | All |
| Bakery custom orders | quote | P | All |
| Restaurant table booking | slot | P | All |

### 3.18 Farming
| Category | Method | Where | Regions |
|---|---|---|---|
| Tractor and harvester hire | rental (visit) | C | All |
| Drone spraying | visit | C | All |
| Borewell drilling | quote | C | All |
| Soil testing | appointment | P, C | All |
| Farm labour teams | visit | C | All |
| Veterinary visits for livestock | visit | C | All |

### 3.19 Religious and cultural
| Category | Method | Where | Regions |
|---|---|---|---|
| Temple pujas and archanas | slot | P | IN and worldwide temples |
| Home pujas and homams | quote (visit) | C | By religion |
| Church, mosque and gurdwara halls | session | P | All |
| Funeral services | quote | C | All |

### 3.20 Childcare and family
| Category | Method | Where | Regions |
|---|---|---|---|
| Babysitters and nannies | visit | C | All |
| Day care and crèche | class (monthly) | P | All |
| Play areas for kids | slot | P | All |
| Kids' birthday party venues | session | P | All |

About 230 categories in 20 sectors. **We will not list:** adult services, weapons, gambling, or anything that needs a licence we cannot check in that country. Fireworks and medicines are listed only where the licence check exists.

## 4. What "global" needs in the engine

The list works anywhere only if the engine assumes nothing about India or Tamil Nadu. What is built today, and what has to change:

| Area | Today | Needed |
|---|---|---|
| Labels | English plus a Tamil label in the registry | Labels in per-language translation files keyed by category key; plus local search words per language ("mahal", "kalyana mandapam" and "banquet hall" all find halls) |
| Money | paise, ₹ | minor units plus a currency code per country |
| Tax | GST and GSTIN | tax name, rate and ID format per country (GST, VAT, sales tax) |
| Payments | Cashfree | a gateway per country behind the same quote → order → verify flow |
| Time | Asia/Kolkata in code | each business's own time zone |
| Phone and login | +91 and an Indian SMS provider | phone format and SMS provider per country |
| Maps and places | MapmyIndia, then Google | the map provider per country |
| Units | sq ft, km | per country (m², mi) |
| Calendars | Tamil auspicious dates | regional calendars as a layer the business turns on |
| Licence checks | India: an admin checks each licence (LICENCES.md) | per category and country, where needed |

None of these block the next categories in India, but each new piece of code should take them from the business's country rather than assume India.

## 5. Tamil Nadu first: in the apps now

94 kinds are in `BusinessCategory::ALL`, all bookable, with Tamil names in `backend/lang/ta.php`. Kinds marked licence stay hidden until KoCourt checks the licence (docs/services/LICENCES.md).

**First batch (40):**

| Sector | Kinds | Method |
|---|---|---|
| Weddings and events | caterers, flower decoration, stage decoration, photo and video, nadaswaram and melam, pandal and shamiana, sound and lighting, invitation printing, priests and homams, bridal makeup, mehendi, return gifts, sweets in bulk | quote |
| | astrology and horoscope matching | appointment |
| Vehicles | bike and scooter service, car service, bike and car wash, tyres and puncture | appointment |
| | vehicle battery | visit |
| Home services | AC service, electrician (licence), plumber, RO service, tank and sump cleaning, deep cleaning, pest control (licence) | visit |
| Beauty | salon, beauty parlour, barber shop | appointment |
| Health | doctor and clinic, dentist, lab tests, Siddha and Ayurveda, physiotherapy (all licence) | appointment |
| Classes | tuition, abacus, spoken English, Bharatanatyam, Carnatic music, silambam | class |

**Second batch (50)**, with three new sections: Repairs and building, Everyday services, and Pets.

| Sector | Kinds | Method |
|---|---|---|
| Repairs and building | carpenter, fridge repair, washing machine repair, TV repair, inverter and UPS battery, gas stove repair, motor pump and borewell repair, locksmith | visit |
|  | mobile phone repair, laptop and computer repair | appointment |
|  | painters, masons and tiling, waterproofing and leak repair, welding and grills, CCTV and security, solar panels, borewell drilling | quote |
| Home services | sofa and carpet cleaning, termite treatment (licence), laundry and ironing pickup | visit |
| Vehicles | towing and roadside help | visit |
|  | wheel alignment and balancing, car AC service, pollution (PUC) test, auto-rickshaw service | appointment |
| Beauty | spa and massage | appointment |
| Health | eye clinic and optician (licence) | appointment |
| Pets | veterinary clinic (licence), pet grooming | appointment |
| Everyday services | tailors, e-Sevai and document help, accountants and tax filing | appointment |
|  | packers and movers, interior designers | quote |
| Weddings and events | wedding planners, bands and live music, event anchors, cakes and bakery orders | quote |
| Classes | gym, yoga, karate and martial arts, dance (western and folk), music instruments, drawing and art, chess, computer courses, exam coaching (NEET, TNPSC), driving school | class |
| Halls and venues | community hall, temple wedding hall | session |

The Tamil names are a first draft for a native speaker to review.

**Kept for later:**
- **Need a new method:** rentals (wedding cars, chairs and utensils, generators, tempo travellers, self-drive cars, tractors) and stays by the night (lodges, homestays, pet boarding).
- **Need police verification, not just a licence photo:** maids, cooks, babysitters, home nurses and elder care. They work inside customers' homes, often with children or elders.

## 6. Suggested order

1. **The registry change:** move labels to translation files, add `where`, `price`, `regions` and the licence flag, keep keys stable. The hall categories move first.
2. **appointment:** salons, barbers, clinics, car and bike service centres, mobile repair.
3. **visit:** cleaning, electricians, plumbers, AC service, pest control.
4. **quote** without a venue: caterers, decorators, photographers, printing, using the halls' enquiry flow.
5. **rental** and **class**.
6. Global pieces (section 4) as each is needed for a first country outside India.
