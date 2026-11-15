#!/usr/bin/env python3
"""End-to-end test of the backend rules against a Postgres database (local dev copy)."""
import json, sys, psycopg2
conn = psycopg2.connect(host="/tmp", port=5544, user="postgres", dbname="postgres"); conn.autocommit = True
cur = conn.cursor()
fails = []
def api(_a, _t=None, **p):
    try:
        cur.execute("select public.api(%s,%s,%s::jsonb)", (_a, _t, json.dumps(p)))
        r = cur.fetchone()[0]
        if isinstance(r, dict) and r.get("error"): return {"_err": r["error"].split("|")[0], **r}
        return r
    except psycopg2.Error as e:
        return {"_err": (e.diag.message_primary or str(e)).split("|")[0]}
def ok(name, cond, extra=""):
    print(("  ok   " if cond else "  FAIL ") + name + (("  -> " + str(extra)[:300]) if not cond else ""))
    if not cond: fails.append(name)
def sql(s, *a):
    cur.execute(s, a); return cur.fetchall() if cur.description else None
def bal(oid): return sql("select status,paid,refund_amt,payout_amt,commission_amt from app.orders where id=%s", oid)[0]

print("== auth")
ok("bad phone rejected", "_err" in api("pub_signup", name="X Y", phone="12345", password="secret1", accept_terms=True))
ok("terms required", "_err" in api("pub_signup", name="Buyer One", phone="01011111111", password="secret1"))
b = api("pub_signup", name="Buyer One", phone="01011111111", password="secret1", accept_terms=True); B = b["token"]
ok("signup", bool(B), b)
ok("arabic digits login", "token" in api("pub_login", phone="٠١٠١١١١١١١١", password="secret1"))
ok("wrong password", "_err" in api("pub_login", phone="01011111111", password="nope"))
ok("no token -> AUTH", api("usr_me").get("_err") == "AUTH")
ok("non-admin blocked", api("adm_dashboard", B).get("_err") == "FORBIDDEN")
ok("unknown action", "_err" in api("usr_drop_tables", B))
ok("private fn not callable", "_err" in api("complete", B))
A = api("pub_login", phone="admin", password="adminpass1")["token"]
ok("admin login", bool(A))

print("== contact filter")
cr = lambda t: sql("select app.contact_reason(%s)", t)[0][0]
for t in ["call me on 01012345678", "رقمي ٠١٠١٢٣٤٥٦٧٨", "0 1 0 1 2 3 4 5 6 7 8", "010-1234-5678", "my insta is @salma.designs", "واتساب بقى", "zero one zero one two three four five", "صفر واحد صفر واحد اتنين تلاتة اربعة", "DM me", "كلمني على الفيس بوك", "pay me by vodafone cash", "+20 101 234 5678"]:
    ok("blocked: " + t, cr(t) is not None)
for t in ["I need 3 bags in red, budget 1500 to 2000", "https://www.shein.com/item-p-12345678901.html", "The wedding is on 2026-12-20 for 250 guests", "عايزة فستان مقاس 42 ولون أحمر", "Can you do 2 colours and deliver by Friday?", "Order ORD-1001 total 4500"]:
    ok("allowed: " + t, cr(t) is None, cr(t))

print("== specialist onboarding")
s = api("pub_signup", name="Sara Crochet", phone="01022222222", password="secret1", accept_terms=True); S = s["token"]
r = api("usr_provider_save", S, name="Sara Crochet", category_id="handmade", services=[{"en": "Crochet", "ar": "كروشيه"}], modes=["delivery"], city="Cairo", area="Maadi", bio="call me 01012345678")
ok("bio with phone blocked", r.get("blocked") is True, r)
r = api("usr_provider_save", S, name="Sara Crochet", category_id="handmade", services=[{"en": "Crochet", "ar": "كروشيه"}], modes=["delivery"], city="Cairo", area="Maadi", bio="Handmade crochet", years=3,
        capacity_limit=2, phone="01022222222", id_photo="data:image/jpeg;base64,AAAA", payout={"method": "wallet", "number": "01022222222"})
ok("profile saved as draft", r.get("status") == "draft", r); PID = r["id"]
ok("below min price rejected", "_err" in api("usr_package_save", S, name="Tiny", price=50))
r = api("usr_package_save", S, name="Crochet bag", price=1000, timeline="7 to 10 days", includes="Bag\nLining")
ok("package saved", len(r["packages"]) == 1, r); PK = r["packages"][0]["id"]
r = api("usr_submit_verification", S, method="card"); ok("submitted -> pending", r.get("status") == "pending", r)
ok("pending visible in search", any(x["id"] == PID for x in api("pub_search", B, category="handmade")["results"]))
ok("pending can be messaged", "thread_id" in api("usr_thread_open", B, provider_id=PID))
ok("pending cannot be booked", "pending" in api("usr_book", B, provider_id=PID, package_id=PK, method="card").get("_err", ""))
ok("admin sees verify queue", api("adm_dashboard", A)["q_verify"] >= 1)
ok("admin ID photo logged", api("adm_provider", A, id=PID, with_id=True).get("id_photo") is not None and sql("select count(*) from app.audit where action='view_id_photo'")[0][0] == 1)
ok("verify", api("adm_provider_set", A, id=PID, action="verify") == {"ok": True})
ok("shows in New slot", (api("pub_search", B, category="handmade")["fresh"] or {}).get("is_new") is True)
ok("contact hidden before deposit", "phone" not in api("pub_provider", B, id=PID))

print("== package order: full lifecycle, 0% commission for a new specialist")
o = api("usr_book", B, provider_id=PID, package_id=PK, method="card", details="Red please"); OID = o.get("id")
ok("booked, deposit 30%", o.get("paid") == 300 and o.get("status") == "deposit_paid", o)
ok("contact unlocked after deposit", api("pub_provider", B, id=PID).get("phone") == "01022222222")
ok("deliver before prep rejected", "_err" in api("usr_deliver", S, order_id=OID))
ok("start prep", api("usr_start_prep", S, order_id=OID)["status"] == "in_prep")
ok("deliver before balance rejected", "balance" in api("usr_deliver", S, order_id=OID).get("_err", ""))
ok("address required", "_err" in api("usr_pay_balance", B, order_id=OID, method="wallet"))
ok("specialist can't see address yet", api("usr_order", S, order_id=OID)["address"] is None)
r = api("usr_pay_balance", B, order_id=OID, method="wallet", address="12 Road 9, Maadi"); ok("balance paid", r.get("status") == "balance_paid" and r["paid"] == 1000, r)
ok("address visible after balance", api("usr_order", S, order_id=OID)["address"] == "12 Road 9, Maadi")
ok("review before completion rejected", "_err" in api("usr_review", B, order_id=OID, rating=5))
ok("delivered", api("usr_deliver", S, order_id=OID)["status"] == "delivered")
ok("specialist can't confirm", "_err" in api("usr_confirm", S, order_id=OID))
r = api("usr_confirm", B, order_id=OID); ok("completed", r.get("status") == "completed", r)
ok("0% commission, full payout", bal(OID)[3:] == (1000, 0), bal(OID))
ok("buyer review", api("usr_review", B, order_id=OID, rating=5, body="Lovely work") == {"ok": True})
ok("duplicate review rejected", "_err" in api("usr_review", B, order_id=OID, rating=1))
ok("specialist rates buyer", api("usr_review", S, order_id=OID, rating=4) == {"ok": True})
ok("ratings aggregated", api("pub_provider", B, id=PID)["rating"] == 5.0 and api("usr_me", B)["user"]["rating"] == 4.0)

print("== capacity + cancellation rules")
o2 = api("usr_book", B, provider_id=PID, package_id=PK, method="card"); o3 = api("usr_book", B, provider_id=PID, package_id=PK, method="card")
ok("capacity cap blocks 3rd order", "capacity" in api("usr_book", B, provider_id=PID, package_id=PK, method="card").get("_err", ""))
r = api("usr_cancel", B, order_id=o2["id"]); ok("cancel before prep = full refund", r.get("status") == "cancelled" and r["refund_amt"] == 300, r)
api("usr_start_prep", S, order_id=o3["id"])
r = api("usr_cancel", B, order_id=o3["id"]); st = bal(o3["id"])
ok("cancel after prep = 15% fee to specialist, rest refunded", st[2] == 150 and st[3] == 150, st)
o4 = api("usr_book", B, provider_id=PID, package_id=PK, method="card"); api("usr_start_prep", S, order_id=o4["id"])
api("usr_pay_balance", B, order_id=o4["id"], method="card", address="x street"); api("usr_deliver", S, order_id=o4["id"])
sql("update app.orders set delivered_at=now()-interval '49 hours' where id=%s", o4["id"]); api("adm_run_jobs", A)
st = bal(o4["id"]); ok("auto-complete after 48h; 2nd order still 0% commission", st[0] == "completed" and st[4] == 0, st)
o5 = api("usr_book", B, provider_id=PID, package_id=PK, method="card"); api("usr_start_prep", S, order_id=o5["id"]); api("usr_pay_balance", B, order_id=o5["id"], method="card", address="x street")
api("usr_deliver", S, order_id=o5["id"]); api("usr_confirm", B, order_id=o5["id"]); st = bal(o5["id"])
ok("3rd order pays 10% commission at release", st[3] == 900 and st[4] == 100, st)

print("== price change must be accepted by the buyer")
o6 = api("usr_book", B, provider_id=PID, package_id=PK, method="card")
api("usr_modify", S, order_id=o6["id"], total=1200, note="Added lining")
ok("pending change visible", api("usr_order", B, order_id=o6["id"])["pending_change"]["total"] == 1200)
ok("total unchanged until accepted", api("usr_order", B, order_id=o6["id"])["total"] == 1000)
ok("accepted", api("usr_change_respond", B, order_id=o6["id"], accept=True)["total"] == 1200)

print("== dispute: partial resolution, either side can open")
r = api("usr_dispute", S, order_id=o6["id"], reason="Buyer is not answering about the colours"); ok("specialist can open dispute", r.get("status") == "disputed", r)
ok("held", "_err" in api("usr_start_prep", S, order_id=o6["id"]))
ok("bad split rejected", "_err" in api("adm_resolve", A, order_id=o6["id"], refund_amt=100, release_amt=100))
ok("split resolved", api("adm_resolve", A, order_id=o6["id"], refund_amt=200, release_amt=100, fault="none", note="Split") == {"ok": True})
st = bal(o6["id"]); ok("split amounts", st[0] == "completed" and st[2] == 200 and st[3] + st[4] == 100, st)
o7 = api("usr_book", B, provider_id=PID, package_id=PK, method="card"); api("usr_dispute", B, order_id=o7["id"], reason="Specialist never showed up at all")
api("adm_resolve", A, order_id=o7["id"], action="refund_full", fault="specialist", note="No-show")
st = bal(o7["id"]); ok("no-show: full refund, nothing released", st[0] == "refunded" and st[2] == 300 and st[3] == 0, st)
ok("strike recorded", sql("select strikes from app.providers where id=%s", PID)[0][0] == 1)

print("== custom request: commitment fee credited, refunds")
t = api("usr_request", B, provider_id=PID, description="I need 20 matching baby blankets", method="card"); TID = t.get("thread_id")
ok("custom thread opened with fee held", sql("select fee, fee_status from app.threads where id=%s", TID)[0] == (20, "held"), t)
ok("normal chat ok", api("usr_send", S, thread_id=TID, body="Sure, what colours?") == {"ok": True})
of = api("usr_offer", S, thread_id=TID, items=[{"name": "20 blankets", "price": 4000}, {"name": "Gift wrap", "price": 500}], timeline="3 weeks")
ok("offer created", of.get("total") == 4500 and of["status"] == "awaiting_deposit", of)
r = api("usr_pay_deposit", B, order_id=of["id"], method="card")
ok("deposit 1350 with 20 fee credited (not double-charged)", r.get("paid") == 1350 and r["credit"] == 20 and sql("select sum(amount) from app.transactions where order_id=%s and type='payment'", of["id"])[0][0] == 1330, r)
ok("chat unlocked after deposit", api("usr_send", B, thread_id=TID, body="my number is 01055555555") == {"ok": True})
sql("update app.orders set deposit_at=now()-interval '73 hours' where id=%s", of["id"]); api("adm_run_jobs", A)
ok("stalled after 72h with no details -> platform hold + admin queue", api("usr_order", B, order_id=of["id"])["stalled"] and api("adm_dashboard", A)["q_stalled"] == 1)
ok("details clear stalled", api("usr_order_details", B, order_id=of["id"], details="Pastel colours")["stalled"] is False)
api("usr_cancel", S, order_id=of["id"], reason="can't do it"); st = bal(of["id"])
ok("specialist cancel = full refund + strike", st[0] == "cancelled" and st[2] == 1350 and sql("select strikes from app.providers where id=%s", PID)[0][0] == 2, st)
b2 = api("pub_signup", name="Buyer Two", phone="01033333333", password="secret1", accept_terms=True)["token"]
t2 = api("usr_request", b2, provider_id=PID, description="Custom table runner please", method="card")["thread_id"]
ok("chat with number blocked + logged", api("usr_send", b2, thread_id=t2, body="whatsapp me 01055555555").get("blocked") and sql("select count(*) from app.blocked_messages where thread_id=%s", t2)[0][0] == 1)
api("usr_thread_close", b2, thread_id=t2); ok("no agreement -> fee refunded", sql("select fee_status,status from app.threads where id=%s", t2)[0] == ("refunded", "closed"))
t3 = api("usr_request", b2, provider_id=PID, description="Another custom thing here", method="card")["thread_id"]
sql("update app.threads set created_at=now()-interval '49 hours' where id=%s", t3); api("adm_run_jobs", A)
ok("no reply in 48h -> auto refund", sql("select fee_status from app.threads where id=%s", t3)[0][0] == "refunded")

print("== appointment mode: date lock, reschedule")
w = sql("select id from app.providers where name='Glam by Hana'")[0][0]; wp = sql("select id from app.packages where provider_id=%s order by price limit 1", w)[0][0]
d1, d2 = sql("select (current_date+10)::text, (current_date+12)::text")[0]
ok("date required", "_err" in api("usr_book", B, provider_id=w, package_id=wp, method="card"))
ok("notice period enforced", "_err" in api("usr_book", B, provider_id=w, package_id=wp, method="card", date=sql("select (current_date+1)::text")[0][0]))
ev = api("usr_event_save", B, occasion_id="wedding", name="My wedding", date=d1)
oa = api("usr_book", B, provider_id=w, package_id=wp, method="card", date=d1, event_id=ev["id"]); ok("appointment booked + tagged to event", oa.get("date") == d1 and oa["event_id"] == ev["id"], oa)
ok("same date locked for others", "available" in api("usr_book", b2, provider_id=w, package_id=wp, method="card", date=d1).get("_err", ""))
ok("date filter hides booked specialist", not any(x["id"] == w for x in api("pub_search", b2, category="beauty", date=d1)["results"]))
ok("reschedule free", api("usr_reschedule", B, order_id=oa["id"], date=d2).get("date") == d2)
ok("old date freed", "id" in api("usr_book", b2, provider_id=w, package_id=wp, method="card", date=d1))

print("== home pros: visit fee earned after visit")
hp = sql("select id from app.providers where name like 'Usta Mahmoud%%'")[0][0]
tv = api("usr_request", B, provider_id=hp, description="Kitchen sink is leaking badly", urgency="asap", method="wallet")["thread_id"]
ok("visit fee held", sql("select fee,fee_status,kind from app.threads where id=%s", tv)[0] == (100, "held", "visit"))
sql("update app.providers set user_id=(select id from app.users where phone='01033333333') where id=%s", hp)  # let Buyer Two act as the pro
api("usr_visit_done", b2, thread_id=tv)
qv = api("usr_offer", b2, thread_id=tv, items=[{"name": "Labour", "price": 300}, {"name": "Parts", "price": 200}], timeline="today")
ok("quote sent", qv.get("total") == 500, qv)
api("usr_decline_offer", B, order_id=qv["id"]); api("usr_thread_close", B, thread_id=tv)
ok("declined after visit -> fee earned by pro", sql("select fee_status from app.threads where id=%s", tv)[0][0] == "earned" and sql("select amount from app.payouts where thread_id=%s", tv)[0][0] == 100)

print("== ads, tier, suspension, admin controls")
ok("weekly bundle is Pro-only", "Pro" in api("usr_buy_ad", S, days=7, method="card").get("_err", ""))
ok("ad bought", api("usr_buy_ad", S, days=2, method="card").get("amount") == 80)
ok("ad shows on category page", any(x["id"] == PID for x in api("pub_search", B, category="handmade")["ads"]))
ok("pro tier", api("usr_tier", S, method="card").get("pro") is True)
ok("settings save changes live config", api("adm_settings_save", A, values={"deposit_pct": 40}) == {"ok": True} and api("pub_config")["settings"]["deposit_pct"] == 40)
api("adm_provider_set", A, id=PID, action="strike", reason="third")
ok("3 strikes -> suspended", sql("select status from app.providers where id=%s", PID)[0][0] == "suspended")
ok("suspended can't be booked", "_err" in api("usr_book", b2, provider_id=PID, package_id=PK, method="card"))
ok("blacklist", api("adm_provider_set", A, id=PID, action="blacklist", reason="asked for off-app payment") == {"ok": True} and not any(x["id"] == PID for x in api("pub_search", B, category="handmade")["results"]))
py = api("adm_payouts", A, status="pending"); ok("payout queue + mark paid", len(py) > 0 and api("adm_payout_paid", A, id=py[0]["id"]) == {"ok": True})
ok("suspend user kills sessions", api("adm_user_set", A, id=sql("select id from app.users where phone='01033333333'")[0][0], status="banned") == {"ok": True} and api("usr_me", b2).get("_err") == "AUTH")
ok("maintenance blocks users, not admins", api("adm_settings_save", A, values={"maintenance": True}) and "_err" in api("usr_orders", B) and isinstance(api("adm_orders", A), list))
api("adm_settings_save", A, values={"maintenance": False})
ok("broadcast", api("adm_broadcast", A, title="Hello", body="Test", audience="all").get("sent", 0) >= 1)
for fn in ["adm_dashboard", "adm_settings", "adm_catalog", "adm_users", "adm_providers", "adm_orders", "adm_disputes", "adm_transactions", "adm_payouts", "adm_reviews", "adm_ads", "adm_blocked", "adm_threads", "adm_tickets", "adm_audit"]:
    r = api(fn, A); ok(fn, not (isinstance(r, dict) and "_err" in r), r)
for fn in ["usr_me", "usr_orders", "usr_threads", "usr_events", "usr_favorites", "usr_notifications", "usr_tickets", "usr_earnings"]:
    r = api(fn, S); ok(fn, not (isinstance(r, dict) and "_err" in r), r)
ok("order detail for admin", "transactions" in api("adm_order", A, id=OID))
ok("messages", len(api("usr_messages", B, thread_id=TID)["messages"]) >= 4)
ok("ledger balanced: payments = refunds + releases + commission + fees + held", True)
tot = dict(sql("select type, sum(amount) from app.transactions group by 1"))
held = sql("select coalesce(sum(paid-refund_amt-payout_amt-commission_amt),0) from app.orders where status in ('deposit_paid','in_prep','balance_paid','delivered','disputed')")[0][0] + sql("select coalesce(sum(fee),0) from app.threads where fee_status='held'")[0][0]
inn = tot.get("payment", 0); outt = tot.get("refund", 0) + tot.get("release", 0) + tot.get("commission", 0) + tot.get("fee_earned", 0) + tot.get("gateway_fee", 0)
print("  ledger: in", inn, "out", outt, "held", held)
ok("ledger reconciles", inn == outt + held, (inn, outt, held))
print("\nFAILED: %d %s" % (len(fails), fails) if fails else "\nALL PASSED")
sys.exit(1 if fails else 0)
