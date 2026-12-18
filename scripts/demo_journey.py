"""Walks one loan from sign-up to closure on the test server, through the same API calls the app makes
(app/lib/core/api/http_api.dart), with the staff steps in between. Exits non-zero at the first step that fails.

  python scripts/demo_journey.py [BASE_URL]                 full journey (default https://dhannow-site.vercel.app)
  python scripts/demo_journey.py [BASE_URL] --approve MOBILE   staff steps only: moves that borrower's waiting
                                                               application or payment on, so a phone test needs no console

Run scripts/run-demo.ps1 first. Staff passwords come from .demo/secrets.json. No third-party packages.
"""
import json
import pathlib
import random
import struct
import sys
import urllib.error
import urllib.request
import uuid
import zlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
OTP = "123456"


def _png():
    """A real 8x8 grey PNG: the server parses signature images."""
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data))
    pixels = bytes([0] + [128] * 8) * 8
    return bytes([137]) + b"PNG\r\n" + bytes([26]) + b"\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 8, 8, 8, 0, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(pixels)) + chunk(b"IEND", b"")


PNG = _png()
UA = {"User-Agent": "dhannow-demo-journey", "X-Client": "android", "Accept": "application/json"}

CREDIT_HEAD = "priya.nair@navix.example"
CREDIT_EXEC = "rahul.mehta@navix.example"
CREDIT_EXEC_ID = 2
DISBURSER = "vikram.shah@navix.example"
ACCOUNTANT = "deepa.iyer@navix.example"


class Api:
    def __init__(self, base):
        self.base = base.rstrip("/")
        self.token = None

    def call(self, method, path, body=None, headers=None, ok=True):
        url = path if path.startswith("http") else self.base + path
        data = json.dumps(body).encode() if body is not None else None
        h = {**UA, **(headers or {})}
        if data is not None:
            h["Content-Type"] = "application/json"
        if self.token:
            h["Authorization"] = "Bearer " + self.token
        req = urllib.request.Request(url, data=data, method=method, headers=h)
        try:
            with urllib.request.urlopen(req, timeout=120) as r:
                status, raw = r.status, r.read()
        except urllib.error.HTTPError as e:
            status, raw = e.code, e.read()
        try:
            parsed = json.loads(raw) if raw else None
        except ValueError:
            parsed = raw
        if status >= 300 and ok:
            sys.exit(f"FAILED {method} {path}: HTTP {status}\n{raw[:800].decode(errors='replace')}")
        if isinstance(parsed, dict) and ("success" in parsed or "data" in parsed):
            return parsed.get("data")
        return parsed

    def get(self, path):
        return self.call("GET", path)

    def post(self, path, body=None, headers=None):
        return self.call("POST", path, {} if body is None else body, headers)

    def put(self, path, body):
        return self.call("PUT", path, body)

    def upload(self, app, doc_type):
        """Presign, PUT the bytes to the URL the server gave, and return the key: what `_upload` does."""
        p = self.post(f"/api/applications/{app}/verify/presign-upload", {"docType": doc_type, "fileName": "t.png", "contentType": "image/png"})
        self.put_bytes(p["url"])
        return p["key"]

    @staticmethod
    def put_bytes(url):
        req = urllib.request.Request(url, data=PNG, method="PUT", headers={"Content-Type": "image/png", "User-Agent": UA["User-Agent"]})
        with urllib.request.urlopen(req, timeout=60) as r:
            assert r.status < 300, r.status

    def docs(self, app, doc_type):
        self.post(f"/api/applications/{app}/verify/documents", {"docType": doc_type, "objectKeys": [self.upload(app, doc_type)]})


def step(text):
    print("ok  " + text, flush=True)


def borrower(base, mobile):
    api = Api(base)
    device = {"deviceId": str(uuid.uuid4()), "deviceName": "Journey script", "appVersion": "0.1.0"}
    api.call("POST", "/api/auth/borrower/otp/request", {"mobile": mobile, "deviceId": device["deviceId"]})
    auth = api.call("POST", "/api/auth/borrower/login", {"mobile": mobile, "otp": OTP, **device})
    api.token = auth["token"]
    api.customer_id = auth["customerId"]
    assert auth.get("refreshToken"), "an app session has a refresh token"
    return api


def staff(base, email):
    api = Api(base)
    password = json.loads((ROOT / ".demo" / "secrets.json").read_text())["staffPassword"]
    api.token = api.call("POST", "/api/auth/staff/login", {"email": email, "password": password, "force": True})["token"]
    return api


def made_up_aadhaar():
    """11 random digits plus the Verhoeff check digit the server insists on. Not a real person's number."""
    d = [[0, 1, 2, 3, 4, 5, 6, 7, 8, 9], [1, 2, 3, 4, 0, 6, 7, 8, 9, 5], [2, 3, 4, 0, 1, 7, 8, 9, 5, 6], [3, 4, 0, 1, 2, 8, 9, 5, 6, 7], [4, 0, 1, 2, 3, 9, 5, 6, 7, 8],
         [5, 9, 8, 7, 6, 0, 4, 3, 2, 1], [6, 5, 9, 8, 7, 1, 0, 4, 3, 2], [7, 6, 5, 9, 8, 2, 1, 0, 4, 3], [8, 7, 6, 5, 9, 3, 2, 1, 0, 4], [9, 8, 7, 6, 5, 4, 3, 2, 1, 0]]
    p = [[0, 1, 2, 3, 4, 5, 6, 7, 8, 9], [1, 5, 7, 6, 2, 8, 3, 0, 9, 4], [5, 8, 0, 3, 7, 9, 6, 1, 4, 2], [8, 9, 1, 6, 0, 4, 3, 5, 2, 7],
         [9, 4, 5, 3, 1, 2, 6, 8, 7, 0], [4, 2, 8, 6, 5, 7, 3, 9, 0, 1], [2, 7, 9, 3, 8, 0, 6, 4, 1, 5], [7, 0, 4, 6, 9, 1, 3, 2, 5, 8]]
    inv = [0, 4, 3, 2, 1, 5, 6, 7, 8, 9]
    body = f"{random.randint(2, 9)}{random.randint(10**9, 10**10 - 1)}"
    c = 0
    for i, ch in enumerate(reversed(body)):
        c = d[c][p[(i + 1) % 8][int(ch)]]
    return body + str(inv[c])


def sign_up(api, mobile):
    pan = "".join(random.choices("ABCDEFGHJKLMNPQRSTUVWXYZ", k=3)) + "P" + "T" + f"{random.randint(1000, 9999)}" + "Z"
    aadhaar = made_up_aadhaar()
    account = f"{random.randint(10**11, 10**12 - 1)}"
    app = api.post("/api/applications", {"customerId": api.customer_id})["id"]
    a = f"/api/applications/{app}"
    api.put(f"{a}/profile", {"pan": pan, "mobile": mobile, "termsVersion": "1", "pepDeclared": True})
    api.post(f"{a}/journey/OTP")
    api.post("/api/auth/borrower/set-password", {"password": "Test-123"})
    api.post(f"{a}/journey/SET_PASSWORD")
    api.put(f"{a}/profile", {"employmentStatus": "SALARIED"})
    api.post(f"{a}/journey/EMPLOYMENT")
    salary = 5000000
    api.put(f"{a}/profile", {"employer": "Test Company", "monthlySalaryPaise": salary})
    api.post(f"{a}/journey/EMPLOYER")
    work = f"t{mobile}@testcompany.example"
    api.put(f"{a}/profile", {"email": f"p{mobile}@gmail.example"})
    api.post(f"{a}/verify/email/otp")
    api.post(f"{a}/verify/email/otp/confirm", {"otp": OTP})
    api.put(f"{a}/profile", {"officialEmail": work})
    api.post(f"{a}/verify/official-email/otp")
    api.post(f"{a}/verify/official-email/otp/confirm", {"otp": OTP})
    api.post(f"{a}/journey/EMAIL")
    api.put(f"{a}/profile", {"salaryBank": "Test Bank", "salaryAccountNumber": account, "salaryIfsc": "HDFC0001234", "salaryAccountMobile": mobile})
    api.docs(app, "BANK_STATEMENT")
    api.post(f"{a}/journey/BANK")
    api.post(f"{a}/verify/salary", {"monthlySalaryPaise": salary, "slipObjectKeys": [api.upload(app, "SALARY_SLIP")]})
    api.post(f"{a}/journey/PAYSLIPS")
    api.put(f"{a}/profile", {"aadhaar": aadhaar})
    api.docs(app, "AADHAAR_CARD_FRONT")
    api.docs(app, "AADHAAR_CARD_BACK")
    api.post(f"{a}/journey/AADHAAR")
    api.docs(app, "PAN_CARD_FRONT")
    api.docs(app, "PAN_CARD_BACK")
    api.post(f"{a}/journey/PAN_CARD")
    step(f"signed up with OTP {OTP}, details and documents saved (application {app})")

    api.put(f"{a}/profile", {"dob": "1995-01-15"})
    api.post(f"{a}/verify/agreement", {"versions": [{"key": k, "version": 1} for k in ("terms", "consent", "privacy")]})
    api.post(f"{a}/verify/bureau-consent/otp")
    api.post(f"{a}/verify/bureau-consent", {"otp": OTP, "consentText": "I authorise DhanNow and its lending partner to fetch my credit report from a credit bureau to assess this application."})
    api.post(f"{a}/verify/pan", {"pan": pan})
    api.post(f"{a}/verify/email", {"officialEmail": work})
    bureau = api.post(f"{a}/verify/bureau", {"otp": OTP})
    assert bureau["status"] == "PASS", bureau
    api.post(f"{a}/verify/employment")
    api.post(f"{a}/journey/CONSENT")
    status = api.post(f"{a}/submit-kyc")["status"]
    assert status == "KYC_PENDING", status
    api.post(f"{a}/journey/SUBMITTED")
    step("consent given, PAN and bureau checks answered by the stand-in, sent for review")
    return app


def approve_application(base, app):
    a = f"/api/applications/{app}"
    head = staff(base, CREDIT_HEAD)
    status = head.get(a)["status"]
    if status == "KYC_PENDING":
        status = head.post(f"{a}/assign", {"executiveId": CREDIT_EXEC_ID})["status"]
    assert status == "CREDIT_EXEC_PENDING", status
    status = staff(base, CREDIT_EXEC).post(f"{a}/sanction", {"sanctionedAmountPaise": 100000, "salaryCreditDay": 28})["status"]
    assert status == "SANCTIONED", status
    step("staff approved the application: Credit Head assigned it, Credit Executive sanctioned it")


def take_offer(api, app, mobile):
    a = f"/api/applications/{app}"
    quotes = api.get(f"{a}/offer/quotes")
    q = next(x for x in quotes if x["principalPaise"] == 100000)
    assert (q["netDisbursedPaise"], q["totalRepayablePaise"]) == (74200, 100000), q  # the product rule, from the server's own frozen pricing
    step("offer shows Rs 1,000 -> Rs 742 in the bank")
    api.post(f"{a}/offer/amount", {"amountPaise": 100000})
    api.post(f"{a}/offer/kfs")
    api.post(f"{a}/offer/kfs/ack")
    api.post(f"{a}/verify/agreement", {"versions": [{"key": k, "version": 1} for k in ("terms", "consent", "privacy", "kfs-policy")]})
    step("KFS issued and accepted")

    # DigiLocker: the server hands over a page, the app comes back and polls.
    d = api.post(f"{a}/verify/digilocker/init", {"redirectUrl": "https://dhannow.com/app/cb/digilocker"})
    assert d["derived"]["url"], d
    assert api.get(f"{a}/verify/digilocker/status")["derived"]["completed"] is True
    done = api.post(f"{a}/verify/digilocker/complete")
    assert done["status"] != "FAIL", done
    api.post(f"{a}/journey/OFFER_DIGILOCKER")
    step(f"DigiLocker stand-in done ({done['status']})")

    frames = [api.upload(app, "SELFIE") for _ in range(3)]
    selfie = api.post(f"{a}/verify/selfie/frames", {"straightKey": frames[0], "rightKey": frames[1], "leftKey": frames[2]})
    api.post(f"{a}/journey/OFFER_SELFIE")
    step(f"three selfie frames uploaded ({selfie['status']})")

    api.put(f"{a}/profile", {"address": "1 Test Road, Gurugram, Haryana 122001"})
    api.post(f"{a}/verify/address", {"manualAddress": "1 Test Road, Gurugram, Haryana 122001"})
    api.post(f"{a}/journey/OFFER_ADDRESS")
    refs = [("Test Parent", "PARENT"), ("Test Friend", "FRIEND")]
    api.post(f"{a}/offer/references", {"references": [{"fullName": n, "mobile": f"9{random.randint(10**8, 10**9 - 1)}", "relation": r} for n, r in refs]})
    step("address and references saved")

    # Mock e-sign gives no URL, so the app offers signing by drawing.
    api.post(f"{a}/offer/sanction-letter")
    init = api.post(f"{a}/offer/esign/init", {"successRedirectUrl": "https://dhannow.com/app/cb/esign?outcome=success", "failureRedirectUrl": "https://dhannow.com/app/cb/esign?outcome=failure"})
    assert init["derived"].get("url") is None or init["derived"].get("fallback") in (True, None), init
    import base64
    signed = api.post(f"{a}/offer/esign", {"signatureDataUrl": "data:image/png;base64," + base64.b64encode(PNG).decode()})
    assert signed["status"] == "PASS", signed
    step("sanction letter signed by drawing")

    v = api.get(f"{a}/offer/disbursal-account")
    after = api.post(f"{a}/offer/disbursal-account", {"accountNumber": v["accountNumber"], "ifsc": v["ifsc"], "holderName": v["holderName"], "bank": v.get("bank"), "useBankProof": False})
    step(f"bank account confirmed, application is {after['status']}")


def pay_out(base, app, mobile):
    a = f"/api/applications/{app}"
    review = staff(base, CREDIT_HEAD)
    for row in review.get("/api/staff/selfie-reviews") or []:
        if row.get("applicationId") == app:
            review.post(f"/api/staff/selfie-reviews/{app}/approve", {"note": "Test server"})
            step("staff approved the selfie")
    utr = f"TESTUTR{random.randint(10**9, 10**10 - 1)}"
    status = staff(base, DISBURSER).post(f"{a}/disbursement-decision", {"decision": True, "txnRef": utr})["status"]
    assert status == "DISBURSAL_CONFIRMATION_PENDING", status
    status = staff(base, ACCOUNTANT).post(f"{a}/disbursal/confirm")["status"]
    assert status == "ACTIVE", status
    step(f"Disbursement Head entered UTR {utr}, Accountant confirmed: loan ACTIVE")


def repay(api, base, app):
    loan = api.get(f"/api/applications/{app}")["loanId"]
    view = api.get(f"/api/loan/{loan}")
    assert view["principalPaise"] == 100000, view
    owed = api.get(f"/api/loan/{loan}/outstanding")
    settings = api.get("/api/payment-settings")
    assert settings["upiId"] == "dhannow-test@upi", settings
    step(f"app shows loan {loan}, due {view['dueDate']}; pay-to is the test account")

    p = api.post("/api/storage/presign-upload", {"category": "REPAYMENT_PROOF", "filename": "t.png", "contentType": "image/png"})
    api.put_bytes(p["url"])
    from datetime import datetime, timedelta, timezone
    today = (datetime.now(timezone.utc) + timedelta(hours=5, minutes=30)).date().isoformat()
    assert owed["outstandingPaise"] == 100000, owed
    pay = api.post(f"/api/loan/{loan}/repayments", {"amountPaise": owed["outstandingPaise"], "method": "UPI", "txnRef": f"TESTPAY{random.randint(10**9, 10**10 - 1)}", "paidOn": today, "purpose": "REPAYMENT", "proofUrl": p["key"]}, {"Idempotency-Key": str(uuid.uuid4())})
    step("repayment submitted with UTR and screenshot")
    staff(base, ACCOUNTANT).post(f"/api/loan/{loan}/repayments/{pay['id']}/verify")
    assert api.get(f"/api/loan/{loan}")["status"] == "CLOSED"
    level = api.get("/api/me/credit-level")
    assert level["level"] == 2 and level["maxPaise"] == 200000, level
    step("Accountant verified: loan CLOSED, credit level L2 (Rs 2,000)")
    docs = api.get(f"/api/loans/{loan}/documents")
    url = api.get(f"/api/loans/{loan}/documents/{docs[0]['id']}/url")["url"]
    req = urllib.request.Request(url, headers={"User-Agent": UA["User-Agent"]})
    with urllib.request.urlopen(req, timeout=60) as r:
        assert r.status == 200 and r.read(4) == b"%PDF"
    step(f"{len(docs)} loan documents listed; {docs[0]['type']} opens as a real PDF")


def approve_for(base, mobile):
    """Moves one borrower's newest application on by a stage, as staff would."""
    head = staff(base, CREDIT_HEAD)
    rows = [r for status in ("KYC_PENDING", "CREDIT_EXEC_PENDING", "DISBURSEMENT_PENDING", "ACTIVE", "OVERDUE")
            for r in head.get(f"/api/applications?status={status}&q={mobile}")]
    if not rows:
        sys.exit(f"Nothing is waiting on staff for {mobile}")
    app = rows[0]["id"]
    status = rows[0]["status"]
    print(f"application {app} is {status}")
    if status in ("KYC_PENDING", "CREDIT_EXEC_PENDING"):
        approve_application(base, app)
    elif status == "DISBURSEMENT_PENDING":
        pay_out(base, app, mobile)
    elif status in ("ACTIVE", "OVERDUE"):
        loan = head.get(f"/api/applications/{app}")["loanId"]
        accountant = staff(base, ACCOUNTANT)
        pending = [p for p in accountant.get(f"/api/loan/{loan}/repayments") if p["status"] == "PENDING_VERIFICATION"]
        for p in pending:
            accountant.post(f"/api/loan/{loan}/repayments/{p['id']}/verify")
            step(f"verified payment {p['id']}")
        if not pending:
            print("no payment waiting for verification")
    else:
        print("nothing for staff to do at this stage")


def main(argv):
    args = [a for a in argv[1:] if a != "--approve"]
    base = args[0] if args and args[0].startswith("http") else "https://dhannow-site.vercel.app"
    if "--approve" in argv:
        approve_for(base, args[-1])
        return
    config = Api(base).get("/api/app/config")
    assert config["flags"]["onboarding-paused"] is False, "run scripts/run-demo.ps1 first"
    step(f"app config reachable at {base}")
    mobile = f"9{random.randint(10**8, 10**9 - 1)}"
    api = borrower(base, mobile)
    app = sign_up(api, mobile)
    approve_application(base, app)
    take_offer(api, app, mobile)
    pay_out(base, app, mobile)
    repay(api, base, app)
    print(f"\nPASS: whole journey for {mobile} on {base}")


if __name__ == "__main__":
    main(sys.argv)
