#!/usr/bin/env python3
# Seit 29.12.2026 ist take_tester_email von außen gesperrt (Sicherheit). Vor dem Ablauf in Supabase kurz freigeben:
#   grant execute on function public.take_tester_email() to anon;   danach wieder: revoke … from anon;
"""
ImperumTV: internen TestFlight-Tester hinzufügen (App Store Connect API).

  - Ist die Person noch nicht im Team: Einladung mit der Rolle „Kundensupport“, nur für ImperumTV sichtbar.
  - Hat sie die Einladung angenommen: in die interne TestFlight-Gruppe aufnehmen (iPhone und Apple TV).

Die E-Mail kommt nur aus dem GitHub-Secret TESTER_EMAIL und wird nie ausgegeben.
"""
import os
import sys
import urllib.parse

# Nur die Hilfsfunktionen übernehmen (das Skript selbst nicht ausführen)
src = open(os.path.join(os.path.dirname(__file__), "testflight_public.py"), encoding="utf-8").read()
helpers = src.split("\ndef must(")[0] + "\ndef must(" + src.split("\ndef must(")[1].split("\n\n\n")[0] + "\n"
ns = {}
exec(compile(helpers, "helpers", "exec"), ns)
EMAIL = (os.environ.get("TESTER_EMAIL") or "").strip()
if "@" not in EMAIL and os.environ.get("SB_URL"):
    # sonst einmalig aus der Datenbank abholen (wird dabei gelöscht) – so steht die Adresse nie im öffentlichen Protokoll
    import json, urllib.request
    r = urllib.request.Request(os.environ["SB_URL"] + "/rest/v1/rpc/take_tester_email", data=b"{}", method="POST",
                               headers={"apikey": os.environ["SB_KEY"], "Content-Type": "application/json", "User-Agent": "ImperumTV-Workflow/1.0"})
    try:
        EMAIL = (json.loads(urllib.request.urlopen(r, timeout=30).read() or b"null") or "").strip()
    except Exception as ex:
        print("::warning::Abholen fehlgeschlagen: " + type(ex).__name__ + " " + str(getattr(ex, "code", "")), flush=True)
        EMAIL = ""
_fail = ns["fail"]
ns["fail"] = lambda m: _fail(m.replace(EMAIL, "***") if EMAIL else m)   # E-Mail nie ins Protokoll
call, must, note, fail, BUNDLE = ns["call"], ns["must"], ns["note"], ns["fail"], ns["BUNDLE"]
FIRST = os.environ.get("TESTER_FIRST") or "a"
LAST = os.environ.get("TESTER_LAST") or "a"
if "@" not in EMAIL:
    fail("Keine E-Mail für den Tester hinterlegt")
q = urllib.parse.quote

apps = must("GET", f"/v1/apps?filter[bundleId]={q(BUNDLE)}&limit=5", what="App suchen")["data"]
if not apps:
    fail("App nicht gefunden")
app = apps[0]["id"]

users = must("GET", f"/v1/users?filter[username]={q(EMAIL)}&limit=1", what="Team prüfen")["data"]
if not users:
    inv = must("GET", f"/v1/userInvitations?filter[email]={q(EMAIL)}&limit=1", what="Einladungen prüfen")["data"]
    if inv:
        note("Einladung ist schon verschickt, aber noch nicht angenommen. Nach dem Annehmen diesen Ablauf nochmal starten.")
        sys.exit(0)
    must("POST", "/v1/userInvitations", {"data": {
        "type": "userInvitations",
        "attributes": {"email": EMAIL, "firstName": FIRST, "lastName": LAST, "roles": ["CUSTOMER_SUPPORT"],
                       "allAppsVisible": False, "provisioningAllowed": False},
        "relationships": {"visibleApps": {"data": [{"type": "apps", "id": app}]}}}}, what="Einladen")
    note("Einladung ins Team verschickt (Rolle Kundensupport, nur ImperumTV). Nach dem Annehmen diesen Ablauf nochmal starten.")
    sys.exit(0)

# Im Team: in die interne Gruppe aufnehmen
groups = must("GET", f"/v1/apps/{app}/betaGroups?limit=50", what="Gruppen lesen")["data"]
internal = [g for g in groups if g["attributes"].get("isInternalGroup")]
if not internal:
    g = must("POST", "/v1/betaGroups", {"data": {"type": "betaGroups",
        "attributes": {"name": "Intern", "isInternalGroup": True, "hasAccessToAllBuilds": True},
        "relationships": {"app": {"data": {"type": "apps", "id": app}}}}}, what="Interne Gruppe anlegen")["data"]
    internal = [g]
st, data = call("POST", "/v1/betaTesters", {"data": {"type": "betaTesters",
    "attributes": {"email": EMAIL, "firstName": FIRST, "lastName": LAST},
    "relationships": {"betaGroups": {"data": [{"type": "betaGroups", "id": g["id"]} for g in internal]}}}})
if st in (200, 201):
    note("In die interne TestFlight-Gruppe aufgenommen – die Einladung kommt per E-Mail / in der TestFlight-App.")
elif st == 409:
    note("Ist schon interner Tester.")
else:
    errs = "; ".join(x.get("title", "") + ": " + x.get("detail", "") for x in data.get("errors", []))
    fail(f"Tester hinzufügen → HTTP {st}: {errs.replace(EMAIL, '***')}")
