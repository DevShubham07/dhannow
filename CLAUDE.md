# CLAUDE.md: DhanNow

Read this first. It explains what DhanNow is, where the plan lives, what is decided, and how to work in this repo.

**Wireframe (live, reviewable):** https://claude.ai/artifact/9mpCW1pqqzADmTcoVXNCqJ. The same boards are in `docs/wireframes/`. Ask the owner for access to the live link; it is private.

## What this is

DhanNow is a short-term personal loan product: an Android app for borrowers, a staff console, and a public website. It is built by forking the navix_final platform (Spring Boot backend + Next.js) and changing its loan engine to the DhanNow product.

| Rule | Value |
|---|---|
| Tenure | 14 days from the **confirmed** disbursal date; due 23:59 IST on day 14, no holiday shift |
| Upfront deductions | 10% processing fee + 18% GST on the fee + 14 days × 1%/day interest |
| Example | ₹1,000 loan → ₹742 in the bank → repay ₹1,000 on day 14 |
| Repayment | Principal only |
| Late | 2%/day on principal, capped at 30 days |
| Credit ladder | ₹1k → 2k → 3k → 4k → 5k → 7k → 10k. First loan = L1. Up one level only after a full on-time repayment; any lateness = same level |
| Loan extension | **Collections-led only** (no borrower button). +14 days for fee + GST + 14 days interest (₹258 per ₹1,000) plus late charge to date; due = previous due + 14; cap 3 (ADMIN override). Officer offers → Collection Head approves → borrower OTP-confirms in the app → pays in app or officer logs it → Accountant verifies. Borrower sees "Extended n of 3". Extended loans don’t raise the level. Legal/tax sign-off pending |
| Recovery EMI | Built, behind a flag that is **OFF** |
| eNACH (Digio) | Code kept, flags **OFF** |
| Cooling-off | None in v1 |

All money is integer paise. All numbers come from versioned config (`pricing_config`, `product_config`); never hard-code them.

## Where things are

| Path | What |
|---|---|
| `docs/PLAN.md` | **The build plan.** Phases, migrations, APIs, corner cases (CC-01…CC-66), tests, go-live. Source of truth for scope |
| `docs/product/DhanNow_Loan_Engine_Difference.md` | navix vs DhanNow, area by area: what changes in the backend and why |
| `docs/product/*.docx` | DhanNow source documents (KFS policy, sanction letter template, website/policy content). Drafts, pending Legal/Compliance/lender approval |
| `docs/wireframes/` | The app wireframe (rows S–F) plus staff console screens for loan extension (row G): one `*.dc.html` per screen, layout in `canvas.json`. Live, reviewable copy: https://claude.ai/artifact/9mpCW1pqqzADmTcoVXNCqJ (private) |
| `docs/brand/` | Logo |
| `site/` | Public website for dhannow.com (static HTML). Pages are generated from `docs/product/Document (11).docx` by `site/build_pages.py` with `site/page_template.html`; `site/calc.js` is the public loan calculator (`node site/calc.js` runs its self-check) |
| `backend/`, `web/` | navix fork (Phase 0 done). What changed at the fork and the baseline counts: `docs/UPSTREAM.md` |
| `app/` | Flutter app: theme and `Dn*` kit (`lib/core/`, matching `docs/wireframes/ui-kit.html`), every wireframe screen (`lib/features/`), demo server (`lib/core/api/`). `flutter test tool/screens_test.dart` renders every screen to PNG |
| `scripts/` | `run-demo.ps1`: test server on this PC for the phone build (made-up data, OTP `123456`; `-LocalOnly` keeps it off the internet). `demo_journey.py`: walks a loan from sign-up to closure through it, `--approve MOBILE` does the staff steps. CI helpers in `ci/` |
| `infra/` | Terraform (`terraform/modules/stack`, `envs/staging|prod`, not applied), `ENV.md` (every env var and SSM parameter). Go-live checklist: `docs/GO_LIVE.md` |

## Status

1. **Done:** wireframe and UI kit approved (2026-11-01). Phase 0: navix forked, scrubbed for the public repo, all baseline tests green. Phases 1–2 done (2026-11-01; `mvn verify` 1,848 unit and `mvn verify -Pit` 63 integration green): versioned `pricing_config`/`product_config` frozen on each offer and loan, `LoanMath` over a `PricingSnapshot` (₹1,000 → ₹742, repay ₹1,000), app-wide IST `Clock`, credit ladder (`CreditLevelService`, `GET /api/me/credit-level`), JaCoCo + ArchUnit gates. Phase 3 done (2026-11-01; 1,863 unit, 69 integration): `lifecycle_status`/`hold_status`/`repayment_status` on `loan` (V97), `LoanLifecycle` state machine, 5-minute `LoanLifecycleScheduler` under a `scheduler_lock` lease (V98), dispute pause and fraud block. Phase 4 done (2026-11-01; 1,871 unit, 75 integration): `DISBURSAL_CONFIRMATION_PENDING` (V99). The Disbursement Head's UTR mints the loan DISBURSEMENT_PENDING. The Accountant then confirms it (`POST /api/applications/{id}/disbursal/confirm`: day 0 = the confirmed date, then ACTIVE) or returns it. `SeparationOfDutiesGuard` (now in `navix-common`) is enforced with no ADMIN bypass: sanctioner ≠ disburser ≠ confirmer, and payment recorder ≠ verifier (`payment.recorded_by`). Phase 5 done (2026-11-01; 1,889 unit, 78 integration): KFS, sanction letter, loan agreement and schedule PDFs from one `DocumentFacts` (V100 versioned `loan_document`), `AprCalculator` (IRR), KFS acknowledgement before e-sign, offer validity with re-quote (CC-02), `GET /api/loans/{id}/documents`, and the `navix.brand`/`grievance`/`lender` config (prod refuses a placeholder lender). Phase 6a done (2026-11-01; 1,904 unit, 82 integration): `PaymentAllocator` (penal → principal, `payment_allocation`), `idempotency_key` + required `Idempotency-Key` on the borrower's repayment submit, global UTR uniqueness (`DUPLICATE_UTR`), `refund_case` for overpayments and NACH-after-close, closure receipt PDF, v1 BULLET `repayment_schedule` at confirmation (V101–V102), gateway webhook stub behind `payment-gateway` (OFF), and the breakdown money model (prepaid interest shown, never owed). Phase 6b done (2026-11-01; 1,942 unit, 86 integration): collections-led loan extension (V103 `loan_extension`, `payment.purpose`, `loan_due_history`, minimal `balance_adjustment`): officer offers → Head approves → borrower OTP-accepts → pays (app or officer-logged) → only the Accountant’s verification moves the due date (`LoanExtensionLedger.activate`, +14 days, ₹318 for ₹1,000 3 days late, principal untouched), lifetime 30-day late-charge cap, 00:05 IST expiry sweep, `EXTENSION_*` notifications and addendum PDF, `EXTENDED_NO_CHANGE` on the ladder. Phase 6c done, so Phase 6 is done (2026-11-01; 1,957 unit, 91 integration): recovery EMI behind `emi-conversion` (OFF; V104 `emi_conversion`: collections requests, ADMIN-only approval with SoD, borrower OTP-accepts, what is owed is split into 2 or 3 instalments with remainder paise on the last, loan RESTRUCTURED with an EMI schedule version), the report `purpose` guard (`PaymentPurposeGuardTest`, extension income as its own series), `loan.closure_type`, payment reversal (CC-10), refund-case actions, the CC-05 adjustment and OVERDUE instalments. Phase 7 done (2026-11-01; 1,975 unit, 96 integration): complaint tickets `DN-GRV-xxxxx` with working-day SLA dates, `holiday_calendar` and a 15-minute breach sweep (V105), borrower `/api/complaints` and the staff queue `/api/staff/complaints`, disputes (`POST /api/loans/{id}/dispute`, from a `LOAN_DISPUTE` ticket too) that cancel open extension/EMI offers, `balance_adjustment` reason codes, notes and append-only (V106), roles RECOVERY/SUPPORT/FINANCE/COMPLIANCE (COMPLIANCE read-only at the filter) and staff TOTP (V107, `NAVIX_MFA_ENCRYPTION_KEY`), and the backend brand sweep (`BrandGuardTest`). Phase 8 done (2026-11-01; 2,003 unit, 106 integration): app sessions with a 15-minute device-bound access token and rotating 30-day refresh tokens with reuse detection (V108, `/api/auth/borrower/refresh`, `/logout`), devices and FCM tokens (V110, `/api/devices/me`), OTP and limiter state in Postgres (V109), Play Integrity behind `play-integrity` (OFF), PUSH channel behind `push-fcm` (OFF), redirect allowlist `https://dhannow.com/app/cb/`, `JourneyView.stepKey`, guided selfie (`/verify/selfie/frames`) with the staff selfie queue, CORS allowlist and `GET /api/app/config`. Phase 9 done (2026-11-01; 2,009 unit, 149 integration, 911 web vitest): Aadhaar/PAN/account numbers AES-GCM encrypted at rest under a KMS-wrapped data key (`PiiCipher`, V111) with HMAC blind indexes for lookups, staff masking unless `PII_VIEW` (audited in `pii_access_log`), server-generated `DN` customer ids and locked details (CC-24, V112), in-app account deletion and retention purge (CC-45), a small outbox with retries for the schedule/receipt/addendum PDFs and their notifications (V113), new foreign keys (V114), one-time `BootstrapAdminRunner`, no "Act as role" in prod, edge JWT signature check, and the `*IT` classes now run in `-Pit`. Phase 10 and the 10b shared roots done (2026-11-02; see PLAN): `web/` is the staff console only (borrower web and marketing deleted, eslint + `copy-guard.test.ts` keep them out), DHAN NOW brand from `web/src/lib/brand.ts`, cobalt accent, desks for disbursal confirmation, refunds, reversal, extension G1–G4, holds, EMI approvals, complaints, selfie review, credit level, pricing/product maker-checker (`/api/staff/config`), adjustment log, holidays and staff MFA; one `DpdBucket` definition (DUE_TODAY…D90_PLUS + RBI classes) mirrored and parity-tested on the web; fee and upfront interest booked on the confirmation date with a nightly reconciliation check. Phase 10a done (2026-11-02): `docs/brand.json` is the one brand/contacts source for site, web, app and backend (`site/build_brand.py`, `python site/check_all.py`), versioned legal pages, `assetlinks.json`, app return/open/download pages, calculator parity fixture `site/parity/ladder.json`. Phase 11 done (2026-11-02): the app calls the real API (dio, refresh, uploads, guided selfie, Custom Tab hand-offs, app links); 331 tests. Phases 12–13 written (2026-11-02, nothing applied): GitHub workflows for backend, web, app (APK size gate), site, deploys, security, load test; Terraform for staging/prod.
2. **Next:** every plan phase (0–13) is built as code; each phase's Status paragraph in `docs/PLAN.md` lists its deviations and "Not done" items. Open work: the go-live items in `docs/GO_LIVE.md` (lender details, DLT templates, keys, Play signing, Legal sign-offs incl. the APR method), the Phase 10b and 11 "Not done" lists (EXT-18, push, Play Integrity, geolocation), Playwright and emulator e2e, the zod 4 upgrade, and applying the Terraform. Next free migration: V116. The app calls the real API by default (`--dart-define=API_BASE`); `--dart-define=DEMO=true` restores the demo server, its scenario picker and a Demo entry strip on every onboarding gate (`lib/dev/demo_entry.dart`); the APK on the Vercel site is this build for now.

## Decisions already made (do not re-ask)

| Topic | Decision |
|---|---|
| Repo | Monorepo, **public** on GitHub. Navix-derived code is scrubbed of seeded hashes, AWS IDs and default secrets before the first push; CI runs gitleaks |
| Namespace | Java `com.navix.*` / `navix-*` modules and `NAVIX_*` env vars stay; only the user-visible brand changes |
| Web | Static site `dhannow.com` (`site/`) + Android app for borrowers (no borrower web login in v1) + forked staff console at `staff.dhannow.com` |
| Infra | New separate AWS stack (staging + prod) |
| App | Flutter, Android only, minSdk 24, `com.dhannow.app`, English only but ARB/i18n-ready, lightweight (APK under 12 MB per ABI) |
| Auth | OTP + password; Play Integrity replaces captcha for the app; refresh tokens + logout; FCM push |
| Selfie | Guided straight/right/left capture → staff manual review; `LivenessPort` for a later ML/API check |
| Payments | Manual UPI/bank transfer + UTR + screenshot, verified by an accountant; gateway port scaffolded behind a flag |
| Disbursal | Disbursement Head enters the UTR; an Accountant confirms; only then does the loan go ACTIVE and day 0 start |
| On-time | Judged by the bank credit date of the payment (`paid_on`), not the verification time |
| Customer ID | Server-generated (`DN` + sequence). No profile/mobile/email changes at all in v1 |
| Lender of record | From config; prod refuses to boot while it is a placeholder |
| Hardening | Maker-checker everywhere; PII encrypted at rest + masked; no seeded passwords; OTP/limiter state in Postgres |
| Account deletion | In-app request; blocked while a loan is open; regulatory records retained, then purged |

## Design system

app_navix "Monochrome" UI kit (from navix_final `origin/app_navix`) with a **cobalt** accent.

| Token | Value |
|---|---|
| Page | `#F2F3F3` |
| Cards | `#FAFAFA`, 22px radius, soft layered shadow + white top edge |
| Tiles | `#FFFFFF` |
| Ink | `#0B0B0C` |
| Slate | `#4A4D52` |
| Line | `#E5E7E8` |
| Primary | `#1F5BDB` (buttons, progress) |
| Links / pressed | `#1A4BB8` |
| Tint | `#EEF3FF` |
| Success | `#17804F` / `#E3F7EC` |
| Error | `#C62A2F` / `#FDECEC` |
| Warning | `#8A6200` / `#FEF6D8` |

- **Type:** Bebas Neue for page titles and big amounts; Inter for everything else.
- **Shapes:** pill buttons; the active bottom-nav pill is ink.
- **Motion:** rise / growY / pop, turned off under reduced motion. Milestone animations are specified on wireframe board F4.

## How to work here

- **Plan first.** Every change maps to a phase in `docs/PLAN.md`. If something is not in the plan, add it to the plan before coding.
- **Reuse navix.** Reuse navix code wherever DhanNow does not differ; the plan lists what is reused unchanged.
- **Corner cases are tests.** Each `CC-xx` in the plan becomes a test with that name. A phase is done only when its CC tests pass.
- **Money parity.** Website `calc.js`, backend `LoanMath`, KFS/sanction/agreement PDFs and app screens must show identical figures. Tests enforce this.
- **One brand config.** Brand, support and grievance details come from one shared config. Never copy contact details by hand:

  | Item | Value |
  |---|---|
  | Support | 9211331169 / support@dhannow.com |
  | Grievance officer | Dharmendra Rajput, 9211331170, grievance@dhannow.com |

- **No NBFC claims.** Do not write anything about DhanNow being an NBFC. The lender of record is a config value.
- **Copy.** Plain language, sentence case, no "DhanBoost", no salary-day / 25%-of-salary / "pay early to save interest" wording (navix rules that do not apply).
- **Secrets.** Never commit secrets. Configuration comes from SSM `/dhannow/<env>/`. Local runs must not import cloud config.
