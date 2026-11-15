#!/usr/bin/env python3
"""Generates 05_seed.sql (settings, categories, occasions, demo data)."""
import json

def q(v):  # sql literal
    return "'" + str(v).replace("'", "''") + "'"
def j(v):
    return q(json.dumps(v, ensure_ascii=False)) + "::jsonb"

out = []
S = [  # key, value, public, label
 ("app_name", "Specialists", True, "App name shown in the app"),
 ("commission_pct", 10, True, "Commission % on each completed order"),
 ("pro_commission_pct", 7, True, "Commission % for Pro specialists"),
 ("deposit_pct", 30, True, "Deposit % of the order total"),
 ("cancel_fee_pct", 15, True, "Cancellation fee % of order total (after preparation started)"),
 ("auto_complete_hours", 48, True, "Hours before a delivered order auto-completes"),
 ("response_hours", 48, True, "Hours a specialist has to answer a paid request before auto-refund"),
 ("stalled_hours", 72, False, "Hours with no buyer details before an order is flagged stalled"),
 ("stalled_hold_days", 7, False, "Extra days a stalled payment is held by the platform"),
 ("verification_fee", 50, True, "One-time verification fee (EGP)"),
 ("new_spec_free_orders", 2, True, "Commission-free orders for a new specialist"),
 ("new_boost_reviews", 3, True, "New-specialist boost ends after this many reviews"),
 ("new_boost_days", 60, False, "New-specialist boost maximum days"),
 ("strikes_to_suspend", 3, False, "Cancellations / no-shows before auto-suspension"),
 ("refund_days", "7 to 14 business days", True, "Refund timing text shown to buyers"),
 ("gateway_fee_pct", 2.75, False, "Payment gateway fee % (used when allocating refund fees)"),
 ("pro_price_month", 199, True, "Pro tier price per 30 days (EGP)"),
 ("ad_week_discount_pct", 15, True, "Discount % on the 7-day ad bundle (Pro only)"),
 ("payment_mode", "test", True, "Payment mode: test = simulated payments, anything else = payments disabled"),
 ("maintenance", False, True, "Maintenance mode (blocks everyone except admins)"),
 ("announcement_en", "", True, "Banner announcement (English)"),
 ("announcement_ar", "", True, "Banner announcement (Arabic)"),
 ("support_email", "", True, "Support email shown in the app"),
 ("cities", [["Cairo","القاهرة"],["Giza","الجيزة"],["Alexandria","الإسكندرية"],["New Cairo","القاهرة الجديدة"],["6th of October","٦ أكتوبر"],["Sheikh Zayed","الشيخ زايد"],["Mansoura","المنصورة"],["Tanta","طنطا"],["Zagazig","الزقازيق"],["Ismailia","الإسماعيلية"],["Port Said","بورسعيد"],["Suez","السويس"],["Assiut","أسيوط"],["Luxor","الأقصر"],["Aswan","أسوان"],["Hurghada","الغردقة"]], True, "Cities (English, Arabic)"),
 ("terms_en", "By using the app you agree that: (1) all payments are made inside the app and held until the order is confirmed; (2) sharing contact details before a deposit is paid is not allowed; (3) asking for or making payment outside the app leads to immediate removal; (4) refunds take 7 to 14 business days; (5) the app team is the final decision-maker on disputes. This is placeholder text — replace it with terms reviewed by a lawyer before launch.", True, "Terms of use (English)"),
 ("terms_ar", "باستخدامك للتطبيق انت موافق على: (١) كل المدفوعات بتتم جوه التطبيق وبتفضل محجوزة لحد تأكيد الطلب؛ (٢) ممنوع مشاركة بيانات التواصل قبل دفع العربون؛ (٣) طلب أو دفع أي مبلغ بره التطبيق بيؤدي لإيقاف الحساب فوراً؛ (٤) الاسترداد بياخد من ٧ ل ١٤ يوم عمل؛ (٥) فريق التطبيق هو صاحب القرار النهائي في النزاعات. ده نص مؤقت — لازم يتراجع من محامي قبل الإطلاق.", True, "Terms of use (Arabic)"),
 ("_jobs_at", "2000-01-01T00:00:00Z", False, None),
]
out.append("insert into app.settings(key,value,public,label) values\n" + ",\n".join(
    f"({q(k)},{j(v)},{'true' if p else 'false'},{q(l) if l else 'null'})" for k, v, p, l in S) + ";")

def sv(*pairs): return [{"en": e, "ar": a} for e, a in pairs]
def qs(*items):  # (key, en, ar, type, [opts])
    r = []
    for it in items:
        d = {"k": it[0], "en": it[1], "ar": it[2], "type": it[3]}
        if len(it) > 4: d["opts"] = sv(*it[4])
        r.append(d)
    return r
YN = "bool"
C = [
 # id, name_en, name_ar, icon, mode, needs_address, min_price, commit_fee, ad_price, services, questions
 ("handmade", "Handmade & Crafts", "هاند ميد وحرف يدوية", "🧶", "production", True, 100, 20, 40,
  sv(("Crochet","كروشيه"),("Knitting","تريكو"),("Embroidery","تطريز"),("Macramé","مكرمية"),("Amigurumi toys","عرايس أميجورومي"),("Candles & soap","شموع وصابون"),("Resin art","ريزن"),("Pottery","فخار")),
  qs(("materials","Materials used","الخامات المستخدمة","text"),("stock","Made-to-order or ready stock?","حسب الطلب ولا جاهز؟","select",[("Made to order","حسب الطلب"),("Ready stock","جاهز"),("Both","الاتنين")]),("time","Production time","مدة التنفيذ","text"),("custom","Custom sizes & colors available","مقاسات وألوان حسب الطلب",YN))),
 ("gifts", "Custom Gifts & Personalization", "هدايا مخصصة", "🎁", "production", True, 100, 20, 40,
  sv(("Gift boxes","بوكسات هدايا"),("Engraved items","حفر على الهدايا"),("Photo frames & albums","براويز وألبومات"),("Name jewelry","إكسسوارات بالاسم"),("Personalized stationery","أدوات مكتبية مخصصة"),("Scrapbooks","سكراب بوك"),("Corporate gifts","هدايا شركات")),
  qs(("what","What can be personalized","إيه اللي ممكن يتخصص","text"),("moq","Minimum order quantity","أقل كمية للطلب","text"),("time","Production time","مدة التنفيذ","text"),("bulk","Accepts bulk / corporate orders","بيقبل طلبات كميات / شركات",YN))),
 ("sewing", "Sewing, Tailoring & Fashion", "خياطة وتفصيل وأزياء", "🧵", "production", True, 150, 30, 50,
  sv(("Custom tailoring","تفصيل"),("Alterations","تعديلات"),("Dressmaking","فساتين"),("Abaya design","عبايات"),("Costume making","ملابس تنكرية"),("Garment embroidery","تطريز ملابس")),
  qs(("type","Type of work","نوع الشغل","select",[("New garments","تفصيل جديد"),("Alterations","تعديلات"),("Design","تصميم"),("All","الكل")]),("fabric","Who supplies fabric?","مين بيجيب القماش؟","select",[("Me","أنا"),("The customer","العميل"),("Either","أي حد")]),("measure","How measurements are taken","طريقة أخذ المقاسات","text"),("fittings","Fittings included","البروفات متضمنة",YN))),
 ("wedding", "Wedding & Engagement", "أفراح وخطوبة", "💍", "appointment", True, 1000, 100, 150,
  sv(("Wedding planning","تنظيم أفراح"),("Engagement planning","تنظيم خطوبة"),("Katb ketab planning","تنظيم كتب كتاب"),("Kosha & stage decor","كوشة وديكور"),("Zaffa band","زفة"),("DJ & sound","دي جي وصوت"),("Bouquets","بوكيهات ورد"),("Bridal car decoration","تزيين عربية العروسة"),("Favors","توزيعات")),
  qs(("events","Event types covered","أنواع المناسبات","text"),("venues","Venues worked at","أماكن اشتغلت فيها","text"),("guests","Guest capacity","عدد المعازيم","text"),("travel","Travels outside city","بيسافر بره المدينة",YN))),
 ("parties", "Parties & Celebrations", "حفلات ومناسبات", "🎈", "appointment", True, 300, 50, 80,
  sv(("Birthday planning","أعياد ميلاد"),("Balloon decor","ديكور بالونات"),("Kids entertainers","فقرات أطفال"),("Baby shower & sebou","بيبي شاور وسبوع"),("Graduation parties","حفلات تخرج"),("Custom cakes","تورت مخصصة"),("Dessert tables","ترابيزة حلويات"),("Photo booth","فوتو بوث")),
  qs(("who","Who you celebrate with","بتنظم لمين","select",[("Kids","أطفال"),("Adults","كبار"),("Both","الاتنين")]),("guests","Guest count","عدد الضيوف","text"),("themes","Themes offered","الثيمات المتاحة","text"),("setup","Setup & teardown included","التركيب والفك متضمن",YN))),
 ("beauty", "Beauty & Styling", "تجميل وستايل", "💄", "appointment", True, 200, 50, 80,
  sv(("Bridal makeup","ميكب عرايس"),("Party makeup","ميكب سواريه"),("Hairstyling","تصفيف شعر"),("Nails","أظافر"),("Henna","حنة"),("Lashes & brows","رموش وحواجب"),("Personal styling","ستايلست")),
  qs(("services","Services offered","الخدمات","text"),("where","Home service or studio","في البيت ولا في الاستوديو","select",[("Home service","في البيت"),("Studio","في الاستوديو"),("Both","الاتنين")]),("clients","Clients served","العملاء","select",[("Women","سيدات"),("Men","رجال"),("Both","الاتنين")]),("trial","Offers a bridal trial","بروفة للعروسة",YN))),
 ("photo", "Photography & Video", "تصوير وفيديو", "📷", "appointment", False, 500, 80, 120,
  sv(("Event photography","تصوير مناسبات"),("Wedding video","فيديو أفراح"),("Newborn shoots","تصوير مواليد"),("Engagement shoots","سيشن خطوبة"),("Graduation shoots","سيشن تخرج"),("Drone shots","تصوير درون"),("Editing","مونتاج"),("Photo books","فوتو بوك")),
  qs(("type","Photo, video or both","صور ولا فيديو ولا الاتنين","select",[("Photo","صور"),("Video","فيديو"),("Both","الاتنين")]),("events","Event types","أنواع المناسبات","text"),("delivery","Delivery time","مدة التسليم","text"),("drone","Has a drone permit","معاه تصريح درون",YN))),
 ("art", "Art, Design & Invitations", "فن وتصميم ودعوات", "🎨", "production", False, 100, 20, 40,
  sv(("Portraits & caricatures","بورتريه وكاريكاتير"),("Arabic calligraphy","خط عربي"),("Digital illustration","رسم ديجيتال"),("Invitation design","تصميم دعوات"),("Video invitations","دعوات فيديو"),("Hand-painted signs","لوحات مرسومة"),("Wall murals","رسم على الحوائط")),
  qs(("style","Style","الستايل","text"),("formats","Delivery formats","صيغ التسليم","text"),("revisions","Revisions included","عدد التعديلات","text"),("delivery","Delivery time","مدة التسليم","text"))),
 ("home", "Home Styling & Decor", "ديكور وتنسيق منزلي", "🛋️", "production", True, 500, 80, 120,
  sv(("Interior design","تصميم داخلي"),("3D visualization","تصميم 3D"),("Custom curtains","ستائر"),("Upholstery","تنجيد"),("Furniture upcycling","تجديد أثاث"),("Custom woodwork","نجارة حسب الطلب"),("Home organizing","تنظيم البيت"),("Plant styling","تنسيق نباتات")),
  qs(("services","Services offered","الخدمات","text"),("projects","Project types","أنواع المشاريع","text"),("consult","Consultation","الاستشارة","select",[("On-site","في المكان"),("Online","أونلاين"),("Both","الاتنين")]),("scope","Scope","نطاق الشغل","select",[("Design only","تصميم بس"),("Design + execution","تصميم وتنفيذ")]))),
 ("buyforme", "Buy-for-Me & Importing", "اشتريلي واستيراد", "🛍️", "production", True, 0, 20, 40,
  sv(("Shein orders","طلبات شي إن"),("AliExpress orders","طلبات علي إكسبريس"),("Temu orders","طلبات تيمو"),("Amazon orders","طلبات أمازون"),("iHerb orders","طلبات آي هيرب"),("Import from China","استيراد من الصين"),("Import from Turkey","استيراد من تركيا"),("Bring items from abroad","حاجات من بره"),("Group orders","طلبات جماعية"),("Hard-to-find items","حاجات صعب تتلاقى")),
  qs(("platforms","Platforms ordered from","المواقع اللي بتطلب منها","text"),("fee","Flat fee or percentage","عمولة ثابتة ولا نسبة","select",[("Flat fee","مبلغ ثابت"),("Percentage","نسبة")]),("ship","Shipping time","مدة الشحن","text"),("customs","Who pays customs","مين بيدفع الجمارك","select",[("Buyer","المشتري"),("Included in my fee","متضمنة في عمولتي")]))),
]
rows = []
for i, c in enumerate(C):
    rows.append(f"({q(c[0])},'specialist',{q(c[1])},{q(c[2])},{q(c[3])},{j(c[9])},{j(c[10])},{q(c[4])},{'true' if c[5] else 'false'},{c[6]},{c[7]},0,{c[8]},true,{i})")
T = [("plumber","Plumber","سباك","🚰",100),("electrician","Electrician","كهربائي","💡",100),("ac","AC Technician","فني تكييف","❄️",150),("appliance","Appliance Repair","صيانة أجهزة","🔌",120),
     ("painter","Painter","نقاش","🖌️",0),("carpenter","Carpenter","نجار","🪚",100),("locksmith","Locksmith","فني أقفال","🔑",90),("cleaning","Cleaning & Pest Control","تنظيف ومكافحة حشرات","🧹",0),("handyman","General Handyman","صيانة عامة","🛠️",90)]
hq = qs(("jobs","Typical jobs you take","الشغل اللي بتعمله","text"),("tools","Brings own tools & parts","بيجيب العدة وقطع الغيار",YN),("hours","Working hours","مواعيد الشغل","text"),("emergency","Takes emergency calls","بيقبل طوارئ",YN))
for i, t in enumerate(T):
    rows.append(f"({q(t[0])},'homepro',{q(t[1])},{q(t[2])},{q(t[3])},'[]'::jsonb,{j(hq)},'production',true,0,0,{t[4]},60,true,{20+i})")
out.append("insert into app.categories(id,kind,name_en,name_ar,icon,services,questions,mode,needs_address,min_price,commitment_fee,visit_fee,ad_price_day,active,sort) values\n" + ",\n".join(rows) + ";")

O = [("wedding","Wedding","فرح","💍",["wedding","beauty","photo","art"]),("baby","New baby","مولود جديد","👶",["parties","gifts","photo","home"]),
     ("birthday","Birthday","عيد ميلاد","🎂",["parties","gifts","photo","beauty"]),("graduation","Graduation","تخرج","🎓",["photo","gifts","parties","art"])]
out.append("insert into app.occasions(id,name_en,name_ar,icon,categories,sort) values\n" + ",\n".join(
    f"({q(o[0])},{q(o[1])},{q(o[2])},{q(o[3])},{j(o[4])},{i})" for i, o in enumerate(O)) + ";")

# ---- demo providers (clearly flagged is_demo; removable from the admin console) ----
D = [ # name, cat, city, area, years, bio, services idx, modes, status, rating(sum,count), completed, packages[(name,price,timeline,includes)], mode-override
 ("Loop & Thread by Mariam","handmade","Cairo","Maadi",4,"Handmade crochet bags, tops and baby sets. Every piece is made to order in the colours you choose.",[0,1,4],["delivery"],"verified",(47,10),10,
  [("Crochet tote bag",450,"7 to 10 days","Lined tote bag\nYour choice of 2 colours\nGift wrapping"),("Baby set (3 pieces)",650,"10 to 14 days","Hat, booties and blanket\nSoft cotton yarn\nName tag"),("Amigurumi toy",300,"5 to 7 days","20 cm toy\nSafety eyes\nCustom colours")]),
 ("Nour Gift Studio","gifts","Giza","Dokki",3,"Personalised gift boxes for birthdays, graduations and corporate events.",[0,1,6],["delivery"],"verified",(28,6),6,
  [("Classic gift box",550,"3 to 5 days","Box with 5 curated items\nHandwritten card\nRibbon & wrap"),("Luxury engraved box",1200,"5 to 7 days","Engraved wooden box\n8 items\nName engraving")]),
 ("Atelier Salma","sewing","Cairo","Heliopolis",9,"Custom dresses and abayas with two fittings included.",[0,2,3],["studio","delivery"],"verified",(19,4),4,
  [("Soirée dress",3500,"3 weeks","Design consultation\n2 fittings\nFabric sourcing help"),("Abaya — custom",1800,"10 days","Measurements at studio\n1 fitting")]),
 ("Dream Day Weddings","wedding","Cairo","New Cairo",7,"Full wedding and engagement planning: kosha, flowers, zaffa and coordination on the day.",[0,1,3,4],["buyer"],"verified",(58,12),12,
  [("Engagement — essentials",12000,"On the day","Kosha & stage decor\nFlower arrangements\nOn-day coordinator"),("Wedding — full planning",45000,"On the day","Venue styling\nZaffa band\nDJ & sound\nBridal car decoration\nCoordinator team")]),
 ("Balloona Parties","parties","Giza","Sheikh Zayed",2,"Balloon decor, dessert tables and kids entertainers for birthdays and sebou.",[0,1,3],["buyer"],"verified",(0,0),0,
  [("Birthday decor — small",1800,"On the day","Balloon arch\nBackdrop\nSetup & teardown"),("Sebou package",3200,"On the day","Decor\nGiveaways for 30\nSetup & teardown")]),
 ("Glam by Hana","beauty","Cairo","Nasr City",6,"Bridal and soirée makeup with a trial session for brides.",[0,1,2],["buyer","studio"],"verified",(39,8),8,
  [("Soirée makeup",900,"On the day","Full face makeup\nLashes"),("Bridal package",5500,"On the day","Trial session\nWedding-day makeup\nHair styling\nTouch-up kit")]),
 ("Lens Stories","photo","Alexandria","Smouha",5,"Wedding, engagement and newborn photography across Alexandria and the North Coast.",[0,2,3],["buyer"],"verified",(24,5),5,
  [("Engagement session",2500,"On the day","2 hours\n60 edited photos\nOnline gallery"),("Wedding day",9000,"On the day","Full day coverage\n300 edited photos\nHighlight reel")]),
 ("Khatt by Youssef","art","Cairo","Zamalek",8,"Arabic calligraphy pieces and wedding invitation design.",[1,3],["delivery","online"],"verified",(15,3),3,
  [("Invitation design",700,"4 to 6 days","2 concepts\n3 revisions\nPrint-ready files"),("Calligraphy canvas 50×70",1600,"10 days","Hand-painted\nYour phrase\nFramed")]),
 ("Casa Styling","home","Cairo","New Cairo",6,"Interior design and 3D visualisation for apartments and villas.",[0,1],["buyer","online"],"pending",(0,0),0,
  [("Room design — 3D",3000,"2 weeks","Layout plan\n3D renders\nShopping list")]),
 ("ShopBridge","buyforme","Cairo","Nasr City",3,"Shein, Temu and Amazon orders delivered to your door. Send the links and get a full quote.",[0,2,3],["delivery"],"verified",(33,7),7,
  [("Order handling — up to 5 items",150,"14 to 21 days","Ordering & tracking\nCustoms handling\nDelivery in Cairo & Giza")]),
]
HP = [("Usta Mahmoud — Plumbing","plumber","Cairo","Shubra",15,"Leaks, heaters, mixers and full bathroom plumbing.","verified",(44,9),9),
      ("Karim Electric","electrician","Giza","Haram",10,"Wiring faults, panels, lighting and fans.","verified",(18,4),4),
      ("CoolFix AC","ac","Cairo","Nasr City",8,"AC installation, gas refill and deep cleaning.","verified",(0,0),0),
      ("Fix-It Samir","handyman","Alexandria","Sidi Gaber",12,"Furniture assembly, hanging, small repairs.","verified",(9,2),2)]
def provider(i, name, cat, city, area, years, bio, sidx, modes, status, rating, done, pk, kind):
    ph = f"demo{i:02d}"
    cat_row = next((c for c in C if c[0] == cat), None)
    serv = [cat_row[9][x] for x in sidx] if cat_row else []
    mode = cat_row[4] if cat_row else "production"
    s = f"""with u as (insert into app.users(phone,name,pass_hash,is_demo,referral_code) values ({q(ph)},{q(name)},crypt(encode(gen_random_bytes(18),'hex'),gen_salt('bf',6)),true,upper(encode(gen_random_bytes(4),'hex'))) returning id),
pr as (insert into app.providers(user_id,kind,name,category_id,services,modes,city,area,bio,years,mode,capacity_limit,min_notice_days,status,verified_at,verification_fee_paid,rating_sum,rating_count,completed_orders,is_demo,phone,payout,created_at)
  select id,{q(kind)},{q(name)},{q(cat)},{j(serv)},{j(modes)},{q(city)},{q(area)},{q(bio)},{years},{q(mode)},5,3,{q(status)},{"now() - interval '" + str(5 + i * 3) + " days'" if status == 'verified' else 'null'},true,{rating[0]},{rating[1]},{done},true,'01000000000','{{"method":"wallet","number":"01000000000"}}'::jsonb, now() - interval '{20 + i * 4} days' from u returning id)
"""
    if pk:
        s += "insert into app.packages(provider_id,name,price,timeline,includes,sort) select pr.id,v.n,v.p,v.t,v.i,v.s from pr,(values " + ",".join(
            f"({q(p[0])},{p[1]},{q(p[2])},{q(p[3])},{k})" for k, p in enumerate(pk)) + ") v(n,p,t,i,s);"
    else:
        s += "insert into app.audit(action) select null from pr where false;"
    return s
for i, d in enumerate(D):
    out.append(provider(i + 1, d[0], d[1], d[2], d[3], d[4], d[5], d[6], d[7], d[8], d[9], d[10], d[11], "specialist"))
for i, h in enumerate(HP):
    out.append(provider(20 + i, h[0], h[1], h[2], h[3], h[4], h[5], [], ["buyer"], h[6], h[7], h[8], [], "homepro"))
open("05_seed.sql", "w").write("set search_path=app,public,extensions;\n\n" + "\n\n".join(out) + "\n")
print("ok", len(out))
