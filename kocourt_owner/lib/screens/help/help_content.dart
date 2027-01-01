// Help pages in the Owner app, in English and Tamil. Plain data so tests can check every
// line has both languages. The Tamil is a first pass: have a Tamil speaker check it.

class HelpLine {
  final String en;
  final String ta;
  const HelpLine(this.en, this.ta);

  String text(String language) => language == 'ta' ? ta : en;
}

class HelpSection {
  final HelpLine title;
  final List<HelpLine> lines;
  const HelpSection(this.title, this.lines);
}

class HelpTopic {
  final String id;
  final HelpLine title;
  final HelpLine summary;
  final List<HelpSection> sections;
  const HelpTopic({required this.id, required this.title, required this.summary, required this.sections});
}

const helpTopics = <HelpTopic>[
  HelpTopic(
    id: 'setup',
    title: HelpLine('Setting up a venue', 'அரங்கத்தை அமைத்தல்'),
    summary: HelpLine(
      'For the KoCourt executive. One visit of about 30 minutes; the owner spends about 5.',
      'KoCourt அலுவலருக்கு. சுமார் 30 நிமிட ஒரு வருகை; உரிமையாளருக்கு சுமார் 5 நிமிடம்.',
    ),
    sections: [
      HelpSection(HelpLine('Before you go', 'செல்வதற்கு முன்'), [
        HelpLine('Sign in to KoCourt Partner once, and ask the KoCourt admin to add you as an executive.', 'KoCourt Partner-இல் ஒருமுறை உள்நுழையுங்கள்; உங்களை அலுவலராகச் சேர்க்க KoCourt நிர்வாகியிடம் கேளுங்கள்.'),
        HelpLine('Ask the owner if you may photograph the member pages of their ledger.', 'பதிவேட்டின் உறுப்பினர் பக்கங்களைப் புகைப்படம் எடுக்க உரிமையாளரிடம் அனுமதி கேளுங்கள்.'),
        HelpLine('Note the owner’s own mobile number. They sign in with it on their own phone.', 'உரிமையாளரின் சொந்த மொபைல் எண்ணைக் குறித்துக்கொள்ளுங்கள். அவர் அதைக் கொண்டு தனது போனில் உள்நுழைவார்.'),
      ]),
      HelpSection(HelpLine('1. Start the setup (1 minute)', '1. அமைப்பைத் தொடங்குங்கள் (1 நிமிடம்)'), [
        HelpLine('On My venues, tap Venue setups, then Set up a venue.', 'எனது அரங்கங்கள் திரையில் அரங்க அமைப்புகள், பிறகு அரங்கத்தை அமைக்கவும் தட்டுங்கள்.'),
        HelpLine('Pick the venue from the nearby list if it is there, or type its name.', 'அருகிலுள்ள பட்டியலில் இருந்தால் அரங்கத்தைத் தேர்ந்தெடுங்கள், இல்லையெனில் பெயரைத் தட்டச்சு செய்யுங்கள்.'),
        HelpLine('Enter the owner’s mobile number and tap Start setup.', 'உரிமையாளரின் மொபைல் எண்ணை உள்ளிட்டு அமைப்பைத் தொடங்கு தட்டுங்கள்.'),
      ]),
      HelpSection(HelpLine('2. Venue (1 minute)', '2. அரங்கம் (1 நிமிடம்)'), [
        HelpLine('Check the name and address. Add a landmark and a venue phone if the owner wants one.', 'பெயரையும் முகவரியையும் சரிபாருங்கள். உரிமையாளர் விரும்பினால் அடையாளமும் அரங்க போனும் சேருங்கள்.'),
      ]),
      HelpSection(HelpLine('3. Six questions (5 minutes)', '3. ஆறு கேள்விகள் (5 நிமிடம்)'), [
        HelpLine('Which sport?', 'எந்த விளையாட்டு?'),
        HelpLine('How many courts?', 'எத்தனை கோர்ட்டுகள்?'),
        HelpLine('What time do you open and close?', 'எத்தனை மணிக்குத் திறந்து மூடுகிறீர்கள்?'),
        HelpLine('What is the normal price per hour?', 'சாதாரண மணிநேரக் கட்டணம் என்ன?'),
        HelpLine('What is the evening and weekend price? (Weekdays 5 PM to 9 PM and all weekend. Blank if the same.)', 'மாலை மற்றும் வார இறுதிக் கட்டணம் என்ன? (வார நாட்களில் மாலை 5 முதல் இரவு 9 வரை, வார இறுதி முழுவதும். அதே என்றால் காலியாக.)'),
        HelpLine('How do players pay? Usually cash or UPI at the desk.', 'வீரர்கள் எப்படிச் செலுத்துகிறார்கள்? பொதுவாகக் கவுண்டரில் ரொக்கம் அல்லது UPI.'),
        HelpLine('Everything else has a default: Court 1, Court 2… share the hours and prices, standard cancellation terms, and the venue stays private.', 'மற்றவை இயல்பாக அமையும்: கோர்ட் 1, கோர்ட் 2… ஒரே நேரமும் விலையும், வழக்கமான ரத்து விதிமுறைகள், அரங்கம் தனிப்பட்டதாக இருக்கும்.'),
      ]),
      HelpSection(HelpLine('4. Monthly plans (2 minutes)', '4. மாதாந்திர திட்டங்கள் (2 நிமிடம்)'), [
        HelpLine('Ask “What plans do you sell?” Add each with its name, number of days and price.', '“எந்தத் திட்டங்களை விற்கிறீர்கள்?” என்று கேளுங்கள். ஒவ்வொன்றையும் பெயர், நாட்கள், விலையுடன் சேருங்கள்.'),
        HelpLine('Skip this if the venue has no members.', 'உறுப்பினர்கள் இல்லையெனில் இதைத் தவிருங்கள்.'),
      ]),
      HelpSection(HelpLine('5. Members from the ledger (about 10 minutes for 30)', '5. பதிவேட்டிலிருந்து உறுப்பினர்கள் (30 பேருக்குச் சுமார் 10 நிமிடம்)'), [
        HelpLine('Photograph the member pages. The venue’s staff do nothing.', 'உறுப்பினர் பக்கங்களைப் புகைப்படம் எடுங்கள். அரங்க ஊழியர்கள் எதுவும் செய்ய வேண்டாம்.'),
        HelpLine('Type one row per member: name, phone if the ledger has it, the ledger’s plan word, the date paid or the end date, and anything still owed.', 'ஒரு உறுப்பினருக்கு ஒரு வரிசை: பெயர், பதிவேட்டில் இருந்தால் போன், திட்டச் சொல், செலுத்திய தேதி அல்லது முடியும் தேதி, நிலுவை.'),
        HelpLine('Tap Save and check. Green rows are ready; amber rows show the reason.', 'சேமித்துச் சரிபார் தட்டுங்கள். பச்சை வரிசைகள் தயார்; மஞ்சள் வரிசைகள் காரணத்தைக் காட்டும்.'),
        HelpLine('For a member written twice, tap Keep both or Set aside. A set-aside row is never lost.', 'இரண்டு முறை எழுதப்பட்டவருக்கு இரண்டையும் வை அல்லது ஒதுக்கி வை தட்டுங்கள். ஒதுக்கிய வரிசை இழக்கப்படாது.'),
        HelpLine('Match each plan word (like Morning or Mrng) to a plan once, then tap Save plan matches.', 'ஒவ்வொரு திட்டச் சொல்லையும் (காலை, Mrng போன்றவை) ஒருமுறை ஒரு திட்டத்துடன் இணைத்து, திட்ட இணைப்புகளைச் சேமி தட்டுங்கள்.'),
        HelpLine('Terms that ended more than 30 days ago stay in the ledger.', '30 நாட்களுக்கு முன்பே முடிந்த காலங்கள் பதிவேட்டிலேயே இருக்கும்.'),
      ]),
      HelpSection(HelpLine('6. Hand over to the owner (2 to 3 minutes)', '6. உரிமையாளரிடம் ஒப்படைத்தல் (2–3 நிமிடம்)'), [
        HelpLine('When nothing is missing, ask the owner to sign in to KoCourt Partner on their own phone with the number you entered.', 'எதுவும் குறையாதபோது, நீங்கள் உள்ளிட்ட எண்ணுடன் தனது போனில் KoCourt Partner-இல் உள்நுழையும்படி உரிமையாளரிடம் சொல்லுங்கள்.'),
        HelpLine('They open “Your venue setup is ready to check”, read the one summary and tap This is correct.', '“உங்கள் அரங்க அமைப்பு சரிபார்க்கத் தயார்” திறந்து, சுருக்கத்தைப் படித்து, இது சரி தட்டுவார்.'),
        HelpLine('If anything is wrong, fix it on your phone while they wait.', 'ஏதாவது தவறாக இருந்தால், அவர் காத்திருக்கும்போதே உங்கள் போனில் சரிசெய்யுங்கள்.'),
        HelpLine('No message goes to any member at this point.', 'இப்போது எந்த உறுப்பினருக்கும் செய்தி போகாது.'),
      ]),
      HelpSection(HelpLine('Before you leave', 'கிளம்புவதற்கு முன்'), [
        HelpLine('Show the owner Today’s ledger: tap an empty line to write a walk-in with name and amount.', 'உரிமையாளருக்கு இன்றைய பதிவேட்டைக் காட்டுங்கள்: காலி வரியைத் தட்டி பெயரும் தொகையும் எழுதலாம்.'),
        HelpLine('Show staff Members: the Owes tag with Collect, and Add phone for members with No phone.', 'ஊழியர்களுக்கு உறுப்பினர்கள் திரையைக் காட்டுங்கள்: நிலுவை குறியும் வசூலியும், போன் இல்லாதவர்களுக்குப் போன் சேர்.'),
        HelpLine('Tell the owner the venue is private for the first week, and they can keep the paper ledger.', 'முதல் வாரம் அரங்கம் தனிப்பட்டது என்றும், காகிதப் பதிவேட்டைத் தொடரலாம் என்றும் சொல்லுங்கள்.'),
      ]),
    ],
  ),
  HelpTopic(
    id: 'first-week',
    title: HelpLine('Your first week and going public', 'முதல் வாரமும் பொதுவில் திறப்பதும்'),
    summary: HelpLine(
      'For owners. The venue stays private until you tap Start taking bookings.',
      'உரிமையாளர்களுக்கு. முன்பதிவு ஏற்கத் தொடங்கு தட்டும் வரை அரங்கம் தனிப்பட்டது.',
    ),
    sections: [
      HelpSection(HelpLine('While it is private', 'தனிப்பட்டதாக இருக்கும்போது'), [
        HelpLine('Walk-ins, members, the court register and Today’s ledger all work. Customers cannot find the venue yet.', 'நேரில் வருபவர்கள், உறுப்பினர்கள், கோர்ட் பதிவேடு, இன்றைய பதிவேடு அனைத்தும் இயங்கும். வாடிக்கையாளர்கள் இன்னும் அரங்கத்தைக் காண முடியாது.'),
        HelpLine('KoCourt checks your venue in the background. The venue screen shows what is still needed.', 'KoCourt உங்கள் அரங்கத்தைப் பின்னணியில் சரிபார்க்கிறது. இன்னும் தேவையானவற்றை அரங்கத் திரை காட்டும்.'),
        HelpLine('If you keep the paper ledger, send one photo of the day’s page each evening.', 'காகிதப் பதிவேட்டைத் தொடர்ந்தால், தினமும் மாலை அன்றைய பக்கத்தின் ஒரு புகைப்படம் அனுப்புங்கள்.'),
      ]),
      HelpSection(HelpLine('Going public', 'பொதுவில் திறத்தல்'), [
        HelpLine('After KoCourt’s check, the venue screen shows Start taking bookings.', 'KoCourt சரிபார்த்த பிறகு, அரங்கத் திரையில் முன்பதிவு ஏற்கத் தொடங்கு தெரியும்.'),
        HelpLine('Tap it when the app has matched your ledger for a week. Customers can then find and book the venue.', 'ஒரு வாரம் ஆப் உங்கள் பதிவேட்டுடன் பொருந்தியதும் தட்டுங்கள். பிறகு வாடிக்கையாளர்கள் அரங்கத்தைக் கண்டு முன்பதிவு செய்யலாம்.'),
        HelpLine('You can pause new bookings any time with the switch on the venue screen.', 'அரங்கத் திரையில் உள்ள சுவிட்சால் எப்போது வேண்டுமானாலும் புதிய முன்பதிவுகளை நிறுத்தலாம்.'),
        HelpLine('If the name, address, map pin or courts change after the check, Start sends the venue for a quick check again.', 'சரிபார்ப்புக்குப் பிறகு பெயர், முகவரி, வரைபடக் குறி அல்லது கோர்ட்டுகள் மாறினால், தொடங்கு மீண்டும் ஒரு விரைவான சரிபார்ப்புக்கு அனுப்பும்.'),
      ]),
    ],
  ),
  HelpTopic(
    id: 'members',
    title: HelpLine('Members brought over from the ledger', 'பதிவேட்டிலிருந்து வந்த உறுப்பினர்கள்'),
    summary: HelpLine(
      'Dues, missing phone numbers, reminders and undo.',
      'நிலுவைகள், இல்லாத போன் எண்கள், நினைவூட்டல்கள், திரும்பப் பெறுதல்.',
    ),
    sections: [
      HelpSection(HelpLine('At the desk', 'கவுண்டரில்'), [
        HelpLine('Owes ₹… shows what a member still owed in the ledger. Tap the member, then Collect, and pick cash or UPI. It counts in today’s income.', 'நிலுவை ₹… பதிவேட்டின்படி உறுப்பினர் இன்னும் செலுத்த வேண்டியதைக் காட்டும். உறுப்பினரைத் தட்டி வசூலி, பிறகு ரொக்கம் அல்லது UPI தேர்வு செய்யுங்கள். இது இன்றைய வருமானத்தில் சேரும்.'),
        HelpLine('No phone means the ledger had no number. They can still be checked in. When they come, tap Add phone.', 'போன் இல்லை என்றால் பதிவேட்டில் எண் இல்லை. அவர்களை இன்னும் உள்ளே பதிவு செய்யலாம். அவர்கள் வரும்போது போன் சேர் தட்டுங்கள்.'),
        HelpLine('Old payments from the ledger are never counted as income.', 'பதிவேட்டின் பழைய கட்டணங்கள் வருமானமாகக் கணக்கிடப்படாது.'),
      ]),
      HelpSection(HelpLine('For the owner', 'உரிமையாளருக்கு'), [
        HelpLine('Members hear nothing until you turn on Send reminders to members (Members, then the menu).', 'உறுப்பினர்களுக்கு நினைவூட்டல் அனுப்பு இயக்கும் வரை (உறுப்பினர்கள், பிறகு மெனு) உறுப்பினர்களுக்கு எதுவும் போகாது.'),
        HelpLine('Within 24 hours of confirming, you can undo the import from the same menu. Members someone already used stay.', 'உறுதிசெய்த 24 மணி நேரத்திற்குள் அதே மெனுவில் சேர்ப்பைத் திரும்பப் பெறலாம். யாராவது பயன்படுத்திய உறுப்பினர்கள் இருப்பார்கள்.'),
      ]),
    ],
  ),
  HelpTopic(
    id: 'problems',
    title: HelpLine('If something goes wrong', 'ஏதாவது தவறாகப் போனால்'),
    summary: HelpLine('What the common messages mean and what to do.', 'பொதுவான செய்திகளின் பொருளும் செய்ய வேண்டியதும்.'),
    sections: [
      HelpSection(HelpLine('Messages you may see', 'நீங்கள் காணக்கூடிய செய்திகள்'), [
        HelpLine('“This setup is for a different phone number”: the owner signed in with another number. Ask KoCourt to correct it.', '“இந்த அமைப்பு வேறு போன் எண்ணுக்கானது”: உரிமையாளர் வேறு எண்ணில் உள்நுழைந்துள்ளார். திருத்த KoCourt-இடம் கேளுங்கள்.'),
        HelpLine('“This venue is already on KoCourt”: someone has claimed it. Tell KoCourt.', '“இந்த அரங்கம் ஏற்கனவே KoCourt-இல் உள்ளது”: யாரோ கோரியுள்ளனர். KoCourt-இடம் சொல்லுங்கள்.'),
        HelpLine('“Someone else changed this setup”: the screen reloads with the latest. Make your change again.', '“வேறொருவர் இந்த அமைப்பை மாற்றியுள்ளார்”: திரை புதியதை ஏற்றும். உங்கள் மாற்றத்தை மீண்டும் செய்யுங்கள்.'),
        HelpLine('A step is not saving: check the internet and tap Save again. Every step is saved, so you can close the app and come back.', 'ஒரு படி சேமிக்கப்படவில்லை: இணையத்தைச் சரிபார்த்து மீண்டும் சேமி தட்டுங்கள். ஒவ்வொரு படியும் சேமிக்கப்படுவதால், ஆப்பை மூடி மீண்டும் வரலாம்.'),
      ]),
    ],
  ),
];

HelpTopic? helpTopic(String id) {
  for (final t in helpTopics) {
    if (t.id == id) return t;
  }
  return null;
}
