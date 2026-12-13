extends Node3D
## Program 6 / Phase 9 — STORY & ADVENTURE: «حساب المدينة» (The City Ledger).
##
## A three-chapter Egyptian-Arabic campaign that ties the existing
## systems together instead of replacing them:
##   Chapter 1 «شغل الحارة»      = the five named-giver jobs in
##     MissionSystem (unchanged, still standalone-completable/replayable).
##     The story layer only watches the chain finish, then opens Ch.2.
##   Chapter 2 «الخيط بيشد»      = الحاج محمود reveals the delivery
##     package hid an encrypted ledger chip; أبو فادي (gun shop
##     interior) -> الأسطى حسن (downtown garage interior) -> ambush ->
##     فندق الكورنيش (hotel interior) -> مقهى الشاطئ scenic beat.
##   Chapter 3 «الحساب الأخير»   = عم صابر warns the witness case is
##     المعلم برعي's network; harbor shipment ledger + wanted escape to
##     the police station interior, defend الحاجة أم سامي's house,
##     hotel-lobby reveal of برعي himself, promenade foot chase, arrest
##     epilogue. Unlocks: SMG (Ch.2), free hotel + half police fines +
##     armour (Ch.3), cash rewards per objective.
## Adventure layer: 5 hidden «ملف برعي» lore files inside enterable
## buildings (optional, +150 CR each, +1000 for the set) and the Phase 8
## interior secrets now persist + pay milestone bonuses (5/10).
##
## Cutscenes: letterbox + dialogue panel (advance [G]/Space/tap, skip
## [X]/button), own camera with slow push-in between authored shots,
## hero control locked, actors face the hero. No new textures/assets:
## actors are crime faction NPCs dressed like MissionSystem's, props are
## shared-material boxes, UI is 2D. Everything streams: actors/props
## exist only for the current objective, marker+beacon are 3 draw calls.
## Low tier drops cutscene bystanders; story geometry never casts
## shadows. Persistence: user://motorunner_story.json on every advance
## (chapter/objective/lore/unlocks/secrets snapshot), merged into the
## unified SaveSystem file via collect_save()/apply_save().
## Group "story_system" for InteriorManager/SaveSystem hooks.

const InteriorMgrScript := preload("res://Scripts/CityV2/InteriorManager.gd")
const SAVE_PATH := "user://motorunner_story.json"

# Authored places (all previously proven reachable; interiors Phase 8).
const POS_MAHMOUD := Vector3(568, 0, -192)     # Ch.1 delivery giver
const POS_SABIR := Vector3(568, 0, -228)       # Ch.1 escort giver
const POS_GUNSHOP := Vector3(566.8, 0.24, -170)
const POS_GARAGE := Vector3(-137.5, 0.24, -115)
const POS_POLICE := Vector3(-137.5, 0.24, -162)
const POS_HOUSE := Vector3(578, 0.24, 536.2)
const POS_HOTEL := Vector3(-468, 0.05, -914.2)
const POS_CAFE := Vector3(-434.6, 0.22, -921)
const POS_HARBOR := Vector3(847, 0, -331)      # harbor gang territory
const POS_HARBOR_CRATE := Vector3(847, 0, -325)
const BARAI_ROUTE := [Vector3(-440, 0.25, -908), Vector3(-398, 0.25, -904),
	Vector3(-356, 0.25, -908), Vector3(-318, 0.25, -914)]

const CHAPTER_TITLES := {
	1: "الفصل الأول: شغل الحارة",
	2: "الفصل الثاني: الخيط بيشد",
	3: "الفصل الثالث: الحساب الأخير",
}
const CHAPTER_TITLES_EN := {
	1: "Chapter One: Neighborhood Work",
	2: "Chapter Two: The Thread Tightens",
	3: "Chapter Three: The Final Account",
}
const OBJ_TITLES_EN := {
	"ch1_jobs": "Neighborhood Work",
	"ch2_talk": "Haj Mahmoud's Word",
	"ch2_gunshop": "Visiting Abu Fadi",
	"ch2_garage": "Downtown Run",
	"ch2_ambush": "Garage Ambush",
	"ch2_hotel": "Eyes on the Corniche",
	"ch2_cafe": "Coffee by the Sea",
	"ch3_talk": "Uncle Sabir's Warning",
	"ch3_harbor": "The Harbor Shipment",
	"ch3_escape": "Run the Ledger",
	"ch3_house": "Um Sami's House",
	"ch3_defend": "Defend the House",
	"ch3_finale": "Al-Moallem Barai",
	"ch3_chase": "Corniche Chase",
	"free_roam": "The City Breathes Easier",
}
const OBJ_TITLES := {
	"ch1_jobs": "شغل الحارة",
	"ch2_talk": "كلام الحاج محمود",
	"ch2_gunshop": "زيارة أبو فادي",
	"ch2_garage": "مشوار وسط المدينة",
	"ch2_ambush": "كمين الورشة",
	"ch2_hotel": "عين على الكورنيش",
	"ch2_cafe": "قهوة على البحر",
	"ch3_talk": "تحذير عم صابر",
	"ch3_harbor": "شحنة الميناء",
	"ch3_escape": "الهرب للدفتر",
	"ch3_house": "بيت الحاجة أم سامي",
	"ch3_defend": "دفاع عن البيت",
	"ch3_finale": "المعلم برعي",
	"ch3_chase": "مطاردة الكورنيش",
	"free_roam": "المدينة بقت أهدى",
}
# Objective order; chapter of each objective.
const OBJ_ORDER := ["ch1_jobs", "ch2_talk", "ch2_gunshop", "ch2_garage",
	"ch2_ambush", "ch2_hotel", "ch2_cafe", "ch3_talk", "ch3_harbor",
	"ch3_escape", "ch3_house", "ch3_defend", "ch3_finale", "ch3_chase",
	"free_roam"]
const OBJ_CHAPTER := {
	"ch1_jobs": 1, "ch2_talk": 2, "ch2_gunshop": 2, "ch2_garage": 2,
	"ch2_ambush": 2, "ch2_hotel": 2, "ch2_cafe": 2, "ch3_talk": 3,
	"ch3_harbor": 3, "ch3_escape": 3, "ch3_house": 3, "ch3_defend": 3,
	"ch3_finale": 3, "ch3_chase": 3, "free_roam": 3,
}
# Hidden lore files inside enterable buildings (optional adventure).
const LORE := {
	"gunshop": "ملف برعي 1/5: أبو فادي كان بيبيع لرجالة برعي ذخيرة «للصيد» كل خميس. الصيد ده كان بيصطاد ناس.",
	"garage": "ملف برعي 2/5: عربيات برعي بتتصلح هنا من غير فواتير، ولوحاتها بتتغير كل أسبوع.",
	"police": "ملف برعي 3/5: بلاغات ضد برعي بتختفي من اللوحة قبل ما توصل للمحضر. في حد بيقبض من جوه.",
	"hotel": "ملف برعي 4/5: جناح ٧٠٧ محجوز باسم مستعار طول السنة، والفاتورة بتتدفع كاش من شنطة سودا.",
	"house": "ملف برعي 5/5: أبو سامي كان بيخبي نسخة من الحسابات عند أمه. الحاجة أم سامي كانت عارفة كل حاجة وساكتة.",
}
const SECRET_LINES := {
	"gunshop": "أبو فادي سايب فلوس ورا الصناديق «لليوم الأسود». اليوم الأسود جه بدري.",
	"garage": "الأسطى حسن مخبي حصالة فوق الكاوتش القديم. الميكانيكية بيحوشوا بصمت.",
	"police": "فلوس في خزنة القسم من غير محضر. النقيب سامح هيحب يسمع عن دي.",
	"hospital": "تبرعات أهالي المرضى وصلت أخيراً للي يستحقها: إنت.",
	"house": "الحاجة أم سامي سايبة ظرف جنب السرير «للي يزورني». زيارتك جابت نتيجة.",
	"hotel": "شنطة الضيف اللي نسيها عند الزرع لسه مكانها. الكورنيش بيكافئ اللي يدور.",
	"cafe": "يوسف مخبي البقشيش ورا الكاونتر. قهوة البحر ببلاش النهاردة.",
	"restaurant": "الشيف محمود بيحوش من بقشيش السمك. البحر كريم.",
	"grocery": "الحاج علي ناسي فلوس في درج قديم. التموينات أمانة.",
	"boutique": "مدام سحر مخبية ظرف في فستان العرض. الموضة فيها أسرار.",
}

# Program 7 localization: English-primary, Arabic toggle.
var _loc_script: GDScript = null
var _loc_checked: bool = false
func _t(en: String, ar: String) -> String:
	if not _loc_checked:
		_loc_checked = true
		if ResourceLoader.exists("res://Scripts/Gameplay/Localization.gd"):
			_loc_script = load("res://Scripts/Gameplay/Localization.gd")
	if _loc_script != null:
		return str(_loc_script.call("t", en, ar))
	return en

func _is_en() -> bool:
	return _t("en", "ar") == "en"

# P8-1: English twins for ALL story dialogue/toasts/banners/lore.
# _say/_toast/_fail/_show_banner/_chapter_complete/cutscene render
# route through _tr(); Arabic originals stay for the language toggle.
const _LINE_EN := {
	"زياد": "Ziad", "الحاج محمود": "Haj Mahmoud", "أبو فادي": "Abu Fadi",
	"الأسطى حسن": "Master Hassan", "الأستاذ رامي": "Mr. Rami",
	"النقيب سامح": "Captain Samih", "الحاجة أم سامي": "Um Sami",
	"كريم الميكانيكي": "Karim the Mechanic", "عم صابر": "Uncle Sabir",
	"المعلم برعي": "Al-Moallem Barai", "الريّس عوض": "Captain Awad",
	"رجل العصابة": "Gang Man", "رجل برعي": "Barai's Man",
	"حارس الميناء": "Harbor Guard", "دفتر الشحنة": "Shipment Ledger",
	"ملف برعي": "Barai File",
	"الشريحة دي مش قطع غيار يا زياد. دي حسابات المعلم برعي كلها: إتاوات، شحنات، وأسماء ناس بتقبض.": "That chip isn't spare parts, Ziad. It's Al-Moallem Barai's whole ledger: protection money, shipments, and the names of everyone on his payroll.",
	"الحاج محمود كان عارف؟": "Did Haj Mahmoud know?",
	"الحاج كان بيحميها من غير ما يعرف. الشريحة مشفرة، والوحيد اللي يفكها الأسطى حسن في ورشة وسط المدينة.": "The Haj was protecting it without knowing. The chip is encrypted — the only man who can crack it is Master Hassan at the downtown workshop.",
	"وخد بالك: اللي خطف شنطة عم رضا واللي هاجموا عم صابر، كلهم رجالة برعي. انت بقيت على الرادار.": "And watch yourself: the thief who took Uncle Reda's bag and the men who attacked Uncle Sabir — all Barai's. You're on his radar now.",
	"فكيت الشريحة… يا نهار أبيض. برعي بيغسل فلوسه في فندق الكورنيش، وشحناته بتيجي من الميناء.": "I cracked the chip... unbelievable. Barai launders his money through the Corniche Hotel, and his shipments come through the harbor.",
	"والأسماء اللي بتقبض؟": "And the names on the payroll?",
	"في اسم من جوه القسم، بس مشفر لوحده. روح الفندق واسأل رامي عن جناح ٧٠٧، وشوف وشه هيعمل إيه.": "One name is from inside the precinct, encrypted separately. Go to the hotel, ask Rami about suite 707, and watch his face.",
	"استنى… العربية البنفسجية اللي برّه دي مش بتاعة زبون. اخرج وانت صاحي يا زياد.": "Wait... that purple car outside isn't a customer's. Walk out with your eyes open, Ziad.",
	"جناح ٧٠٧، الحجز باسم مين؟": "Suite 707 — whose name is the booking under?",
	"أنا… أنا معرفش حاجة عن الجناح ده! الحجز بييجي من الإدارة على طول.": "I... I don't know anything about that suite! Bookings come straight from management.",
	"وشك قال كل حاجة يا أستاذ رامي.": "Your face just said everything, Mr. Rami.",
	"اسمع، كريم الميكانيكي مستنيك عند مقهى الشاطئ. هو اللي قال لي أقول لك. ومتجيش هنا تاني… أرجوك.": "Listen, Karim the mechanic is waiting for you at the Seaside Café. He told me to tell you. And don't come back here... please.",
	"دفتر شحنة الميناء بإيدك وانت مطارد؟ انت يا مجنون يا أشجع واحد في المدينة.": "The harbor shipment ledger in your hand, with half the city chasing you? You're either mad or the bravest man in town.",
	"الدفتر فيه اسم اللي بيقبض من جوه القسم يا فندم.": "The ledger has the name of the man on the take inside the precinct, sir.",
	"عارف. وكنت مستني دليل يمسكه. من النهاردة انت تحت حمايتي، وبرعي تحت عيني.": "I know. I've been waiting for proof to nail him. From today you're under my protection — and Barai is under my eye.",
	"بس خلي بالك: برعي لما بيخسر شحنة، بيروح للي بتحبهم. روح اطمّن على الحاجة أم سامي.": "But be careful: when Barai loses a shipment, he goes after the people you love. Go check on Um Sami.",
	"زياد! كبرت يا ابني. اقعد، الأكل جاهز، ومتقولش شبعان، أنا عارفاك.": "Ziad! You've grown, my boy. Sit, food is ready, and don't tell me you're full — I know you.",
	"يا حاجة، سامي كان مخبي حسابات برعي عندك؟": "Um Sami, was Sami hiding Barai's accounts here?",
	"وكنت عارفة وساكتة عشان أحميه. بس برعي بعت لي تهديد امبارح… قال هييجي ياخد اللي ليه.": "I knew, and I stayed silent to protect him. But Barai sent me a threat yesterday... he said he'd come take what's his.",
	"محدش هيقرب من البيت ده وأنا موجود.": "Nobody touches this house while I'm here.",
	"زياد… الطرد اللي وصلته لأم كريم ماكانش قطع غيار بس. كان فيه شريحة حسابات مخفية في البطانة.": "Ziad... the crate you delivered to Um Karim wasn't only spare parts. There was an accounts chip hidden in the lining.",
	"شريحة إيه يا حاج؟ وانت عرفت منين؟": "What chip, Haj? And how do you know?",
	"سامح اعترف لي. هو بيشتغل عند المعلم برعي من غير ما يقول، والشريحة وقعت في إيده بالغلط.": "Samih confessed to me. He works for Al-Moallem Barai in secret, and the chip fell into his hands by mistake.",
	"برعي هو اللي ورا إتاوة أبو سامي، وشنطة عم رضا، واللي هاجموا عم صابر. كل الشغل اللي عملته كان بيقربك منه.": "Barai is behind Abu Sami's protection money, Uncle Reda's bag, and the attack on Uncle Sabir. Every job you did was bringing you closer to him.",
	"والشريحة فين دلوقتي؟": "Where is the chip now?",
	"أم كريم خبتها عند أبو فادي في محل الأسلحة. روح له، وهو هيقول لك تعمل إيه. وخلي بالك من نفسك يا ابني.": "Um Karim hid it with Abu Fadi at the gun shop. Go to him, he'll tell you what to do. And take care of yourself, son.",
	"بص على البحر يا زياد… الكورنيش ده أجمل حاجة في المدينة، وبرعي عايز يشتريه كله بالفلوس الوسخة.": "Look at the sea, Ziad... this Corniche is the most beautiful thing in the city, and Barai wants to buy it all with dirty money.",
	"رامي قال إنك مستنيني. عرفت منين إني جاي؟": "Rami said you were waiting for me. How did you know I was coming?",
	"أنا اللي بصلح عربيات الفندق، وبسمع كل حاجة. برعي هيستلم شحنة كبيرة في الميناء، ودفترها هو الدليل اللي يوقعه.": "I repair the hotel's cars, I hear everything. Barai has a big shipment coming into the harbor, and its ledger is the proof that brings him down.",
	"بس قبل ما تتحرك، عم صابر الشاهد عايزك. قال إن برعي بدأ يهدد اللي حواليك.": "But before you move, Uncle Sabir the witness needs you. He says Barai has started threatening the people around you.",
	"يبقى نخلص الحكاية دي من جذورها.": "Then we end this story at the roots.",
	"زياد، المحامي قال لي إن قضيتي بقت قضية برعي كلها. وهو مش هيسكت.": "Ziad, my lawyer says my case has become Barai's whole case. And he won't stay quiet.",
	"كريم قال الشحنة الجاية في الميناء، ودفترها دليل كامل.": "Karim says the next shipment is at the harbor, and its ledger is complete proof.",
	"الدفتر في قلب حي عصابة الميناء، وحراسه مش بيهزروا. لو خدته، الشرطة والعصابة هيجروا وراك في نفس الوقت.": "The ledger sits in the heart of the harbor gang's turf, and its guards don't joke around. Take it, and police and gang will chase you at once.",
	"سلّمه للنقيب سامح في مركز وسط المدينة بنفسك. هو الوحيد اللي أثق فيه هناك.": "Hand it to Captain Samih at the downtown precinct yourself. He's the only one I trust there.",
	"هجيبه. وبرعي هيعرف إن المدينة دي ليها أهل.": "I'll get it. And Barai will learn this city has people who protect it.",
	"زياد… الشاب اللي بوّظ لي شغل سنة في أسبوع. تعرف أنا دفعت كام عشان أعرف اسمك؟": "Ziad... the boy who ruined a year of my work in a week. Do you know what I paid just to learn your name?",
	"وفرت عليك. أنا جيت بنفسي.": "I saved you the trouble. I came myself.",
	"المدينة دي بتاعتي: الميناء، الفندق، وحتى القسم فيه اللي بيقبض مني. انت مجرد واد بيجري ورا وهم.": "This city is mine: the harbor, the hotel, even the precinct has my man on payroll. You're just a kid chasing an illusion.",
	"الدفتر والشريحة عند النقيب سامح دلوقتي. الوهم هو اللي انت عايش فيه يا برعي.": "The ledger and the chip are with Captain Samih now. The illusion is the one you're living in, Barai.",
	"يبقى مفيش كلام تاني… امسكوه!": "Then there's nothing left to say... Get him!",
	"المعلم برعي مقبوض عليه، والدفتر والشريحة قفلوا القضية. المدينة مدينة لك يا زياد.": "Al-Moallem Barai is under arrest, and the ledger and chip closed the case. This city owes you, Ziad.",
	"أنا كنت جاي الكورنيش آكل سمك، لقيت نفسي في فيلم أكشن. المرة الجاية نروح البحر من غير عصابات.": "I came to the Corniche for fish and ended up in an action movie. Next time, the sea — no gangs.",
	"الفندق والورشة والقسم بقوا بيتك: إقامة مجانية في الفندق، وغراماتك عندي بنص التمن.": "The hotel, the workshop and the precinct are your home now: free stays at the hotel, and your fines with me at half price.",
	"المدينة دي بيتنا كلنا. ولسه فيها أسرار وحكايات تستاهل تتعاش.": "This city is home to all of us. And it still holds secrets and stories worth living.",
	"كل الشغل خلص… بس الحكاية لسه بتبدأ. الحاج محمود عايزك": "All the jobs are done... but the story is just beginning. Haj Mahmoud needs you",
	"دول كانوا مستنيينك! الشريحة بقت معاك، روح الفندق واسأل عن جناح ٧٠٧.": "They were waiting for you! The chip is yours now — go to the hotel and ask about suite 707.",
	"ربنا يحميك يا ابني. برعي نفسه مستنيك في الفندق… روح واجهه وخلّصنا منه.": "God protect you, son. Barai himself is waiting at the hotel... go face him and finish this.",
	"سيبت الهدف في نصه": "You abandoned the objective",
	"سقطت أثناء الهدف": "You went down during the objective",
	"اتقبض عليك أثناء الهدف": "Arrested during the objective",
	"الدفتر وصل لرجالة برعي قبل ما يوصل للقسم": "The ledger reached Barai's men before the precinct",
	"اتقبض عليك والدفتر معاك": "Arrested with the ledger on you",
	"برعي هرب من الكورنيش واختفى": "Barai escaped the Corniche and vanished",
	"برعي هرب برّه الفندق! اخرج وراه بسرعة": "Barai fled the hotel! Get out after him, fast",
	"الدفتر ده تمنه رقبتك يا زياد!": "That ledger will cost you your neck, Ziad!",
	"خدت دفتر الشحنة! اهرب لمركز شرطة وسط المدينة": "Ledger taken! Escape to the downtown police station",
	"مين ده اللي داخل حيّنا؟ عينك على الصناديق يا واد!": "Who's this entering our turf? Eyes on the crates, boy!",
	"هو ده زياد! برعي قال ما يطلعش من هنا على رجليه!": "That's Ziad! Barai said he doesn't walk out of here!",
	"المهاجمين اختفوا… ارجع للمكان وهيظهروا تاني": "The attackers vanished... return to the spot and they'll show again",
	"كان نفسي يمشي على رجليه لعربية الشرطة… بس كده ينفع برضه.": "I wanted him walking to the police car... but this works too.",
	"المدينة دي بتاعتي! محدش هيمسكني!": "This city is mine! Nobody catches me!",
	"برعي تعب وسرعته قلّت — دي فرصتك!": "Barai is tiring and slowing — this is your chance!",
	"طرحت المعلم برعي أرضاً على الكورنيش!": "You took Al-Moallem Barai down on the Corniche!",
	"٥ أسرار مخفية!": "5 Hidden Secrets!", "مكافأة الاستكشاف +500 CR": "Exploration bonus +500 CR",
	"كل الأسرار العشرة!": "All 10 Secrets!",
	"انت تعرف المدينة أكتر من أهلها +1500 CR": "You know this city better than its own people +1500 CR",
	"+150 CR — الحقيقة بتتجمع حتة حتة": "+150 CR — the truth comes together piece by piece",
	"ملفات برعي كاملة!": "Barai Files Complete!",
	"الصورة اكتملت +1000 CR": "The picture is complete +1000 CR",
	"هدية أبو فادي": "A Gift from Abu Fadi",
	"الرشاش الخفيف بقى بتاعك [3] + ذخيرة": "The Compact SMG is yours [3] + ammo",
	"برعي بقى عارف اسمك. روح لعم صابر": "Barai knows your name now. Go to Uncle Sabir",
	"مفتاح المدينة": "Key to the City",
	"فندق مجاني + غرامات بنص التمن + درع كامل": "Free hotel + half-price fines + full armor",
	"برعي اتقبض عليه — المدينة بقت أهدى. كمّل استكشاف الأسرار والأهداف": "Barai is arrested — the city breathes easier. Keep exploring secrets and objectives",
	"ملف برعي 1/5: أبو فادي كان بيبيع لرجالة برعي ذخيرة «للصيد» كل خميس. الصيد ده كان بيصطاد ناس.": "Barai File 1/5: Abu Fadi sold Barai's men 'hunting' ammo every Thursday. That hunt was hunting people.",
	"ملف برعي 2/5: عربيات برعي بتتصلح هنا من غير فواتير، ولوحاتها بتتغير كل أسبوع.": "Barai File 2/5: Barai's cars are repaired here with no invoices, plates changed every week.",
	"ملف برعي 3/5: بلاغات ضد برعي بتختفي من اللوحة قبل ما توصل للمحضر. في حد بيقبض من جوه.": "Barai File 3/5: Reports against Barai vanish from the board before they become cases. Someone inside is on the take.",
	"ملف برعي 4/5: جناح ٧٠٧ محجوز باسم مستعار طول السنة، والفاتورة بتتدفع كاش من شنطة سودا.": "Barai File 4/5: Suite 707 is booked under an alias all year, paid in cash from a black bag.",
	"ملف برعي 5/5: أبو سامي كان بيخبي نسخة من الحسابات عند أمه. الحاجة أم سامي كانت عارفة كل حاجة وساكتة.": "Barai File 5/5: Abu Sami hid a copy of the accounts at his mother's. Um Sami knew everything and stayed silent.",
	"أبو فادي سايب فلوس ورا الصناديق «لليوم الأسود». اليوم الأسود جه بدري.": "Abu Fadi left money behind the crates 'for a rainy day'. The rainy day came early.",
	"الأسطى حسن مخبي حصالة فوق الكاوتش القديم. الميكانيكية بيحوشوا بصمت.": "Master Hassan hides a savings tin above the old tyres. Mechanics save in silence.",
	"فلوس في خزنة القسم من غير محضر. النقيب سامح هيحب يسمع عن دي.": "Money in the precinct safe with no case file. Captain Samih would love to hear about this.",
	"تبرعات أهالي المرضى وصلت أخيراً للي يستحقها: إنت.": "The patients' family donations finally reached who deserves them: you.",
	"الحاجة أم سامي سايبة ظرف جنب السرير «للي يزورني». زيارتك جابت نتيجة.": "Um Sami left an envelope by the bed 'for whoever visits me'. Your visit paid off.",
	"شنطة الضيف اللي نسيها عند الزرع لسه مكانها. الكورنيش بيكافئ اللي يدور.": "The guest's forgotten bag by the plants is still there. The Corniche rewards those who look.",
	"يوسف مخبي البقشيش ورا الكاونتر. قهوة البحر ببلاش النهاردة.": "Youssef hides the tips behind the counter. Seaside coffee is free today.",
	"الشيف محمود بيحوش من بقشيش السمك. البحر كريم.": "Chef Mahmoud saves from the fish tips. The sea is generous.",
	"الحاج علي ناسي فلوس في درج قديم. التموينات أمانة.": "Haj Ali forgot money in an old drawer. Groceries are a trust.",
	"مدام سحر مخبية ظرف في فستان العرض. الموضة فيها أسرار.": "Madame Sahar hid an envelope in the display dress. Fashion keeps secrets.",
}
func _tr(s: String) -> String:
	return _t(str(_LINE_EN.get(s, s)), s)

func chapter_title(ch: int) -> String:
	return _t(str(CHAPTER_TITLES_EN.get(ch, "")), str(CHAPTER_TITLES.get(ch, "")))

func objective_title(id: String) -> String:
	return _t(str(OBJ_TITLES_EN.get(id, id)), str(OBJ_TITLES.get(id, id)))

var chapter: int = 1
var objective: String = "ch1_jobs"
var stage: int = 0
var failed: bool = false
var fail_reason: String = ""
var timer: float = -1.0
var story_done: bool = false
var lore_found: Array = []
var unlocks: Dictionary = {}
var flags: Dictionary = {}
var save_path: String = SAVE_PATH # harness may redirect

var _d: Node3D = null        # GameplayDirector
var _missions: Node3D = null
var _actors: Dictionary = {} # role -> npc (cutscene / برعي)
var _attackers: Array = []
var _standing: Dictionary = {} # npc -> Vector3 pin (faces hero)
var _props: Array = []
var _mat_cache: Dictionary = {}
var _beacon: MeshInstance3D = null
var _beacon_mat: StandardMaterial3D = null
var _marker: Node3D = null
var _marker_label: Label3D = null
var _lore_prop: Node3D = null
var _lore_prop_id: String = ""
var _toast_queue: Array = []
var _toast_t: float = 0.0
var _tick_t: float = 0.0
var _time: float = 0.0
var _barai_route_i: int = 0
var _barai_t: float = 0.0
var _leave_t: float = 0.0
var _warned: Dictionary = {}
var _quality_level: int = 1
var _pending_chapter_banner: int = 0

# Cutscene state.
var _cs: Dictionary = {} # {lines, shots, idx, t, on_done_id}
var _cs_cam: Camera3D = null
var _cs_layer: CanvasLayer = null
var _cs_top: ColorRect = null
var _cs_bottom: ColorRect = null
var _cs_panel: PanelContainer = null
var _cs_speaker: Label = null
var _cs_text: Label = null
var _cs_skip_btn: Button = null
var _cs_last_advance_msec: int = 0

func setup(director: Node3D, missions: Node3D) -> void:
	_d = director
	_missions = missions
	add_to_group("story_system")
	_load_from_disk()
	_build_beacon()
	_build_marker()
	_build_cutscene_ui()
	var crime: Node = _d.get("crime")
	if crime != null:
		if crime.has_signal("player_knocked_out"):
			crime.player_knocked_out.connect(_on_player_down)
		if crime.has_signal("player_arrested"):
			crime.player_arrested.connect(_on_player_arrested)
	_refresh_marker()
	_d.call("_log", "story ready chapter=%d objective=%s lore=%d done=%s" % [
		chapter, objective, lore_found.size(), str(story_done)])

# ------------------------------------------------------------ persistence
func collect_save() -> Dictionary:
	return {
		"version": 1, "chapter": chapter, "objective": objective,
		"story_done": story_done, "lore_found": lore_found.duplicate(),
		"unlocks": unlocks.duplicate(), "flags": flags.duplicate(),
		"secrets_found": InteriorMgrScript.secrets_found_ids(),
	}

func apply_save(data: Dictionary) -> void:
	if data.is_empty():
		return
	_cancel_cutscene()
	_cleanup_actors()
	chapter = clampi(int(data.get("chapter", 1)), 1, 3)
	objective = str(data.get("objective", "ch1_jobs"))
	if not OBJ_TITLES.has(objective):
		objective = "ch1_jobs"
	story_done = bool(data.get("story_done", false))
	lore_found = (data.get("lore_found", []) as Array).duplicate()
	unlocks = (data.get("unlocks", {}) as Dictionary).duplicate()
	flags = (data.get("flags", {}) as Dictionary).duplicate()
	stage = 0
	failed = false
	timer = _objective_timer(objective)
	if data.has("secrets_found"):
		InteriorMgrScript.set_secrets_found(data.get("secrets_found", []))
	_refresh_marker()
	_enter_objective() # crate / برعي exist after a mid-objective load
	_d.call("_log", "story loaded chapter=%d objective=%s" % [chapter, objective])

func save_to_disk() -> void:
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(collect_save()))
		f.close()

func _load_from_disk() -> void:
	if not FileAccess.file_exists(save_path):
		return
	var f := FileAccess.open(save_path, FileAccess.READ)
	if f == null:
		return
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(data) == TYPE_DICTIONARY:
		apply_save(data)

## Full story reset (director run reset). Lore/secrets survive like the
## collectibles do; chapter/unlocks restart.
func reset_story() -> void:
	_cancel_cutscene()
	_cleanup_actors()
	chapter = 1
	objective = "ch1_jobs"
	stage = 0
	failed = false
	story_done = false
	unlocks.clear()
	flags.erase("ch2_reward")
	flags.erase("ch3_reward")
	timer = -1.0
	_refresh_marker()
	save_to_disk()
	_d.call("_log", "story reset to chapter 1")

func on_quit_to_menu() -> void:
	_cancel_cutscene()
	_cleanup_actors()
	stage = 0
	failed = false

func has_unlock(id: String) -> bool:
	return bool(unlocks.get(id, false))

## InteriorManager hook: story visits / earned unlocks make the counter
## service free (no hotel bill before the reveal, no fine when handing
## the ledger to النقيب سامح, free hotel + half fines after the finale
## is handled there via has_unlock).
func counter_service_free(id: String) -> bool:
	if id == "hotel" and (has_unlock("hotel_free")
			or objective in ["ch2_hotel", "ch3_finale"]):
		return true
	if id == "police" and objective == "ch3_escape":
		return true
	return false

# ------------------------------------------------------------ guidance
func _objective_timer(id: String) -> float:
	match id:
		"ch3_escape": return 240.0
		"ch3_chase": return 150.0
	return -1.0

func objective_target() -> Vector3:
	match objective:
		"ch2_talk": return POS_MAHMOUD
		"ch2_gunshop": return POS_GUNSHOP
		"ch2_garage", "ch2_ambush": return POS_GARAGE
		"ch2_hotel", "ch3_finale": return POS_HOTEL
		"ch2_cafe": return POS_CAFE
		"ch3_talk": return POS_SABIR
		"ch3_harbor": return POS_HARBOR_CRATE
		"ch3_escape": return POS_POLICE
		"ch3_house", "ch3_defend": return POS_HOUSE
		"ch3_chase":
			var b = _actors.get("barai")
			if is_instance_valid(b):
				return (b as Node3D).global_position
			return POS_HOTEL
	return Vector3.ZERO

func _dist_to(target: Vector3) -> int:
	var pp: Vector3 = _d.call("player_pos")
	return int(Vector2(pp.x - target.x, pp.z - target.z).length())

func objective_text() -> String:
	if failed:
		return _t("Objective failed: %s — press [G] to retry",
			"فشل الهدف: %s — اضغط [G] للمحاولة من جديد") % _tr(fail_reason)
	var dist := _dist_to(objective_target())
	var secs := int(ceil(maxf(timer, 0.0)))
	var inside := InteriorMgrScript.inside_id
	var en := _is_en()
	var txt := ""
	match objective:
		"ch2_talk":
			txt = ("Go to Haj Mahmoud — he needs to talk to you about something important (%d m)" % dist) if en else ("روح للحاج محمود، عايز يكلمك في حاجة مهمة (%dم)" % dist)
		"ch2_gunshop":
			txt = (("Enter the gun shop and talk to Abu Fadi at the counter [E] (%d m)" % dist) if inside != "gunshop" else "Talk to Abu Fadi at the counter [E]") if en else (("ادخل محل الأسلحة وكلّم أبو فادي عند الكاونتر [E] (%dم)" % dist) if inside != "gunshop" else "كلّم أبو فادي عند الكاونتر [E]")
		"ch2_garage":
			txt = (("Drive to Karim's downtown workshop and talk to Master Hassan (%d m)" % dist) if inside != "garage" else "Talk to Master Hassan at the counter [E]") if en else (("سوق لورشة كريم في وسط المدينة وكلّم الأسطى حسن (%dم)" % dist) if inside != "garage" else "كلّم الأسطى حسن عند الكاونتر [E]")
		"ch2_ambush":
			txt = ("Leave the workshop... someone is waiting outside" if inside == "garage" else ("Drop the purple gang's men (%d/%d)" % [_attackers_ko(), _attackers.size()])) if en else ("اخرج من الورشة… في حد مستنيك برّه" if inside == "garage" else ("أسقط رجالة العصابة البنفسجية (%d/%d)" % [_attackers_ko(), _attackers.size()]))
		"ch2_hotel":
			txt = (("Drive to the Corniche and enter the Grand Corniche Hotel (%d m)" % dist) if inside != "hotel" else "Talk to Mr. Rami at reception [E]") if en else (("سوق للكورنيش وادخل فندق الكورنيش الكبير (%dم)" % dist) if inside != "hotel" else "كلّم الأستاذ رامي عند الاستقبال [E]")
		"ch2_cafe":
			txt = ("Meet Karim at the Seaside Café on the Corniche (%d m)" % dist) if en else ("قابل كريم عند مقهى الشاطئ على الكورنيش (%dم)" % dist)
		"ch3_talk":
			txt = ("Uncle Sabir needs you urgently at his spot (%d m)" % dist) if en else ("عم صابر عايزك ضروري عند مكانه (%dم)" % dist)
		"ch3_harbor":
			txt = ("Go to the harbor gang's turf and take the shipment ledger from the crates (%d m)" % dist) if en else ("روح لحي عصابة الميناء وخد دفتر الشحنة من الصناديق (%dم)" % dist)
		"ch3_escape":
			txt = ("Escape with the ledger to the downtown police station and hand it to Captain Samih (%d m) — %d s" % [dist, secs]) if en else ("اهرب بالدفتر لمركز شرطة وسط المدينة وسلّمه للنقيب سامح (%dم) — %dث" % [dist, secs])
		"ch3_house":
			txt = (("Drive to the suburban apartment and check on Um Sami (%d m)" % dist) if inside != "house" else "Talk to Um Sami [E]") if en else (("سوق لشقة الضواحي واطمّن على الحاجة أم سامي (%dم)" % dist) if inside != "house" else "كلّم الحاجة أم سامي [E]")
		"ch3_defend":
			txt = ("Get outside... Barai's men have arrived" if inside == "house" else ("Protect Um Sami's house and drop the attackers (%d/%d)" % [_attackers_ko(), _attackers.size()])) if en else ("اخرج… رجالة برعي وصلوا" if inside == "house" else ("احمِ بيت الحاجة أم سامي وأسقط المهاجمين (%d/%d)" % [_attackers_ko(), _attackers.size()]))
		"ch3_finale":
			txt = (("Return to the Corniche Hotel and face whoever is waiting for you (%d m)" % dist) if inside != "hotel" else "Talk to Mr. Rami at reception [E]") if en else (("ارجع لفندق الكورنيش وواجه اللي مستنيك هناك (%dم)" % dist) if inside != "hotel" else "كلّم الأستاذ رامي عند الاستقبال [E]")
		"ch3_chase":
			txt = ("Get out after Barai, fast!" if inside == "hotel" else ("Chase Al-Moallem Barai and take him down before he escapes (%d m) — %d s" % [dist, secs])) if en else ("اخرج ورا برعي بسرعة!" if inside == "hotel" else ("الحق المعلم برعي واطرحه قبل ما يهرب (%dم) — %dث" % [dist, secs]))
		_:
			txt = ""
	if inside != "" and LORE.has(inside) and not lore_found.has(inside):
		txt += _t("  •  (Optional: a hidden file is here — look for it)",
			"  •  (اختياري: في ملف مخفي هنا، دور عليه)")
	return txt

## HUD banner payload for CoastalTestRoot. Hidden during Chapter 1
## (the next-mission banner owns guidance there) and after the finale.
func story_banner() -> Dictionary:
	if objective == "ch1_jobs" or objective == "free_roam" \
			or not _cs.is_empty():
		return {"show": false}
	return {
		"show": true,
		"title": ("%s — %s" % [chapter_title(chapter),
			objective_title(objective)]).to_upper(),
		"desc": objective_text(),
		"target": objective_target(),
		"distance": _dist_to(objective_target()),
		"timer": timer if objective in ["ch3_escape", "ch3_chase"]
			and not failed else -1.0,
	}

func story_map_markers() -> Array:
	var b := story_banner()
	if not bool(b.get("show", false)):
		return []
	return [{"pos": objective_target(),
		"label": _t("★ Story: ", "★ القصة: ") + objective_title(objective),
		"label_ar": "★ القصة: " + str(OBJ_TITLES[objective]),
		"color": Color(1.0, 0.82, 0.25)}]

func story_debug() -> Dictionary:
	return {"chapter": chapter, "objective": objective, "stage": stage,
		"failed": failed, "timer": timer, "lore": lore_found.size(),
		"secrets": InteriorMgrScript.secrets_found_ids().size(),
		"unlocks": unlocks.keys(), "done": story_done,
		"cutscene": not _cs.is_empty(),
		"attackers": _attackers.size(), "attackers_ko": _attackers_ko(),
		"text": objective_text()}

# ------------------------------------------------------------ interaction
func _near(pos: Vector3, radius: float) -> bool:
	var pp: Vector3 = _d.call("player_pos")
	return Vector2(pp.x - pos.x, pp.z - pos.z).length() < radius \
		and absf(pp.y - pos.y) < 3.0

func prompt_text() -> String:
	if not _cs.is_empty():
		return ""
	if failed:
		return _t("[G] Retry: %s", "[G] حاول تاني: %s") % objective_title(objective)
	if _lore_prop != null and is_instance_valid(_lore_prop) \
			and _near(_lore_prop.global_position, 2.8):
		return _t("[G] Take the hidden Barai file", "[G] خد ملف برعي المخفي")
	match objective:
		"ch2_talk":
			if _near(POS_MAHMOUD, 3.8) and bool(_d.call("on_foot")):
				return _t("[G] Talk to Haj Mahmoud — Story", "[G] كلّم الحاج محمود — القصة")
		"ch2_cafe":
			if _near(POS_CAFE + Vector3(0, 0, 6), 5.0) \
					and bool(_d.call("on_foot")):
				return _t("[G] Sit with Karim at the café — Story", "[G] اقعد مع كريم على القهوة — القصة")
		"ch3_talk":
			if _near(POS_SABIR, 3.8) and bool(_d.call("on_foot")):
				return _t("[G] Talk to Uncle Sabir — Story", "[G] كلّم عم صابر — القصة")
		"ch3_harbor":
			if _near(POS_HARBOR_CRATE, 3.2) and bool(_d.call("on_foot")):
				return _t("[G] Take the shipment ledger", "[G] خد دفتر الشحنة")
	return ""

func try_interact() -> bool:
	if not _cs.is_empty():
		advance_cutscene()
		return true
	if failed:
		retry_objective()
		return true
	if _lore_prop != null and is_instance_valid(_lore_prop) \
			and _near(_lore_prop.global_position, 2.8):
		_collect_lore(_lore_prop_id)
		return true
	match objective:
		"ch2_talk":
			if _near(POS_MAHMOUD, 3.8) and bool(_d.call("on_foot")):
				_cutscene_ch2_intro()
				return true
		"ch2_cafe":
			if _near(POS_CAFE + Vector3(0, 0, 6), 5.0) \
					and bool(_d.call("on_foot")):
				_cutscene_cafe()
				return true
		"ch3_talk":
			if _near(POS_SABIR, 3.8) and bool(_d.call("on_foot")):
				_cutscene_ch3_intro()
				return true
		"ch3_harbor":
			if _near(POS_HARBOR_CRATE, 3.2) and bool(_d.call("on_foot")):
				_take_ledger()
				return true
	return false

## [B] abandon: reset a started fight/escape to its checkpoint.
func abandon() -> bool:
	if failed:
		retry_objective()
		return true
	if objective in ["ch2_ambush", "ch3_defend", "ch3_escape", "ch3_chase"] \
			and stage > 0:
		_fail("سيبت الهدف في نصه")
		return true
	return false

func retry_objective() -> void:
	var cp := _checkpoint()
	_cleanup_actors()
	failed = false
	fail_reason = ""
	stage = 0
	_leave_t = 0.0
	_warned.clear()
	if objective == "ch3_escape":
		objective = "ch3_harbor" # ledger back on the crates
		chapter = 3
	timer = _objective_timer(objective)
	var crime: Node = _d.get("crime")
	if crime != null:
		crime.set("wanted_level", 0)
		crime.set("wanted_cooldown", 0.0)
		crime.set("is_jailed", false)
	_d.call("heal_player", 100.0)
	if cp != Vector3.ZERO:
		var hero: Node3D = _d.get("hero")
		if is_instance_valid(hero):
			hero.global_position = cp
			if "velocity" in hero:
				hero.set("velocity", Vector3.ZERO)
	_enter_objective()
	_refresh_marker()
	_toast(_t("Try again: %s", "حاول تاني: %s") % objective_title(objective))
	_d.call("_log", "story retry %s at %s" % [objective, str(cp)])

func _checkpoint() -> Vector3:
	match objective:
		"ch2_ambush": return POS_GARAGE + Vector3(6, 0.3, 0)
		"ch3_harbor", "ch3_escape": return POS_HARBOR + Vector3(-34, 0.3, 6)
		"ch3_defend": return POS_HOUSE + Vector3(0, 0.3, -7)
		"ch3_chase": return POS_HOTEL + Vector3(0, 0.3, 7)
	return Vector3.ZERO

func _fail(reason_ar: String) -> void:
	if failed or objective in ["ch1_jobs", "free_roam"]:
		return
	failed = true
	fail_reason = reason_ar
	_show_banner(_t("Objective Failed", "فشل الهدف"), _t("%s — press [G] to retry", "%s — اضغط [G] للمحاولة من جديد") % _tr(reason_ar),
		"mission_fail")
	_d.call("snd_stinger", "mission_fail")
	_d.call("_log", "story fail %s: %s" % [objective, reason_ar])
	save_to_disk()

func _on_player_down() -> void:
	if objective in ["ch2_ambush", "ch3_defend", "ch3_harbor",
			"ch3_escape", "ch3_chase"]:
		_fail("سقطت أثناء الهدف")

func _on_player_arrested(_fine: int) -> void:
	if objective in ["ch2_ambush", "ch3_defend", "ch3_harbor",
			"ch3_escape", "ch3_chase"]:
		_fail("اتقبض عليك أثناء الهدف")

# ------------------------------------------------------------ progression
func _set_objective(id: String) -> void:
	_cleanup_actors()
	objective = id
	chapter = int(OBJ_CHAPTER[id])
	stage = 0
	failed = false
	fail_reason = ""
	_leave_t = 0.0
	_warned.clear()
	timer = _objective_timer(id)
	_enter_objective()
	_refresh_marker()
	save_to_disk()
	_d.call("_log", "story objective -> %s (chapter %d)" % [id, chapter])

func _next_objective() -> String:
	var i := OBJ_ORDER.find(objective)
	return str(OBJ_ORDER[i + 1]) if i >= 0 and i + 1 < OBJ_ORDER.size() \
		else "free_roam"

func _complete_objective(reward: int, toast_ar: String = "") -> void:
	if reward > 0:
		_d.call("add_cash", reward)
	if toast_ar != "":
		_toast(toast_ar)
	_d.call("snd_stinger", "mission_complete")
	_set_objective(_next_objective())

func _enter_objective() -> void:
	# Objective props/actors that exist from the start (streamed by
	# objective, freed on advance — nothing resident at spawn).
	match objective:
		"ch3_harbor":
			_make_prop(POS_HARBOR_CRATE, "ledger")
		"ch3_chase":
			_spawn_barai_outside()

func _chapter_complete(ch: int, sub_ar: String) -> void:
	_show_banner(_t("%s Complete", "اكتمل %s") % chapter_title(ch), _tr(sub_ar),
		"mission_complete", 5.0)
	_d.call("snd_stinger", "mission_complete")
	_d.call("_log", "story chapter %d complete" % ch)

func _show_banner(title: String, sub: String, kind: String,
		hold: float = 3.6) -> void:
	title = _tr(title) # P8-1
	sub = _tr(sub)
	var banners := get_tree().get_first_node_in_group("promo_banners")
	if banners != null and banners.has_method("show_banner"):
		banners.call("show_banner", title, sub, kind, hold)
	else:
		_d.call("feedback", title + " — " + sub)

func _say(speaker_ar: String, line_ar: String) -> void:
	_toast_queue.append(_t("%s: \"%s\"", "%s: «%s»") % [_tr(speaker_ar), _tr(line_ar)]) # P8-1
	_d.call("_log", "story dialogue %s: %s" % [speaker_ar, line_ar])

func _toast(msg_ar: String) -> void:
	_toast_queue.append(_tr(msg_ar)) # P8-1

func _update_toasts(delta: float) -> void:
	_toast_t -= delta
	if _toast_t <= 0.0 and not _toast_queue.is_empty():
		_d.call("feedback", str(_toast_queue.pop_front()))
		_toast_t = 3.8

# ------------------------------------------------------------ interior hooks
## Called by InteriorManager.use_counter after the service action.
func on_counter_used(id: String) -> void:
	if not _cs.is_empty() or failed:
		return
	match objective:
		"ch2_gunshop":
			if id == "gunshop":
				_cutscene_counter("gunshop", "أبو فادي", [
					["أبو فادي", "الشريحة دي مش قطع غيار يا زياد. دي حسابات المعلم برعي كلها: إتاوات، شحنات، وأسماء ناس بتقبض."],
					["زياد", "الحاج محمود كان عارف؟"],
					["أبو فادي", "الحاج كان بيحميها من غير ما يعرف. الشريحة مشفرة، والوحيد اللي يفكها الأسطى حسن في ورشة وسط المدينة."],
					["أبو فادي", "وخد بالك: اللي خطف شنطة عم رضا واللي هاجموا عم صابر، كلهم رجالة برعي. انت بقيت على الرادار."],
				], "ch2_garage", 300)
		"ch2_garage":
			if id == "garage":
				_cutscene_counter("garage", "الأسطى حسن", [
					["الأسطى حسن", "فكيت الشريحة… يا نهار أبيض. برعي بيغسل فلوسه في فندق الكورنيش، وشحناته بتيجي من الميناء."],
					["زياد", "والأسماء اللي بتقبض؟"],
					["الأسطى حسن", "في اسم من جوه القسم، بس مشفر لوحده. روح الفندق واسأل رامي عن جناح ٧٠٧، وشوف وشه هيعمل إيه."],
					["الأسطى حسن", "استنى… العربية البنفسجية اللي برّه دي مش بتاعة زبون. اخرج وانت صاحي يا زياد."],
				], "ch2_ambush", 0)
		"ch2_hotel":
			if id == "hotel":
				_cutscene_counter("hotel", "الأستاذ رامي", [
					["زياد", "جناح ٧٠٧، الحجز باسم مين؟"],
					["الأستاذ رامي", "أنا… أنا معرفش حاجة عن الجناح ده! الحجز بييجي من الإدارة على طول."],
					["زياد", "وشك قال كل حاجة يا أستاذ رامي."],
					["الأستاذ رامي", "اسمع، كريم الميكانيكي مستنيك عند مقهى الشاطئ. هو اللي قال لي أقول لك. ومتجيش هنا تاني… أرجوك."],
				], "ch2_cafe", 500)
		"ch3_escape":
			if id == "police":
				var crime: Node = _d.get("crime")
				if crime != null:
					crime.set("wanted_level", 0)
					crime.set("wanted_cooldown", 0.0)
					if crime.has_signal("wanted_changed"):
						crime.wanted_changed.emit(0, "Story ledger handed in")
				_cutscene_counter("police", "النقيب سامح", [
					["النقيب سامح", "دفتر شحنة الميناء بإيدك وانت مطارد؟ انت يا مجنون يا أشجع واحد في المدينة."],
					["زياد", "الدفتر فيه اسم اللي بيقبض من جوه القسم يا فندم."],
					["النقيب سامح", "عارف. وكنت مستني دليل يمسكه. من النهاردة انت تحت حمايتي، وبرعي تحت عيني."],
					["النقيب سامح", "بس خلي بالك: برعي لما بيخسر شحنة، بيروح للي بتحبهم. روح اطمّن على الحاجة أم سامي."],
				], "ch3_house", 1500)
		"ch3_house":
			if id == "house":
				_cutscene_counter("house", "الحاجة أم سامي", [
					["الحاجة أم سامي", "زياد! كبرت يا ابني. اقعد، الأكل جاهز، ومتقولش شبعان، أنا عارفاك."],
					["زياد", "يا حاجة، سامي كان مخبي حسابات برعي عندك؟"],
					["الحاجة أم سامي", "وكنت عارفة وساكتة عشان أحميه. بس برعي بعت لي تهديد امبارح… قال هييجي ياخد اللي ليه."],
					["زياد", "محدش هيقرب من البيت ده وأنا موجود."],
				], "ch3_defend", 0)
		"ch3_finale":
			if id == "hotel":
				_cutscene_finale()

## Called by InteriorManager.collect_secret.
func on_secret_collected(id: String) -> void:
	if SECRET_LINES.has(id):
		_toast(str(SECRET_LINES[id]))
	var n := InteriorMgrScript.secrets_found_ids().size()
	if n >= 5 and not bool(flags.get("secrets_5", false)):
		flags["secrets_5"] = true
		_d.call("add_cash", 500)
		_show_banner("٥ أسرار مخفية!", "مكافأة الاستكشاف +500 CR", "milestone")
	if n >= 10 and not bool(flags.get("secrets_10", false)):
		flags["secrets_10"] = true
		_d.call("add_cash", 1500)
		_show_banner("كل الأسرار العشرة!", "انت تعرف المدينة أكتر من أهلها +1500 CR",
			"milestone", 5.0)
	save_to_disk()

func _collect_lore(id: String) -> void:
	if id == "" or lore_found.has(id):
		return
	lore_found.append(id)
	_d.call("add_cash", 150)
	_d.call("snd_pickup")
	_toast(str(LORE.get(id, "ملف برعي")))
	_show_banner(_t("Barai File %d/5", "ملف برعي %d/5") % lore_found.size(),
		"+150 CR — الحقيقة بتتجمع حتة حتة", "reward")
	if lore_found.size() >= LORE.size() and not bool(flags.get("lore_all", false)):
		flags["lore_all"] = true
		_d.call("add_cash", 1000)
		_show_banner("ملفات برعي كاملة!", "الصورة اكتملت +1000 CR", "milestone", 5.0)
	if _lore_prop != null and is_instance_valid(_lore_prop):
		_lore_prop.queue_free()
	_lore_prop = null
	_lore_prop_id = ""
	save_to_disk()

## Lore prop exists only while the hero is inside its building.
func _update_lore_prop() -> void:
	var inside := InteriorMgrScript.inside_id
	var want := inside if LORE.has(inside) and not lore_found.has(inside) \
		else ""
	if want == _lore_prop_id and (want == "" or is_instance_valid(_lore_prop)):
		if _lore_prop != null and is_instance_valid(_lore_prop):
			_lore_prop.rotation.y += 0.02
		return
	if _lore_prop != null and is_instance_valid(_lore_prop):
		_lore_prop.queue_free()
	_lore_prop = null
	_lore_prop_id = want
	if want == "":
		return
	var mgr := InteriorMgrScript.instance
	if mgr == null:
		return
	var e: Node3D = mgr.call("get_enterable", want)
	if e == null or not bool(e.get("built")):
		_lore_prop_id = ""
		return
	var secret_pos: Vector3 = e.call("secret_world_pos")
	var entry_pos: Vector3 = e.call("entry_spawn_world")
	var pos := secret_pos.lerp(entry_pos, 0.35) + Vector3(0, 0.55, 0)
	_lore_prop = _make_prop(pos, "lore", false)
	_d.call("_log", "story lore prop %s at %s" % [want, str(pos)])

# ------------------------------------------------------------ actors/props
func _shared_mat(c: Color, emission: float = 0.0) -> StandardMaterial3D:
	var key := "%s|%.2f" % [c.to_html(), emission]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.8
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emission
	_mat_cache[key] = m
	return m

# P8-5: same fix as MissionSystem — thin vest panels + straps +
# reflective stripe and a domed cap replace the buried solid box
# whose sides poked out as slabs; LOD-matched visibility ranges so
# dress never floats after the body hides.
func _dress_part(node: Node3D, mesh: Mesh, mat: Material, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 90.0
	node.add_child(mi)
	return mi

func _dress_actor(npc, vest: Color, name_ar: String) -> void:
	var node := npc as Node3D
	var vm := _shared_mat(vest)
	var stripe := _shared_mat(Color(0.92, 0.94, 0.96))
	for sz in [-1.0, 1.0]:
		var panel := BoxMesh.new()
		panel.size = Vector3(0.40, 0.54, 0.035)
		_dress_part(node, panel, vm, Vector3(0, 1.10, sz * 0.185))
		var band := BoxMesh.new()
		band.size = Vector3(0.41, 0.07, 0.040)
		_dress_part(node, band, stripe, Vector3(0, 1.02, sz * 0.187))
	for sx in [-0.13, 0.13]:
		var strap := BoxMesh.new()
		strap.size = Vector3(0.09, 0.035, 0.40)
		_dress_part(node, strap, vm, Vector3(sx, 1.39, 0))
	var dome := SphereMesh.new()
	dome.radius = 0.150
	dome.height = 0.20
	dome.radial_segments = 14
	dome.rings = 7
	var cap_mi := _dress_part(node, dome, _shared_mat(vest.darkened(0.25)), Vector3(0, 1.71, 0))
	cap_mi.scale = Vector3(1.0, 0.78, 1.05)
	var brim := CylinderMesh.new()
	brim.top_radius = 0.13
	brim.bottom_radius = 0.13
	brim.height = 0.018
	brim.radial_segments = 14
	var brim_mi := _dress_part(node, brim, _shared_mat(vest.darkened(0.25)), Vector3(0, 1.68, -0.15))
	brim_mi.scale = Vector3(1.15, 1.0, 1.5)
	if name_ar != "":
		var label := Label3D.new()
		label.text = _tr(name_ar) # P8-1
		label.visibility_range_end = 90.0
		label.position = Vector3(0, 2.32, 0)
		label.font_size = 52
		label.pixel_size = 0.0058
		label.modulate = Color(1.0, 0.85, 0.35)
		label.outline_size = 10
		label.outline_modulate = Color(0, 0, 0, 0.85)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		node.add_child(label)

func _spawn_actor(faction: int, pos: Vector3, vest: Color, name_ar: String,
		standing: bool = true):
	var crime: Node = _d.get("crime")
	var npc = crime.call("_spawn_faction_npc", faction, 0, pos)
	npc.set("home_pos", pos)
	npc.set("patrol_target", pos)
	if standing:
		npc.set("speed", 0.0)
		_standing[npc] = pos
	_dress_actor(npc, vest, name_ar)
	return npc

func _free_actor(npc) -> void:
	if npc == null or not is_instance_valid(npc):
		return
	_standing.erase(npc)
	var crime: Node = _d.get("crime")
	if crime != null:
		(crime.get("_npcs") as Array).erase(npc)
	(npc as Node3D).queue_free()

func _cleanup_actors() -> void:
	for role in _actors.keys():
		_free_actor(_actors[role])
	_actors.clear()
	for a in _attackers:
		_free_actor(a)
	_attackers.clear()
	for p in _props:
		if is_instance_valid(p):
			(p as Node3D).queue_free()
	_props.clear()
	_standing.clear()

func _attackers_ko() -> int:
	var n := 0
	for a in _attackers:
		if is_instance_valid(a) and int(a.get("ai_state")) == 3:
			n += 1
	return n

func _spawn_attackers(faction: int, centre: Vector3, count: int,
		vest: Color, name_ar: String) -> void:
	for i in range(count):
		var ang := TAU * float(i) / float(count) + 0.6
		var pos := centre + Vector3(cos(ang) * 9.0, 0.25, sin(ang) * 9.0)
		var npc = _spawn_actor(faction, pos, vest, name_ar, false)
		npc.set("ai_state", 2) # ATTACK: hunt the hero as a group
		npc.set("speed", 4.2)
		_attackers.append(npc)
	_d.call("_log", "story attackers x%d faction=%d at %s" % [
		count, faction, str(centre)])

func _make_prop(pos: Vector3, kind: String, tracked: bool = true) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.52, 0.38, 0.22) if kind == "ledger" \
		else Vector3(0.44, 0.08, 0.32)
	mi.mesh = bm
	mi.material_override = _shared_mat(
		Color(0.16, 0.12, 0.10) if kind == "ledger"
		else Color(0.95, 0.78, 0.30), 0.55)
	mi.position.y = 0.35 if kind == "ledger" else 0.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	var label := Label3D.new()
	label.text = _t("Shipment Ledger", "دفتر الشحنة") if kind == "ledger" else _t("Barai File", "ملف برعي")
	label.position = Vector3(0, 1.05 if kind == "ledger" else 0.55, 0)
	label.font_size = 48
	label.pixel_size = 0.0058
	label.modulate = Color(1.0, 0.85, 0.35)
	label.outline_size = 10
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	root.add_child(label)
	add_child(root)
	if tracked:
		_props.append(root)
	return root

func _build_beacon() -> void:
	_beacon = MeshInstance3D.new()
	_beacon.name = "StoryBeacon"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.55
	cyl.bottom_radius = 1.55
	cyl.height = 44.0
	cyl.radial_segments = 18
	_beacon_mat = StandardMaterial3D.new()
	_beacon_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beacon_mat.albedo_color = Color(1.0, 0.82, 0.25, 0.22)
	_beacon_mat.emission_enabled = true
	_beacon_mat.emission = Color(1.0, 0.82, 0.25)
	_beacon_mat.emission_energy_multiplier = 2.2
	cyl.material = _beacon_mat
	_beacon.mesh = cyl
	_beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beacon.visible = false
	add_child(_beacon)

func _build_marker() -> void:
	_marker = Node3D.new()
	_marker.name = "StoryMarker"
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.45
	tm.outer_radius = 1.65
	tm.rings = 32
	tm.ring_segments = 6
	ring.mesh = tm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.82, 0.25, 0.9)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.82, 0.25)
	mat.emission_energy_multiplier = 1.8
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = mat
	ring.position.y = 0.12
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.add_child(ring)
	_marker_label = Label3D.new()
	_marker_label.position = Vector3(0, 3.1, 0)
	_marker_label.font_size = 64
	_marker_label.pixel_size = 0.0072
	_marker_label.modulate = Color(1.0, 0.82, 0.25)
	_marker_label.outline_size = 12
	_marker_label.outline_modulate = Color(0, 0, 0, 0.85)
	_marker_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_marker.add_child(_marker_label)
	_marker.visible = false
	add_child(_marker)

func _refresh_marker() -> void:
	if _marker == null:
		return
	var talk := {"ch2_talk": [POS_MAHMOUD, _t("★ Story: Haj Mahmoud", "★ القصة: الحاج محمود")],
		"ch3_talk": [POS_SABIR, _t("★ Story: Uncle Sabir", "★ القصة: عم صابر")],
		"ch2_cafe": [POS_CAFE + Vector3(0, 0, 6), _t("★ Story: Karim", "★ القصة: كريم")]}
	if talk.has(objective) and not failed:
		_marker.position = talk[objective][0]
		_marker_label.text = str(talk[objective][1])
		_marker.visible = true
	else:
		_marker.visible = false

# ------------------------------------------------------------ cutscenes
func _build_cutscene_ui() -> void:
	_cs_cam = Camera3D.new()
	_cs_cam.name = "StoryCutsceneCamera"
	_cs_cam.fov = 55.0
	_cs_cam.near = 0.05
	_cs_cam.far = 1400.0
	add_child(_cs_cam)
	_cs_layer = CanvasLayer.new()
	_cs_layer.name = "StoryCutsceneLayer"
	_cs_layer.layer = 40
	add_child(_cs_layer)
	_cs_top = ColorRect.new()
	_cs_top.color = Color(0, 0, 0, 0.92)
	_cs_top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_cs_top.custom_minimum_size = Vector2(0, 64)
	_cs_top.offset_bottom = 64
	_cs_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cs_top.visible = false
	_cs_layer.add_child(_cs_top)
	_cs_bottom = ColorRect.new()
	_cs_bottom.color = Color(0, 0, 0, 0.92)
	_cs_bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_cs_bottom.offset_top = -64
	_cs_bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cs_bottom.visible = false
	_cs_layer.add_child(_cs_bottom)
	_cs_panel = PanelContainer.new()
	_cs_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_cs_panel.position = Vector2(-390, -215)
	_cs_panel.custom_minimum_size = Vector2(780, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.05, 0.09, 0.94)
	sb.border_color = Color(1.0, 0.82, 0.25)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(18)
	_cs_panel.add_theme_stylebox_override("panel", sb)
	_cs_panel.visible = false
	_cs_panel.gui_input.connect(_on_cs_panel_input)
	_cs_layer.add_child(_cs_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	_cs_panel.add_child(vbox)
	_cs_speaker = Label.new()
	_cs_speaker.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_cs_speaker.add_theme_font_size_override("font_size", 20)
	_cs_speaker.add_theme_color_override("font_color", Color(1.0, 0.82, 0.25))
	vbox.add_child(_cs_speaker)
	_cs_text = Label.new()
	_cs_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_cs_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_cs_text.add_theme_font_size_override("font_size", 22)
	_cs_text.add_theme_color_override("font_color", Color(0.96, 0.97, 1.0))
	vbox.add_child(_cs_text)
	var hint := Label.new()
	hint.text = _t("[G] / Space: Next   •   [X]: Skip scene", "[G] / مسافة: التالي   •   [X]: تخطي المشهد")
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint.add_theme_font_size_override("font_size", 14)
	hint.add_theme_color_override("font_color", Color(0.70, 0.78, 0.88))
	vbox.add_child(hint)
	_cs_skip_btn = Button.new()
	_cs_skip_btn.text = _t("Skip [X]", "تخطي [X]")
	_cs_skip_btn.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_cs_skip_btn.position = Vector2(224, 76) # clear of minimap + weapon disc
	_cs_skip_btn.custom_minimum_size = Vector2(110, 44)
	_cs_skip_btn.visible = false
	_cs_skip_btn.pressed.connect(skip_cutscene)
	_cs_layer.add_child(_cs_skip_btn)

func _on_cs_panel_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		advance_cutscene()

## lines: [[speaker, text], ...]; shots: [[cam_pos, look_pos], ...]
## (shot i frames line i, clamped). on_done_id is dispatched in
## _cutscene_done so saves/harness never hold callables.
func play_cutscene(lines: Array, shots: Array, on_done_id: String) -> void:
	if lines.is_empty():
		_cutscene_done(on_done_id)
		return
	_cs = {"lines": lines, "shots": shots, "idx": 0, "t": 0.0,
		"on_done": on_done_id}
	var hero: Node3D = _d.get("hero")
	if is_instance_valid(hero) and "control_enabled" in hero:
		hero.set("control_enabled", false)
	_cs_top.visible = true
	_cs_bottom.visible = true
	_cs_panel.visible = true
	_cs_skip_btn.visible = true
	_cs_cam.current = true
	_show_cs_line()
	_d.call("_log", "story cutscene start %s lines=%d" % [on_done_id, lines.size()])

func _show_cs_line() -> void:
	var idx := int(_cs["idx"])
	var line: Array = _cs["lines"][idx]
	_cs_speaker.text = _tr(str(line[0])) # P8-1 cutscene dialogue
	_cs_text.text = _t("\"%s\"", "«%s»") % _tr(str(line[1]))
	_cs_speaker.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if _is_en() else HORIZONTAL_ALIGNMENT_RIGHT
	_cs_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if _is_en() else HORIZONTAL_ALIGNMENT_RIGHT
	_cs["t"] = 0.0
	_d.call("_log", "story cutscene %s: %s" % [str(line[0]), str(line[1])])

func advance_cutscene() -> void:
	if _cs.is_empty():
		return
	var now := Time.get_ticks_msec()
	if now - _cs_last_advance_msec < 250:
		return # G reaches us via director + own input; count once
	_cs_last_advance_msec = now
	_cs["idx"] = int(_cs["idx"]) + 1
	if int(_cs["idx"]) >= (_cs["lines"] as Array).size():
		_end_cutscene()
	else:
		_show_cs_line()

func skip_cutscene() -> void:
	if not _cs.is_empty():
		_d.call("_log", "story cutscene skipped %s" % str(_cs["on_done"]))
		_end_cutscene()

func _end_cutscene() -> void:
	var done_id := str(_cs.get("on_done", ""))
	_cancel_cutscene()
	_cutscene_done(done_id)

func _cancel_cutscene() -> void:
	_cs = {}
	if _cs_top:
		_cs_top.visible = false
		_cs_bottom.visible = false
		_cs_panel.visible = false
		_cs_skip_btn.visible = false
	var hero: Node3D = _d.get("hero") if _d else null
	if is_instance_valid(hero):
		if "control_enabled" in hero:
			hero.set("control_enabled", true)
		var cam = hero.get("camera")
		if cam != null and is_instance_valid(cam):
			(cam as Camera3D).current = true

func _update_cutscene(delta: float) -> void:
	if _cs.is_empty():
		return
	_cs["t"] = float(_cs["t"]) + delta
	var hero: Node3D = _d.get("hero")
	if is_instance_valid(hero) and "velocity" in hero:
		hero.set("velocity", Vector3.ZERO)
	var shots: Array = _cs["shots"]
	if not shots.is_empty():
		var idx := mini(int(_cs["idx"]), shots.size() - 1)
		var shot: Array = shots[idx]
		var cam_pos: Vector3 = shot[0]
		var look: Vector3 = shot[1]
		# Slow push-in over the line; smooth between shots.
		var push := clampf(float(_cs["t"]) / 5.0, 0.0, 1.0) * 0.10
		var target_pos := cam_pos.lerp(look, push)
		if _cs_cam.global_position == Vector3.ZERO \
				or _cs_cam.global_position.distance_to(target_pos) > 60.0:
			_cs_cam.global_position = target_pos
		else:
			_cs_cam.global_position = _cs_cam.global_position.lerp(
				target_pos, clampf(delta * 2.2, 0.0, 1.0))
		if _cs_cam.global_position.distance_squared_to(look) > 0.01:
			_cs_cam.look_at(look, Vector3.UP)
	if float(_cs["t"]) > 6.5:
		advance_cutscene()

func _unhandled_input(event: InputEvent) -> void:
	if _cs.is_empty():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_SPACE, KEY_E]:
			advance_cutscene()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_X:
			skip_cutscene()
			get_viewport().set_input_as_handled()

## Two-shot framing for a conversation at `focus` (NPC) with the hero.
func _two_shots(focus: Vector3) -> Array:
	var pp: Vector3 = _d.call("player_pos")
	var mid := (focus + pp) * 0.5 + Vector3(0, 1.25, 0)
	var axis := pp - focus
	axis.y = 0.0
	if axis.length() < 0.5:
		axis = Vector3(0, 0, 1)
	axis = axis.normalized()
	var side := Vector3(-axis.z, 0, axis.x)
	return [
		[mid + side * 3.4 + axis * 1.2 + Vector3(0, 0.9, 0), mid],
		[focus + axis * 2.4 + side * 1.1 + Vector3(0, 1.65, 0),
			focus + Vector3(0, 1.35, 0)],
		[pp + axis * -2.2 + side * -1.0 + Vector3(0, 1.65, 0),
			pp + Vector3(0, 1.35, 0)],
		[mid - side * 3.2 + Vector3(0, 1.1, 0), mid],
	]

## Interior counter conversation: camera stays inside the room cell,
## framed from the entry side toward counter NPC + hero.
func _cutscene_counter(building_id: String, npc_name: String, lines: Array,
		next_objective: String, reward: int) -> void:
	var mgr := InteriorMgrScript.instance
	var shots: Array = []
	if mgr != null:
		var e: Node3D = mgr.call("get_enterable", building_id)
		if e != null and bool(e.get("built")):
			var counter: Vector3 = e.call("counter_world_pos")
			var npc_pos: Vector3 = e.call("npc_world_pos")
			var entry: Vector3 = e.call("entry_spawn_world")
			var pp: Vector3 = _d.call("player_pos")
			var mid := (npc_pos + pp) * 0.5 + Vector3(0, 1.2, 0)
			var to_entry := entry - counter
			to_entry.y = 0.0
			to_entry = to_entry.normalized() if to_entry.length() > 0.5 \
				else Vector3(0, 0, 1)
			var side := Vector3(-to_entry.z, 0, to_entry.x)
			shots = [
				[mid + to_entry * 2.6 + side * 1.5 + Vector3(0, 0.8, 0), mid],
				[npc_pos + to_entry * 2.3 + side * 0.9 + Vector3(0, 1.6, 0),
					npc_pos + Vector3(0, 1.35, 0)],
				[pp + to_entry * 2.0 - side * 0.9 + Vector3(0, 1.6, 0),
					pp + Vector3(0, 1.35, 0)],
				[mid + to_entry * 3.1 - side * 1.4 + Vector3(0, 1.0, 0), mid],
			]
	if shots.is_empty():
		shots = _two_shots(_d.call("player_pos") + Vector3(0, 0, -2))
	_cs_pending_next = next_objective
	_cs_pending_reward = reward
	play_cutscene(lines, shots, "counter_next")

var _cs_pending_next: String = ""
var _cs_pending_reward: int = 0

func _cutscene_done(done_id: String) -> void:
	match done_id:
		"counter_next":
			var nxt := _cs_pending_next
			var reward := _cs_pending_reward
			_cs_pending_next = ""
			_cs_pending_reward = 0
			if reward > 0:
				_d.call("add_cash", reward)
			_d.call("snd_stinger", "mission_complete")
			_set_objective(nxt)
		"ch2_intro":
			_set_objective("ch2_gunshop")
		"cafe":
			_finish_chapter2()
		"ch3_intro":
			_set_objective("ch3_harbor")
		"finale":
			_set_objective("ch3_chase")
			_toast("برعي هرب برّه الفندق! اخرج وراه بسرعة")
		"epilogue":
			_finish_chapter3()

# ------------------------------------------------------------ story beats
func _giver_actor(mission_id: String, pos: Vector3, vest: Color,
		name_ar: String):
	# Reuse MissionSystem's streamed giver when present (no doubles).
	var givers: Dictionary = _missions.get("_giver_actors")
	var npc = givers.get(mission_id)
	if npc != null and is_instance_valid(npc):
		return npc
	npc = _spawn_actor(0, pos + Vector3(0, 0.25, 0), vest, name_ar)
	_actors["talk"] = npc
	return npc

func _cutscene_ch2_intro() -> void:
	_giver_actor("delivery", POS_MAHMOUD, Color(0.45, 0.85, 0.45), "الحاج محمود")
	var lines := [
		["الحاج محمود", "زياد… الطرد اللي وصلته لأم كريم ماكانش قطع غيار بس. كان فيه شريحة حسابات مخفية في البطانة."],
		["زياد", "شريحة إيه يا حاج؟ وانت عرفت منين؟"],
		["الحاج محمود", "سامح اعترف لي. هو بيشتغل عند المعلم برعي من غير ما يقول، والشريحة وقعت في إيده بالغلط."],
		["الحاج محمود", "برعي هو اللي ورا إتاوة أبو سامي، وشنطة عم رضا، واللي هاجموا عم صابر. كل الشغل اللي عملته كان بيقربك منه."],
		["زياد", "والشريحة فين دلوقتي؟"],
		["الحاج محمود", "أم كريم خبتها عند أبو فادي في محل الأسلحة. روح له، وهو هيقول لك تعمل إيه. وخلي بالك من نفسك يا ابني."],
	]
	play_cutscene(lines, _two_shots(POS_MAHMOUD), "ch2_intro")

func _cutscene_cafe() -> void:
	var karim_pos := POS_CAFE + Vector3(1.5, 0.25, 6)
	var karim = _spawn_actor(0, karim_pos, Color(0.35, 0.65, 1.0),
		"كريم الميكانيكي")
	_actors["karim"] = karim
	# Scenic opener: high over the promenade, sea + hotel row behind.
	var scenic := [Vector3(-398, 12, -884), Vector3(-472, 3, -928)]
	var shots := [scenic] + _two_shots(karim_pos)
	var lines := [
		["كريم الميكانيكي", "بص على البحر يا زياد… الكورنيش ده أجمل حاجة في المدينة، وبرعي عايز يشتريه كله بالفلوس الوسخة."],
		["زياد", "رامي قال إنك مستنيني. عرفت منين إني جاي؟"],
		["كريم الميكانيكي", "أنا اللي بصلح عربيات الفندق، وبسمع كل حاجة. برعي هيستلم شحنة كبيرة في الميناء، ودفترها هو الدليل اللي يوقعه."],
		["كريم الميكانيكي", "بس قبل ما تتحرك، عم صابر الشاهد عايزك. قال إن برعي بدأ يهدد اللي حواليك."],
		["زياد", "يبقى نخلص الحكاية دي من جذورها."],
	]
	play_cutscene(lines, shots, "cafe")

func _finish_chapter2() -> void:
	if not bool(flags.get("ch2_reward", false)):
		flags["ch2_reward"] = true
		_d.call("add_cash", 2500)
		# أبو فادي's gift: SMG unlocked with reserve ammo.
		var crime: Node = _d.get("crime")
		if crime != null:
			var weapons: Array = crime.get("weapons")
			if weapons.size() > 2:
				weapons[2]["unlocked"] = true
				weapons[2]["reserve"] = int(weapons[2]["reserve"]) + 120
		unlocks["smg_gift"] = true
		_show_banner("هدية أبو فادي", "الرشاش الخفيف بقى بتاعك [3] + ذخيرة", "weapon")
	_chapter_complete(2, "برعي بقى عارف اسمك. روح لعم صابر")
	_set_objective("ch3_talk")

func _cutscene_ch3_intro() -> void:
	_giver_actor("escort", POS_SABIR, Color(0.45, 0.95, 0.90), "عم صابر")
	var lines := [
		["عم صابر", "زياد، المحامي قال لي إن قضيتي بقت قضية برعي كلها. وهو مش هيسكت."],
		["زياد", "كريم قال الشحنة الجاية في الميناء، ودفترها دليل كامل."],
		["عم صابر", "الدفتر في قلب حي عصابة الميناء، وحراسه مش بيهزروا. لو خدته، الشرطة والعصابة هيجروا وراك في نفس الوقت."],
		["عم صابر", "سلّمه للنقيب سامح في مركز وسط المدينة بنفسك. هو الوحيد اللي أثق فيه هناك."],
		["زياد", "هجيبه. وبرعي هيعرف إن المدينة دي ليها أهل."],
	]
	play_cutscene(lines, _two_shots(POS_SABIR), "ch3_intro")

func _take_ledger() -> void:
	for p in _props:
		if is_instance_valid(p):
			(p as Node3D).queue_free()
	_props.clear()
	_d.call("snd_pickup")
	_d.call("report_crime", 2, _t("Stole the harbor shipment ledger", "سرقة دفتر شحنة الميناء"), "story_ledger", 1.0)
	var gangs: Node = _d.get("gangs")
	if gangs != null:
		gangs.call("make_hostile", 2, _t("The harbor gang saw you take the ledger!", "عصابة الميناء شافتك وانت بتاخد الدفتر!"))
	_spawn_attackers(2, POS_HARBOR_CRATE, 2, Color(0.20, 0.85, 0.78),
		"حارس الميناء")
	_say("الريّس عوض", "الدفتر ده تمنه رقبتك يا زياد!")
	_toast("خدت دفتر الشحنة! اهرب لمركز شرطة وسط المدينة")
	_set_objective_keep_attackers("ch3_escape")

## Advance without freeing the attackers spawned for the escape.
func _set_objective_keep_attackers(id: String) -> void:
	var keep := _attackers.duplicate()
	_attackers.clear()
	_set_objective(id)
	_attackers = keep

func _spawn_barai_outside() -> void:
	if is_instance_valid(_actors.get("barai")):
		return
	var pos := POS_HOTEL + Vector3(3.0, 0.25, 6.0)
	var barai = _spawn_actor(4, pos, Color(0.12, 0.10, 0.16),
		"المعلم برعي")
	_actors["barai"] = barai
	_barai_route_i = 0
	_barai_t = 0.0

func _cutscene_finale() -> void:
	# برعي himself waits in the lobby, beside the counter.
	var mgr := InteriorMgrScript.instance
	var shots: Array = []
	var barai_pos := POS_HOTEL + Vector3(0, -5.9, 0)
	if mgr != null:
		var e: Node3D = mgr.call("get_enterable", "hotel")
		if e != null and bool(e.get("built")):
			var npc_pos: Vector3 = e.call("npc_world_pos")
			var entry: Vector3 = e.call("entry_spawn_world")
			barai_pos = npc_pos + Vector3(2.8, 0.1, 0) # clear of رامي label
			var pp: Vector3 = _d.call("player_pos")
			var mid := (barai_pos + pp) * 0.5 + Vector3(0, 1.2, 0)
			var to_entry := entry - npc_pos
			to_entry.y = 0.0
			to_entry = to_entry.normalized() if to_entry.length() > 0.5 \
				else Vector3(0, 0, 1)
			var side := Vector3(-to_entry.z, 0, to_entry.x)
			shots = [
				[mid + to_entry * 3.0 + side * 1.6 + Vector3(0, 0.9, 0), mid],
				[barai_pos + to_entry * 2.4 + side * 0.8 + Vector3(0, 1.6, 0),
					barai_pos + Vector3(0, 1.4, 0)],
				[pp + to_entry * 2.1 - side * 0.9 + Vector3(0, 1.6, 0),
					pp + Vector3(0, 1.35, 0)],
				[mid + to_entry * 3.4 - side * 1.5 + Vector3(0, 1.1, 0), mid],
				[barai_pos + to_entry * 1.9 + Vector3(0, 1.7, 0),
					barai_pos + Vector3(0, 1.45, 0)],
			]
	var barai = _spawn_actor(4, barai_pos, Color(0.12, 0.10, 0.16),
		"المعلم برعي")
	_actors["barai"] = barai
	# Low tier: no lobby bystanders (cutscene dressing scale).
	var settings := get_tree().get_first_node_in_group("settings")
	_quality_level = int(settings.get("current_level")) if settings else 1
	if _quality_level > 0 and mgr != null:
		var e2: Node3D = mgr.call("get_enterable", "hotel")
		if e2 != null and bool(e2.get("built")):
			var entry2: Vector3 = e2.call("entry_spawn_world")
			for i in range(2):
				var by = _spawn_actor(0,
					entry2 + Vector3(-2.5 + float(i) * 5.0, 0.1, -1.5),
					Color(0.55, 0.50, 0.45), "")
				_actors["bystander%d" % i] = by
	if shots.is_empty():
		shots = _two_shots(barai_pos)
	var lines := [
		["المعلم برعي", "زياد… الشاب اللي بوّظ لي شغل سنة في أسبوع. تعرف أنا دفعت كام عشان أعرف اسمك؟"],
		["زياد", "وفرت عليك. أنا جيت بنفسي."],
		["المعلم برعي", "المدينة دي بتاعتي: الميناء، الفندق، وحتى القسم فيه اللي بيقبض مني. انت مجرد واد بيجري ورا وهم."],
		["زياد", "الدفتر والشريحة عند النقيب سامح دلوقتي. الوهم هو اللي انت عايش فيه يا برعي."],
		["المعلم برعي", "يبقى مفيش كلام تاني… امسكوه!"],
	]
	play_cutscene(lines, shots, "finale")

func _cutscene_epilogue() -> void:
	# سامح/كريم arrive where برعي actually fell, not at the hotel door.
	var pp0: Vector3 = _d.call("player_pos")
	var samih_pos := pp0 + Vector3(-2.2, 0.25, 2.2)
	var samih = _spawn_actor(3, samih_pos, Color(0.14, 0.26, 0.58),
		"النقيب سامح")
	_actors["samih"] = samih
	var karim_pos := pp0 + Vector3(2.6, 0.25, 2.6)
	var karim = _spawn_actor(0, karim_pos, Color(0.35, 0.65, 1.0),
		"كريم الميكانيكي")
	_actors["karim"] = karim
	var scenic := [pp0 + Vector3(24, 12, 18), pp0 + Vector3(-30, 2, -6)]
	var shots := _two_shots(samih_pos) + [scenic]
	var lines := [
		["النقيب سامح", "المعلم برعي مقبوض عليه، والدفتر والشريحة قفلوا القضية. المدينة مدينة لك يا زياد."],
		["كريم الميكانيكي", "أنا كنت جاي الكورنيش آكل سمك، لقيت نفسي في فيلم أكشن. المرة الجاية نروح البحر من غير عصابات."],
		["النقيب سامح", "الفندق والورشة والقسم بقوا بيتك: إقامة مجانية في الفندق، وغراماتك عندي بنص التمن."],
		["زياد", "المدينة دي بيتنا كلنا. ولسه فيها أسرار وحكايات تستاهل تتعاش."],
	]
	play_cutscene(lines, shots, "epilogue")

func _finish_chapter3() -> void:
	story_done = true
	if not bool(flags.get("ch3_reward", false)):
		flags["ch3_reward"] = true
		_d.call("add_cash", 5000)
		unlocks["hotel_free"] = true
		unlocks["fine_half"] = true
		var pickups := get_tree().get_first_node_in_group("pickups")
		if pickups != null and pickups.has_method("set_armor"):
			pickups.call("set_armor", 100.0)
		_show_banner("مفتاح المدينة", "فندق مجاني + غرامات بنص التمن + درع كامل",
			"weapon", 5.0)
	_chapter_complete(3, "برعي اتقبض عليه — المدينة بقت أهدى. كمّل استكشاف الأسرار والأهداف")
	_set_objective("free_roam")

# ------------------------------------------------------------ per-frame
func _process(delta: float) -> void:
	if _d == null:
		return
	_time += delta
	_update_toasts(delta)
	_update_cutscene(delta)
	_update_standing(delta)
	if _beacon != null:
		var show := not bool(_missions.call("is_active")) \
			and bool(story_banner().get("show", false)) and not failed
		_beacon.visible = show
		if show:
			_beacon.global_position = objective_target() + Vector3(0, 21, 0)
			_beacon.rotate_y(delta * 1.6)
	_tick_t -= delta
	if _tick_t > 0.0:
		return
	_tick_t = 0.15
	_update_lore_prop()
	if failed or not _cs.is_empty():
		return
	if bool(_missions.call("is_active")):
		return # a Chapter-1 job owns the stage right now
	match objective:
		"ch1_jobs":
			if int(_missions.get("completed")) >= 5:
				_chapter_complete(1,
					"كل الشغل خلص… بس الحكاية لسه بتبدأ. الحاج محمود عايزك")
				_set_objective("ch2_talk")
		"ch2_ambush":
			_update_fight(POS_GARAGE, 4, 3, Color(0.55, 0.20, 0.75),
				"رجل العصابة", "الأسطى حسن", "دول كانوا مستنيينك! الشريحة بقت معاك، روح الفندق واسأل عن جناح ٧٠٧.",
				800)
		"ch3_defend":
			_update_fight(POS_HOUSE, 1, 4, Color(0.85, 0.20, 0.20),
				"رجل برعي", "الحاجة أم سامي", "ربنا يحميك يا ابني. برعي نفسه مستنيك في الفندق… روح واجهه وخلّصنا منه.",
				1200)
		"ch3_escape":
			timer -= 0.15
			if timer <= 0.0:
				_fail("الدفتر وصل لرجالة برعي قبل ما يوصل للقسم")
			elif bool((_d.get("crime") as Node).get("is_jailed")):
				_fail("اتقبض عليك والدفتر معاك")
		"ch3_chase":
			_update_chase(0.15)
		"ch3_harbor":
			if _near(POS_HARBOR_CRATE, 26.0) and not _warned.has("harbor"):
				_warned["harbor"] = true
				_say("الريّس عوض", "مين ده اللي داخل حيّنا؟ عينك على الصناديق يا واد!")

func _update_standing(delta: float) -> void:
	var pp: Vector3 = _d.call("player_pos")
	for npc in _standing.keys():
		if not is_instance_valid(npc):
			_standing.erase(npc)
			continue
		if int(npc.get("ai_state")) == 3:
			continue
		if int(npc.get("ai_state")) == 2:
			npc.set("ai_state", 0)
		var home: Vector3 = _standing[npc]
		var node := npc as Node3D
		node.global_position.x = home.x
		node.global_position.z = home.z
		if home.y < -2.0:
			node.global_position.y = home.y # interior cell actor
		npc.set("patrol_target", home)
		npc.set("home_pos", home)
		var to_p := pp - node.global_position
		to_p.y = 0.0
		if to_p.length() < 16.0 and to_p.length() > 0.5:
			var yaw := atan2(-to_p.x, -to_p.z)
			node.rotation.y = lerp_angle(node.rotation.y, yaw,
				clampf(delta * 5.0, 0.0, 1.0))
		var ap = npc.get("anim_player")
		if ap != null and ap.has_animation("Idle") \
				and str(ap.current_animation) != "Idle":
			ap.play("Idle", 0.25)
			npc.set("cur_anim", "Walk")

## Ambush/defend: attackers spawn when the hero steps back outside.
func _update_fight(door: Vector3, faction: int, count: int, vest: Color,
		name_ar: String, thanks_speaker: String, thanks_line: String,
		reward: int) -> void:
	if stage == 0:
		if InteriorMgrScript.inside_id == "" and _near(door, 16.0):
			stage = 1
			_spawn_attackers(faction, door + Vector3(0, 0, 4), count, vest,
				name_ar)
			_say(name_ar, "هو ده زياد! برعي قال ما يطلعش من هنا على رجليه!")
			_toast(_t("Ambush! Drop the attackers (%d)", "كمين! أسقط المهاجمين (%d)") % count)
		return
	if _attackers_ko() >= _attackers.size() and not _attackers.is_empty():
		_say(thanks_speaker, thanks_line)
		_complete_objective(reward)
		return
	# Leaving the fight resets it instead of soft-locking the story.
	if not _near(door, 110.0):
		_leave_t += 0.15
		if _leave_t > 12.0:
			for a in _attackers:
				_free_actor(a)
			_attackers.clear()
			stage = 0
			_leave_t = 0.0
			_toast("المهاجمين اختفوا… ارجع للمكان وهيظهروا تاني")
	else:
		_leave_t = 0.0

func _update_chase(delta: float) -> void:
	var barai = _actors.get("barai")
	if not is_instance_valid(barai):
		_spawn_barai_outside()
		barai = _actors.get("barai")
		if not is_instance_valid(barai):
			return
	if int(barai.get("ai_state")) == 3:
		_say("النقيب سامح", "كان نفسي يمشي على رجليه لعربية الشرطة… بس كده ينفع برضه.")
		_cutscene_epilogue()
		return
	if stage == 0:
		if InteriorMgrScript.inside_id == "":
			stage = 1
			_standing.erase(barai)
			_say("المعلم برعي", "المدينة دي بتاعتي! محدش هيمسكني!")
		else:
			return
	timer -= delta
	if timer <= 0.0:
		_fail("برعي هرب من الكورنيش واختفى")
		return
	_barai_t += delta
	var pace := 6.3 if _barai_t < 30.0 else 5.1
	if _barai_t >= 30.0 and not _warned.has("barai_tired"):
		_warned["barai_tired"] = true
		_toast("برعي تعب وسرعته قلّت — دي فرصتك!")
	barai.set("speed", pace / 0.65)
	if int(barai.get("ai_state")) == 2:
		barai.set("ai_state", 0) # he runs, he doesn't brawl
	var node := barai as Node3D
	var wp: Vector3 = BARAI_ROUTE[mini(_barai_route_i, BARAI_ROUTE.size() - 1)]
	if node.global_position.distance_to(wp) < 4.0 \
			and _barai_route_i < BARAI_ROUTE.size() - 1:
		_barai_route_i += 1
		wp = BARAI_ROUTE[_barai_route_i]
	var pp: Vector3 = _d.call("player_pos")
	var away := node.global_position - pp
	away.y = 0.0
	var target := wp
	if away.length() < 16.0 and away.length() > 0.1:
		target = wp + away.normalized() * 7.0
	target.y = 0.25
	barai.set("patrol_target", target)
	barai.set("home_pos", target)
	if pp.distance_to(node.global_position) < 2.4 \
			and bool(_d.call("on_foot")):
		barai.set("ai_state", 3) # tackled
		barai.set("state_timer", 60.0)
		barai.set("hp", maxf(float(barai.get("hp")), 25.0))
		_toast("طرحت المعلم برعي أرضاً على الكورنيش!")
		_d.call("snd_pickup")
		_cutscene_epilogue()
