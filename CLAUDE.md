# Cuts-Salon — Salon SaaS

Multi-tenant salon management SaaS. Each salon runs on its own Firebase project (Firestore + Firebase Auth) — there is no shared server. Read this before making changes to how the app talks to Firebase — it applies to any AI agent working in this repo, not just this session.

## Project shape

- `mobile/` — Flutter app (salon staff/owner client), deployed to Vercel as a web build. This is the entire app; there is no separate backend service.
- `mobile/lib/firebase/` — everything Firebase-specific: `salon_directory.dart` (the list of provisioned salons and their Firebase project config), `salon_auth.dart` (multi-project sign-in), `login_directory.dart` (fast email -> salonId lookup against `salon-saas-87b6a`, see Multi-tenancy model below), `salon_firestore.dart` (all Firestore reads/writes), `firestore_models.dart` (Firestore document <-> app model conversions), `firestore_app_data.dart` (assembles one salon's full `AppData` snapshot).
- `mobile/lib/data/app_data_provider.dart` — the single source of truth for app state (`AppDataNotifier`). Every mutation (create bill, clock in, confirm a payment request, etc.) lives here as a method that validates input and calls into `SalonFirestore`.
- `website/` — the public marketing site (React + three.js + GSAP, Vite; dev server is the `website` entry in `.claude/launch.json`, port 5190). Static, talks to no salon's Firebase. Its screenshots come from the test salon only; see `website/README.md`. **Hosted on Firebase Hosting in `salon-saas-87b6a`** (https://stylux.infernos.co.in, also salon-saas-87b6a.web.app; first deployed 2026-10-15): from `website/`, `npm run build` then `firebase deploy --only hosting --project salon-saas-87b6a`. Always `--only hosting` there: the same project's rules, storage and functions are deployed from elsewhere (see the login directory and QR code sections).
- `mobile/firestore.rules` / `mobile/firestore.indexes.json` — deployed per-project via `firebase deploy --only firestore:rules,firestore:indexes --project <salonId>`.

## Hard rule: business logic and its trust boundary

There is no trusted server here — the Flutter client talks to Firestore directly, so **Firestore Security Rules are the only real access-control boundary**, not the Dart code. Every rule in `firestore.rules` is deliberately commented with what REST-era behavior it's preserving (e.g. the deactivated-employee bypass fix, owner-only writes, immutable bills). When adding a new collection or mutation:

- **Business logic (price resolution, commission %, GST, stock checks) lives in `AppDataNotifier`**, validated client-side before the Firestore write — see `createBill` in `app_data_provider.dart` for the pattern (resolve everything against the already-loaded `AppData` snapshot, fail fast with a clear exception before touching Firestore).
- **Every new collection needs an explicit rule in `firestore.rules`.** Firestore's default is deny-all; forgetting a rule doesn't silently work, it silently 403s — but a rule that's too permissive is a real data leak, since nothing else is checking. Match the authorization shape of the corresponding REST-era route if one existed (the existing rules comment on which route they mirror). **Editing `firestore.rules` is only half the change — deploy it (see Deployment below), or the new collection 403s in production while working fine in the repo.**
- Firestore rules gate *documents*, not fields — there's no per-field redaction. If a field shouldn't be visible to everyone who can read a document, give it its own document with its own rule. That's why **pay lives in `employeePay/{uid}`** (`baseSalary`, `serviceCommissionPct`, `productCommissionPct`; owner and that employee only), not on `employees/{uid}`, which all staff read. Never write pay fields back onto `employees/{uid}`: `SalonFirestore.writeEmployeeProfile` / `updateEmployee` split them out, and `listEmployeesWithPay` merges them back for the app.
- Older roster docs may still carry pay. The owner's app moves it to `employeePay` and removes it from the roster doc on every load where it finds any (`moveLegacyPay`, called from `loadAppData`). Until then the app reads the old fields (`mergePay` in `firestore_models.dart`), so nothing breaks in between.
- Rules only check *who* can write, not that the math is correct. Since staff can no longer write bills, commissions, payments, stock, targets or the invoice counter (all owner-only in the rules), only the owner's own client could write inconsistent values. If that ever needs closing, the fix is moving bill/commission creation into a Cloud Function that validates and writes with elevated privileges, not relaxing the rules.
- **Staff see only their own per-person records** (salary slips, commissions, attendance, sales targets, payment requests): the rules check `employeeId` / `requestedBy` against the caller, so every staff query on those collections **must** filter by the caller's own uid (`selfId` in `loadAppData`) or the whole query is refused. Staff still read the roster, clients, bills, catalog and settings.
- **Deletes are closed** on everything except `expenses` — archive / deactivate instead. An owner cannot deactivate or demote their own `employees/{uid}` (it would lock the salon out); `updateEmployee` refuses it too.
- Owner-only mutations in `AppDataNotifier` call `_requireOwner()` first — only for a clear error message; the rules are the real gate. A deactivated account is signed out at login with a clear message (`auth_provider.dart`).
- **Test rule changes in the emulator before deploying:** `cd mobile/rules-test && npm install && npm test` (local Firestore emulator, demo project, never a real salon; needs Java). Add a case there for every rule you change.

## Multi-tenancy model

- **One Firebase project per salon** — Firestore quotas and Firebase Auth are both per-project, so one salon's usage/users can never affect another's. `mobile/lib/firebase/salon_directory.dart` is the list of provisioned salons (`salonId` -> `FirebaseOptions`).
- **Login has a fast path and a fallback.** Firebase Auth has no cross-project "which project does this email belong to" lookup the way a global `User.email` column used to provide. `login_directory.dart` points at the `salon-saas-87b6a` Firebase project (`directoryConfigured = true`), which holds just `emailDirectory/{email} -> { salonId }` (no passwords, no salon data — see that file's comments and `mobile/firebase-directory.rules` for why unauthenticated `get` is safe there but `write` never is) so `SalonAuth.signIn` can go straight to the right project. Whenever that lookup can't be used — email not in it, lookup fails, directory project unreachable — signIn() falls back to trying every project in `salonFirebaseConfigs` in turn, same as before this existed. Either way, every employee of a listed salon can sign in the moment their account exists in that salon's project.
- An employee document's Firestore ID *is* their Firebase Auth UID (`employees/{uid}`) — this is what lets `firestore.rules` check "is this my own record" with a direct `get()` instead of a query (rules can't run arbitrary queries).
- Firebase web config values (apiKey, appId, etc.) are not secrets by design — see the comment in `salon_directory.dart`. The real access boundary is Firestore Security Rules + Firebase Auth.

## Plans: Basic, Full and add-ons

One app, two plans. **Full** is everything. **Basic** is billing, who did what,
and daily / monthly totals; any part of Full can be added to it alone.

- `salonPlans/{salonId}` `{plan: 'BASIC'|'FULL', extras: ['products', ...]}` in
  the **shared** `salon-saas-87b6a` project (rule in
  `mobile/firebase-directory.rules`: anyone may `get` one, only the operator
  writes). Set from the operator dashboard (Edit salon > Plan). No doc, or
  anything that isn't plainly BASIC, reads as Full. Read once per load
  (`firebase/salon_plan_store.dart`); if it can't be read, the last plan that
  device saw, else Full.
- The add-ons are `SalonFeature` (`lib/data/salon_plan.dart`). **A new screen
  that isn't billing, services or team names belongs to one of them**: check
  `state.plan.has(...)` (`watchPlan(ref)` in menus). A new add-on also goes in
  `operator-dashboard/src/utils/plan.js` (a test compares the two; that
  folder is git-ignored, so CI skips it).
- **When the plan ends:** the doc may carry `paidUntil` ("YYYY-MM-DD"), sent by
  the dashboard on Record payment and Edit salon (`sharePlan.js`, apart from the
  payment itself, so a refusal never loses one). Never put the fee there: the
  doc is publicly readable. **Your plan** (`your_plan_page.dart`; Profile, and
  the menu names the plan) shows days left, what is included and what can be
  added, each a WhatsApp message to us. From 30 days before, the owner's bell
  and Home say so. It is a notice only: nothing stops when a plan ends, and the
  page says that, so change its words if that ever changes. Staff never get the
  date (`withoutEnd` in `loadAppData`).
- **It hides screens; it is not security.** The salon's own rules don't know
  the plan. Nothing is deleted on a change of plan: turning a part back on
  shows its old data. `loadAppData` leaves switched-off products, packages,
  offers and "pay not set" out of `AppData`, so nothing can show them.
- **A bill needs no client on Basic**, even with Clients or Appointments added
  (`customerId: ''`, `customerName: 'Walk-in'`, `Bill.isWalkIn`): lists show
  who did it and what instead. One can still be added, and must be when money
  is left to pay. Full always asks for one.
  Anything new that uses a bill's `customerId` must allow `''`. The rollups
  count these in `walkIns`, so Reports' "Came back" leaves them out.
- **On Basic, New Bill asks who did it and Cash or UPI**, every time (nothing
  is picked for you, except the only person there is): a cash bill left on UPI
  makes End of day wrong. Full asks who did it too, but starts on UPI; both
  start afresh after every bill.
- **Basic bills on a simple till** (`simple_till.dart`, `_simple(state)` in the
  billing tab): who did it, services as big buttons, Cash or UPI, Save bill. It
  never lists a long menu whole (asked 2026-12-24, too much scrolling): the
  popular ones, one category ("More services"), or a search. Side by side from
  740px of content, upright tablets too. It is only a layout: the bill, its
  sums and saving stay in `OwnerBillingTab`, so never add money rules there.
  Each line on the bill is the full form's own (`_billLines`: "by amit" to share
  or change who did it, Add again, the price pencil), with Discount, Split or
  later and Client as links under them: there is no More options page any more
  (asked 2026-12-26). Editing a bill still uses the full form. Who did it is
  cleared after every bill.
  On a phone the bill is a slim bar (total, Cash, UPI, Save) so the services stay
  in view for the next one; tapping it opens the whole bill (`bar` in
  `SimpleTill`; asked 2026-12-26). Staff are equal tiles by first name.
  An All / Gents / Ladies choice (`tillSide`, only when some service is marked
  for a side) narrows all of it; unmarked services are on both sides.
- **PIN lock = a billing device** (`widgets/totals_lock.dart`; Basic, owner's
  login only): 4 numbers for a shop device where staff bill on the owner's
  login. Locked: Home's takings and last 7 days, End of day, Staff work, Team,
  Reports, Payroll. Open: billing, History's list, dues, Services, logging an
  expense. Kept **on that device only**, so the owner's phone stays open. The
  PIN opens things for 2 minutes. In Profile it is a switch: the first time on
  asks for a PIN, after that on is one tap (`.off` beside the kept PIN); off,
  or a new PIN (tap the row, or Forgot PIN), takes the **owner's account
  password** (`checkPasswordProvider`; asked 2026-12-26). Any
  new screen with a salon or per-person total must check
  `totalsHiddenProvider`. It hides screens; it is not security.
- **End of day** (asked 2026-12-26) is a menu item, not a Billing tab: Daily
  closing under Basic's name, always there for the owner, led by what is left
  after expenses. The owner types **one expense total per day**
  (`DayExpensesCard`): one doc a day, `expenses/day_YYYY-MM-DD` (`dayExpenseId`),
  so typing it again corrects it. With the `expenses` add-on they list each one
  instead (its page, and "+ Expense" in this header), never both ways.
- **Staff work** (`staff_work_page.dart`) is Basic's answer to Reports: today
  and this week from the loaded bills, this and last month from that month's `monthlyStats`
  doc (one read). It has a tab when Clients or Appointments leaves a slot
  free, else a menu item; Full doesn't show it.
- Old stylists' logins are not narrowed by the plan, only the owner's and the
  front desk's. Automatic WhatsApp messages are sent by the server, which
  doesn't know the plan: switch them off on the WhatsApp page before taking
  that add-on away.
- **Deploy order:** the directory rule (from a scratch folder, see "The login
  directory"), then the app. An app with this code and no rule is just Full.
  The rule is live since 2026-12-26 (additive).

## WhatsApp messages (Cloud Functions)

`mobile/functions/` holds the only server-side code: Cloud Functions that
send a salon's bill receipts, birthday wishes and come-back reminders from
that salon's own WhatsApp Business number (Meta WhatsApp Cloud API). Setup,
template wording and troubleshooting: `mobile/functions/whatsapp.md`.

- **Opt-in per salon.** Functions are deployed only to salons that use
  WhatsApp (`firebase deploy --only functions --project <salonId>`, which
  needs the Blaze plan and that salon's `WHATSAPP_TOKEN` secret), and they do
  nothing unless the owner's `settings/main.whatsappEnabled` switch is on and
  the client has `whatsappOptIn: true`. Never run a bare `firebase deploy`
  from `mobile/`: it would try to deploy functions to a salon that has no
  token.
- **The Meta access token is a Secret Manager secret in each salon's own
  project**, never in Firestore, the app, the operator registry or git.
  Non-secret per-salon values (Phone number ID) go in
  `mobile/functions/.env.<salonId>`.
- The app never calls Meta. The owner's test buttons write
  `whatsappRequests` docs that the function answers. Sends are recorded in
  `whatsappLog` (owner-readable, never client-writable, because a fake
  entry would suppress a real send).
- Customer `birthday` is `"MM-DD"` (no year; helpers in
  `mobile/lib/data/birthday.dart`). The daily function matches on that
  exact string.
- What gets sent: the bill right after it is created (`whatsappBillReceipt`,
  Firestore trigger on `bills/{id}`), birthday wishes and a come-back
  reminder 21 days after the last visit (`whatsappDaily`, 10:00 IST,
  Cloud Scheduler). Templates `bill_receipt` (Utility), `birthday_wish` and
  `visit_reminder` (Marketing) must be approved in that salon's WhatsApp
  Manager; their names/language/reminder days are in `functions/.env`
  (defaults, deliberately committed - no secrets) and can be overridden per
  salon in `functions/.env.<salonId>`.
- **Set-up flag:** `whatsappSetup/status { ready: true }`, written by hand in
  the Console when a salon's WhatsApp is configured (step 7 in
  `whatsapp.md`); rules make it readable by staff, writable by nobody. Until
  it's set, Settings shows a "not set up - WhatsApp us / Email us" card
  (contact details in `lib/data/support_contact.dart`) instead of the switch,
  and the bill screen never claims a WhatsApp send.
- In the app: customers have a birthday picker and an "OK to send WhatsApp
  messages" checkbox (Add Customer, and "Birthday & WhatsApp" on a client);
  "Bill Generated" says whether the bill is going out on WhatsApp
  (`widgets/bill_whatsapp_note.dart`).
- **Menu > WhatsApp** (`owner_whatsapp_page.dart`, owner only; Settings >
  Business has a link to it): the master switch, then each message as its
  own row with a switch, opening a page with its timing, an example of the
  message, sends per month (from `monthlyStats.wa`) and its recent
  `whatsappLog` entries with plain-words failure reasons. Per-message
  settings live on `settings/main`: `whatsappBillOn`,
  `whatsappBirthdayOn`, `whatsappBirthdayDaysBefore` (0/1),
  `whatsappReminderOn`, `whatsappReminderDays` (7-120). Absent = all on,
  on the day, 21 days (`whatsapp_core.taskSettings`, which the functions
  use and clamp). Changing the reminder days needs the functions deployed
  with this code; until then the salon keeps sending at 21. One task's
  message list needs the `whatsappLog (kind, createdAt)` index in
  `firestore.indexes.json` - deploy indexes to every salon.
- **Per-service reminder gaps:** a service may carry `reminderDays`
  (7-120, set in Add/Edit Service; blank = the salon default above).
  `createBill` writes `customers/{id}.reminderDueOn` ("YYYY-MM-DD") from
  the earliest gap among the bill's services, or deletes it when none has
  one. The daily function sends to `reminderDueOn == today`, and the
  general N-days rule skips clients that carry a `reminderDueOn`. Both use
  the same `reminder_{customerId}_{visitDay}` log key, so nobody gets two.
  A changed gap applies from the next bill.
- **A client's own reminders** ("haircut every 20 days, beard every 5";
  client page > Reminders, owner and front desk): `customers/{id}.serviceReminders`
  `{serviceId: {name, days, last, before}}`, 1-365 days, no rules change
  (`lib/data/client_reminders.dart`). They fall due **the day before**
  (`remindOn`; an every-day one on its day), also for the automatic message.
  They replace the 21-day mark for that
  client everywhere: `followUpDays` is the one number behind the bell, the
  client list and Reports. A bill restarts only the services on it, by exact
  service (a combo service doesn't restart "Haircut"); cancelling it puts
  `last` back from `before`. They win over the service's own gap, and set
  `reminderDueOn` to the next one due. The automatic message still goes at
  most once per visit (the log key), so if a client skips the beard, the
  haircut shows as due in the app but sends nothing by itself.
- **Birthday wishes are logged per birthday date**
  (`birthday_{customerId}_{YYYY-MM-DD}`, `core.birthdayLogKey`), so a
  corrected birthday - or one set to today to try the message - is still
  wished on the real date. Until 2026-11-02 the key was per year
  (`birthday_{customerId}_{YYYY}`), which silently skipped those; the fix
  is deployed to `test-salon-ee06a` (2026-11-02).
- Unit tests for the pure helpers: `cd mobile/functions && npm test`.
- First functions deploy to a new project often fails for two functions
  with an Eventarc permission error - wait 3-5 minutes and deploy again.
- Currently deployed to: `test-salon-ee06a` only (test salon, Meta test number; deployed 2026-10-14).

## QR codes (shared Storage + Cloud Function)

The owner adds a payment QR and a Google review QR in Profile; Home's
header has a button for each that shows it full screen for a client.

- Images live in the **shared** `salon-saas-87b6a` Storage at
  `salonQr/{salonId}/{payment|review}.jpg`, shrunk on the phone first
  (`lib/data/qr_image.dart`: cut down to the QR itself when `findQr` finds
  one, else kept whole; max 800px JPEG, under 250 KB). Their URLs are
  saved in that salon's own `settings/main` (`paymentQrUrl`,
  `reviewQrUrl`).
- **Uploads only go through the `uploadSalonQr` function**
  (`directory-project/functions/index.js`), never straight to Storage:
  owners sign in to their own salon project, so salon-saas Storage rules
  can't identify them, and open writes would let anyone swap a salon's
  payment QR. The function verifies the owner's ID token against the
  salon's project and reads their `employees/{uid}` (role OWNER, active)
  with that token. `directory-project/storage.rules` = public read, no
  client writes.
- `directory-project/` is the deploy folder for salon-saas-87b6a only
  (`firebase deploy --only functions,storage --project salon-saas-87b6a`
  from it; needs Blaze). Each salon must be in `ALLOWED_SALON_IDS` in
  `directory-project/functions/.env`, or its owner's upload is refused.

## Attendance (QR punch)

- **The QR is hidden since 2026-12-28** (`kAttendanceQrOn = false` in
  `data/attendance_qr.dart`): no one but the owner clocks in; the owner marks
  everyone in Team > Attendance (Present / Late / Absent / leave, no hours).
  The front desk sees that mark (`inTodayPill`). Rules, scanner and QR page are
  kept, so everything below about the QR is true again once that is `true`.
- **Staff clock in/out only by scanning the owner's rotating QR.** The
  owner opens Team > Attendance > "Show attendance QR for staff"
  (`attendance_qr_page.dart`), which writes a new random code to
  `attendanceQr/{branchId}` every 30s (`attendanceQrRotation`) and keeps the
  screen awake. Staff tap Clock in / Clock out, which opens a camera-only
  scanner (`widgets/attendance_qr_scanner.dart`, no gallery upload) and
  sends the code with the punch (`clockInQrToken` / `clockInQrBranchId`).
- **The rules are the real check:** staff cannot read `attendanceQr`, and a
  staff punch is refused unless it carries that branch's current code (or
  the one just replaced) within 45s of issue (server time). The owner's own
  punch needs no QR. Keep the 45s in `firestore.rules` above the 30s in
  `data/attendance_qr.dart`.
- **No punch location any more** (removed 2026-10-16): no GPS, no geolocator
  package, no location permissions; rules refuse location fields on a punch.
- **A shift belongs to the day it started.** Clock-out closes whichever shift
  is still open, today's or one that started yesterday (night shifts). A
  shift open longer than 16h (`maxShiftLength`, `data/attendance_shift.dart`)
  counts as a forgotten clock-out: history shows "no clock-out", it can't be
  closed, and it doesn't block clocking in. Clock-in refuses while
  yesterday's shift is still open.
- **History:** sign-in loads only from the 1st of last month
  (`SalonFirestore.attendanceWindowStart`, capped at
  `attendanceFirstPage` = 500) - it used to be the newest 500 records, up to
  500 reads on every open. An empty list says "No attendance since 1 Nov"
  with Load older days (`NoRecentAttendance`), never "no records"; Reports
  fetches an older month's records when you step to it
  (`loadAttendanceSince`). Every "View all" sheet ends in
  "Load older days" (`widgets/load_older_attendance.dart`), paging 100 at a
  time on (date, record id). Wording (times, hours, "on shift", "no
  clock-out", status words) comes from `data/attendance_labels.dart` - use it
  rather than formatting a record by hand.
- **Camera on the web needs https** (or localhost): a phone can't scan from a
  plain `http://` dev-server address. `vercel.json` allows `camera=(self)`.
  For phone testing use the Vercel preview, or the `flutter-web-lan` launch
  entry (release build, self-signed cert in `mobile/.dev-tls/`, Android
  only - iPhone Safari refuses the camera with a self-signed cert).
- **Deploy status:** QR rules deployed to all three salons on 2026-10-16
  (~17:05 IST), right after PR #6 reached production on Vercel. They are
  restrictive - old app versions can't punch under them, and the app's
  owner QR screen can't save codes without them - so any future change to
  the punch rules must ship app first, then rules, back to back.

## Receptionist (front desk)

- Role `RECEPTIONIST` on `employees/{uid}`, tied to that doc's `branchId`.
  Team > Add has a Job choice (Stylist / Receptionist). She uses the staff
  app (`employee_dashboard.dart`) with the owner's Billing and Clients in
  the "My work" / "Clients" slots, plus Packages in the menu; Home (her
  QR punch) and Earnings stay hers.
- She bills, takes dues and sells packages **for her branch only**, and
  adds/edits clients. Never Reports, anyone's pay or commission, expenses,
  settings, archiving or erasing. A discount needs a reason
  (`bill.discountReason`).
- **She can't see commission %, so her bills are finished later:**
  `createBill(settleLater: true)` saves the bill, lines
  (`calculatedCommission: 0`), counter, stock, client and package balance
  with `settled: false` (+ `firstVisit`, `reminderReturn`), and nothing
  else. The owner's `loadAppData` first runs
  `SalonFirestore.settleReceptionBills`: commission records, item
  commission, sales targets and the day/month rollups, dated by the bill,
  then `settled: true` - one transaction per bill, so it can't count twice.
  Both paths go through `_writeBillEffects`, so an owner bill and a
  settled front-desk bill write identical figures. Commission uses the
  stylist's rate at settling time. An open owner's app also settles each
  front-desk bill as it arrives (`_watchNewBills`); with no owner's app open,
  Home is short those bills and staff don't see that commission.
- **The owner can be picked at the desk** (billing's Done by, bookings)
  at every branch, listed last in billing: `EmployeeProfile.worksAt` - use
  it, never `e.branchId == branch`, as an owner's record often has no
  branch. A booking must always carry a branch (hers are the only ones she
  can see); ones saved without are moved to the main branch by the owner's
  app (`placeBranchlessAppointments`).
- **Stylists have no login** (since 2026-12-17): no email or password, the
  `employees` id is a generated one, no Firebase Auth account. The owner marks
  their attendance in Team > Attendance. Only a receptionist gets a login.
  Stylists added before keep theirs, and everything staff-side still works
  for them.
- **Adding a removed stylist again** (same phone): Add Staff offers to bring
  the old record back with the new details (`staffWithPhone`), never a second one.
- **She adds stylists to her branch** (Menu > Team > Add stylist): name,
  optional phone - never a receptionist, never pay (rules check
  the exact fields). No `employeePay` doc = pay not set
  (`EmployeeProfile.payMissing`, owner's app only): the owner's bell asks for
  it, Team shows "Pay not set", `createBill` refuses the owner a bill with
  that stylist, and `settleReceptionBills` holds front-desk bills with them
  (Home and Reports are short those bills) until it's set, because settling
  would fix their commission at 0%. Rules (additive) deployed to
  all three salons on 2026-12-10 (261 rules tests passed first).
- Her dues payments and package sales write the day/month docs directly,
  **write-only** (rules allow only the money keys - `receptionDayFields`).
- Rules: every receptionist permission is an extra `allow`, so owner and
  staff access is unchanged; the owner's settling may only flip
  `settled` and fill an unsettled bill's item commission once.
- Verified on `test-salon-ee06a` (2026-12-07): an owner bill before and after
  this change wrote identical documents, and a receptionist's bill with the
  same inputs, once the owner's app settled it, gave the same commission
  and rollup changes; reopening didn't count it twice
  (`plans/receptionist-baseline.md`).

## Reports analytics (rollups)

Reports' charts (busy hours, profit & loss, services vs products, category,
team productivity, new vs returning, WhatsApp results) read **rollup docs**,
never the bills: the app only loads the newest 300 bills, which a busy salon
fills in ~10 days, so anything summed from them under-reports.

- `createBill`'s transaction adds each bill to `dailyStats/{YYYY-MM-DD}`
  (extra fields: `byHour`, `byStaff`, `serviceSales`/`productSales`,
  `productCost`, `discount`, `tax`...) and `monthlyStats/{YYYY-MM}` (same,
  plus the weekday x hour `slots` grid, `byCategory`, `byBranch`,
  `newClients`, `reminderReturns`). The amounts come from one pure function,
  `billRollupFields` in `lib/data/insights.dart` - use it for any new figure.
  The first live write to a month stamps `liveSince`.
- "How clients paid" follows the month picked: how money came in is only kept
  per day, so a past month reads its own day docs (`pastMonthDaysProvider`).
  Profit = slips made + the commission of anyone without one; it reads "Profit
  before salaries" until everyone who billed has a slip (`computePnl`).
- Reports loads ~13 month docs + ~31 day docs + `monthlyStats/_meta` when it
  opens (`data/insights_provider.dart`), owner only. Finished months come
  from the device's cache when this device last read them *after* they
  ended (`monthCachePlan`; the note is `stylux.reportsSettled.<salonId>` in
  shared preferences; the backfill reloads fresh). Day docs are always read
  from the server: a due cleared later changes its bill's day. Stock, client value,
  client details and dues come from data sign-in already loaded (no reads).
- **Past months:** a one-time "Add your past months" button reads the last
  12 months of bills once and writes their totals into each month doc's
  separate `pre` field (only bills before `liveSince`, so nothing is counted
  twice; rerunning rewrites the same numbers). `RollupStats` adds live + pre.
- P&L = takings without GST - product cost (current cost price) - expenses
  - salary slips (commission so far when payroll hasn't run). Expenses and
  slips come from the existing Expenses/Payroll providers.
- WhatsApp: on a successful send the functions add to
  `monthlyStats.wa.{receipts,birthdays,reminders}`; a reminder also stamps
  `customers/{id}.lastReminderAt`, and a bill within 30 days of it counts as
  a reminder return (and clears the stamp).
- **Deploy order: rules first, then the app.** `createBill` reads
  `monthlyStats` inside its transaction, so an app build with this code on a
  salon whose rules lack `match /monthlyStats` cannot bill at all. Deploy the
  rules to every salon, then push; then deploy functions to WhatsApp salons.



- **Invoice numbers** are sequential per salon (`INV-0001`...), taken from
  `counters/invoices` (`{ last: N }`) inside `createBill`'s transaction.
  `firestore.rules` only lets it be created at 1 and bumped by exactly 1.
  Bills from before this kept their random `INV-XXXXXXXX` numbers.
- **Done by offers the bill's branch only** (owner's New Bill): that branch's
  people, the owner, anyone without a branch, and whoever is already on the
  bill; everyone if the branch has no stylist of its own. Changing the branch
  clears a stylist who isn't there.
- **Services and products are never deleted.** "Remove" sets
  `archived: true`; `firestore_app_data.dart` leaves archived entries out of
  `AppData`, so billing, the menu and stock alerts never offer them, while
  every bill line keeps its own copy of name and price. Name/SKU uniqueness
  checks ignore archived entries so a removed name can be reused.
- **The menu is kept on the device** (`SalonFirestore.loadMenu`): opening the
  app reads services and categories from the cache (2 count reads, not ~190)
  only if this device read them in full today, `settings/main.menuChangedAt`
  hasn't moved and the counts match the server. Pull to refresh always reads
  fresh. **Every write to `services` / `serviceCategories` must go through
  `_menuBatch()`**, which moves that stamp. A price edited in the Console
  shows the next day, or after a pull to refresh. Never cache staff, branches
  or products this way (it once showed a roster two people short).
- **The service menu has two sides and categories.** A service may carry
  `audience` (`GENTS` / `LADIES`; absent = both, which is what older services
  read as). Categories are each salon's own - whatever its services
  carry, listed A-Z (`groupServices`); nothing is built in. On a phone, New
  Bill stays one short screen: "Add services" opens `ServicePickerPage`
  (`service_picker_page.dart`), with All / Gents / Ladies, search, categories
  down the left (Popular first, from the loaded bills) and that
  category's services on the right. On a laptop, where it
  sits beside the bill, products are its second entry (cards with - and +)
  and its search finds them too. On a phone they are never in it: New Bill has
  its own "Add products" link (shown once the salon has a product), which
  opens the same page with `productsOnly: true` - a plain A-Z list with
  stock left. It edits New Bill's own selection, so Done
  and the back arrow both keep picks. A client's gender picks the side.
  New Bill's Services card also has a "Popular" row of one-tap chips
  (`popularForSide`, ranked by how often each was billed up to yesterday, so
  the chips never swap places during the day: services
  *tagged* for the client's side first; if none of those has been billed,
  untagged services billed to clients of the same gender; no gender on
  file = the salon's overall favourites. Tap again to remove; a varying
  price asks first). Hidden when there is nothing to rank. A
  service name is unique only within one category and
  audience, because the menu repeats names ("Regular", "Lotus", "O3+"), so a
  bill line and Reports use `billLineName`: "Regular (Clean Up)" when a name
  is shared. `audience` needs no rules change (services are owner-write).
- **Several prices for one service** ("Different prices, e.g. by hair
  length" in the service form): `priceVaries` with `priceOptions` (lowest
  first) and `priceNames` in the same order ("Shoulder length"). New Bill
  lists them to tap, or any amount can be typed; it goes in as the line's
  `unitPrice`, and the bill line reads "Hair Colour - Shoulder length"
  (`billLineName(price:)`, worked out from the price, so two names at one
  price show neither). `price` is the lowest, or 0 for "on consultation"
  (older services with no prices listed: every bill asks). `createBill`
  needs no override reason for these; it refuses a zero price.
- **Custom rate for one bill:** the pencil on every New Bill line sets
  this client's price for this bill only (`_customRates`); the menu price
  is untouched. It goes in as the line's `unitPrice` with
  `priceOverrideReason` (typed, or "Client's rate"), which `createBill`
  already requires for a changed price. Bill items accept any field, so no
  rules change.
- **A service twice, or shared by stylists** (each New Bill service line has
  a "by <stylist>" chip and an "Add again" chip): "Add again" sets
  `_serviceQty` (the line's `quantity`; the counter shows only past 1). The
  chip's list stays open (`showSearchablePicker(onPick:)`) to tick several
  stylists (`_sharedWith`). A shared service is saved as one bill line per
  stylist with the price split evenly (`servicesShared` in `bill_math.dart`,
  first gets the odd rupee) and reason "Shared by A & B", so commission
  follows each half. Edit joins them back into one line. **Anything that
  lists a bill for a person reads `Bill.lines`** (shared lines joined, "by A &
  B"), never `items`, or the client looks charged twice. Known limit: Reports'
  service counts still count each half.
- **The ready-made menu:** `assets/menus/cuts.json` is the printed Cuts menu.
  `AppDataNotifier.loadSalonMenu` adds only what's missing
  (`menuEntriesToAdd`), so it can be re-run, and sets
  `settings/main.packagePlans` if the salon has none. It has no button: the
  owner had the "Load our full menu" option removed on 2026-11-06, after it
  had loaded the test salon. `cuts-salon` was empty and got the menu on
  2026-11-06 straight into Firestore, at the owner's request (153 services, 37
  categories, 3 package plans). Change it now through Menu > Services.
  `instyle-salon` was empty and got its printed menu
  (`assets/menus/instyle.json`: 96 services, 12 categories, no package
  plans) straight into Firestore on 2026-11-13, at the owner's request.
  Brand prices (L'Oreal / Schwarzkopf) are separate services; "(Starting)"
  ladies' prices are `priceVaries` with that price as the lowest.
  `lavish-look-23bda` was empty and got its printed menu
  (`assets/menus/lavish-look.json`: 123 services, 25 categories, no
  package plans) straight into Firestore on 2026-12-17, at the owner's
  request.
  `unixs-salon` was empty and got its price list (`assets/menus/unixs.json`:
  39 services, 5 categories) straight into Firestore on 2026-12-26, at the
  owner's request.
- **Services page** (Menu > Services, `OwnerInventoryTab`) has the same shape
  as the pick screen and shares its `MenuRail`: All / Gents / Ladies, search,
  then categories down the left. Rows are plain: name, price, tap to edit.
  Services only - its "Add" adds a service.
- **Branch-wise services** (`lib/data/branch_menu.dart`): a service may
  carry `branchIds` (offered only there; absent/empty = every branch) and
  `branchPrices` (`{branchId: price}`, that branch's own price). Anything
  that shows or bills a service for a branch goes through
  `servicesAt(services, branchId)` - New Bill, the picker, Popular and
  `createBill` (which refuses a service the bill's branch doesn't offer) -
  so they can't disagree. Changing New Bill's branch drops picks that
  branch doesn't offer. On the Services page the app bar has a branch
  picker (2+ branches only): it shows that branch's menu, Add adds to that
  branch only, Edit sets that branch's price, Remove takes it off that
  branch (archives only if it was the last one), and "Not at <branch>"
  lists the rest with "Add here". Services are owner-write, so no rules
  change. **Products work the same way** (`InventoryItem.branchIds` /
  `branchPrices`, `productsAt`, `setProductBranchMenu`; both models
  implement `BranchListed`, so the helpers are shared): the Products page
  has the same app-bar picker, New Bill and the product picker list only
  the bill's branch, and `createBill` refuses a product that branch
  doesn't sell. **Stock is per branch:** `inventoryItems/{id}.branchStock`
  (`{branchId: units}`), with `stockCount` kept as their total on every
  write (Reports, Home and older app versions read the total). A bill
  takes `branchStock.<its branch>` and `stockCount` down together;
  `productsAt(…, branchId)` puts that branch's units in `stockCount`, so
  billing's checks read the branch. The Products page always shows one
  branch (no "All branches"; opens on the main branch) and Update stock
  sets that branch's shelf. Stock from before the split went to the main
  branch (`mainBranchId`: named "Main…", else the first; or the first
  branch that sells it, `legacyStockBranch`), written once by the owner's
  app (`SalonFirestore.splitLegacyStock`) and shown there by every reader
  until then. Rules: a receptionist's bill may lower only her branch's
  shelf, by exactly what it lowers the total (the old total-only allow
  stays for tills on the previous app). "Running low" is judged per shelf
  (`lowAt`), never on the total; the Products page links to other branches'
  low stock ("1 low at Baner"). Needs `scripts/deploy-salons.sh
  rules` before merging (additive).
- **Products page** (Menu > Products, `OwnerInventoryTab(products: true)`,
  the drawer item carries the low-stock count; Home's low-stock row opens
  it): one A-Z list, each row with price, a stock pill ("N in stock" /
  "N left - running low" / "Out of stock") and an Update stock button.
  All / Running low / Out of stock chips appear only when something is low
  or out; search only past 8 products. Its "Add" adds a product. Products
  and services are separate Firestore collections already, so this needed
  no rules change.
- **Prepaid packages** (`lib/data/client_package.dart`,
  `owner_packages_page.dart`): "pay X, get services worth Y for Z months".
  The plans on offer are `settings/main.packagePlans`; each sale is a
  `clientPackages/{id}` doc (owner-only; customerId, no client name, so
  erasure has nothing to clean). **Takings = work done, Collected = money
  in:** a sale adds `collected_<method>` and `packageSales` to the rollups but
  no `sales`; spending adds `sales` with no `collected_`, plus `packageUsed`.
  So neither counts twice. `bill.packageAmount` is inside `amountPaid`, never
  money; a bill covered wholly by credit has paymentMethod `PACKAGE`, and
  `bill.packageDraws` says which package paid. Credit spends soonest-expiring
  first, inside `createBill`'s transaction. Takings count a package bill at
  full price, so the free part (`packageBonus`) comes off profit in Reports.
  Commission stays on the full price. The rules let a balance only go down,
  and only before `expiresAt`, so expired credit is gone: no field can extend
  it. `listClientPackages` returns empty on a refusal so a salon without the
  rule still opens.
- **Offers** (`lib/data/offer.dart`, `owner_offers.dart`; Menu > Packages &
  offers): `settings/main.offers`, owner-write, no rules change. Each is % off,
  rupees off or a free service, on the whole bill / categories / services /
  products, with optional minimum bill, client type, dates, weekdays and
  branches. `offerFit` is the one place that decides if it applies and for how
  much; New Bill lists them with Apply, works the amount out again on every
  build, and allows one discount per bill. A used offer is just the bill's
  `discountAmount` with its name as `discountReason` (so names are unique, and
  the desk isn't asked why). A package plan may also carry `name`, `note` and
  `until` (last day on sale). Choose client shows "Package ₹X".
- **Erasing a client** (DPDP right to erasure): Clients tab > Archived
  filter > bin icon on an archived client
  (`AppDataNotifier.eraseCustomer` -> `SalonFirestore.eraseCustomer`). The
  customer doc keeps its id and visit/spend totals but loses name, phone,
  email, gender, birthday, notes and consent, and gets `erasedAt`; then the
  name on their bills, payment requests and `whatsappLog` entries becomes
  `kErasedClientName` ("Removed client", also hard-coded in
  `firestore.rules`); `erasureDone: true` marks the end, and a half-done
  erase shows "Finish erasing". Bills stay immutable except that one
  field, and only once the client has `erasedAt`. Devices that cached the
  bills earlier still hold the old name in their cache, so `loadAppData`
  shows erased clients' bills as "Removed client" regardless.
- **Retention clean-up** (DPDP: keep personal data only while needed):
  the Archived clients page shows a card when clients have had no visit
  (or, never visited, were added) in `kClientRetentionYears` = 3 years,
  owe nothing, have no unused package credit and aren't erased
  (`clientsPastRetention`, `lib/data/client_retention.dart`). One confirmed
  tap runs `AppDataNotifier.eraseClientsPastRetention`: archive if needed,
  then the normal erase for each, one reload at the end. Never automatic,
  since it can't be undone. Uses the existing erase rules - no rules change.
- **DPDP notice and access:** Add client shows "Tell the client"
  (`privacyNoticeText` in `lib/data/privacy_notice.dart`: what is kept, why,
  and their rights), with "Send this on WhatsApp" once a phone is typed (a
  wa.me link from the owner's phone). A client's page has a download icon
  (owner only, not for erased clients) that exports everything held on them -
  details, every bill line (`loadBillsForCustomer`, not just loaded bills),
  packages - as CSV (`clientDataRows`, `lib/data/client_data_export.dart`).
  No rules change. Changing what the app stores about clients means updating
  both the notice and the export.
- **VIP badge** (`isVipClient`, `lib/data/vip.dart`): a client is VIP if
  the owner marked them (`customers/{id}.isVip`, client "⋯" menu > Mark
  as VIP, `setCustomerVip`) or their `totalSpent` reached
  `settings/main.vipSpendFrom` (Salon Settings > Business; 0/absent = off).
  Worked out when shown, never stored, so changing the amount re-badges
  everyone with no writes. Shown as the star on the client list, "★ VIP"
  on the client page and "• VIP" in the billing picker. Owner-write
  fields, no rules change.
- **WhatsApp consent is recorded:** ticking the box stamps
  `whatsappConsentAt` / `whatsappConsentBy` / `whatsappConsentByName` on the
  customer (shown under the tick), unticking stamps `whatsappOptOutAt`
  (`SalonFirestore.consentChanges`). Ticks from before this have no stamp.
- **A salon fresh from Add Salon has no branch.** Billing and hiring both
  need one, so `AppDataNotifier.build()` creates a "Main Branch" the first
  time an owner opens such a salon (owner-only; rules forbid anyone else).
- **Dues reach past the loaded bills.** `AppData.bills` is only the newest
  300, so dues read `AppData.unpaidBills`, which adds `olderUnpaidBills`:
  at load, a client whose `outstandingBalance` is more than their loaded
  bills owe gets their older unpaid bills fetched (cache first, trusted
  only if it adds up to the balance). Never put those in `bills` - screens
  read its length and oldest date to tell if it covers the month. Bill
  history's search and Unpaid filter still see only the loaded 300.
- **Payments are live too:** `watchPaidBillsSince` tells every open device a
  bill was paid, and `_reloadPayments` reads back that bill's payments and its
  client's totals. Read back, never added on, so no device counts one twice.
- **A due can't be taken twice:** `recordPayment` reads the client *inside*
  its transaction, so when two devices collect the same due at once the second
  is refused. Keep every balance it changes read in there.
- **Cancel and edit a bill** (owner only, always with a reason; buttons in
  the bill pop-up, `_OwnerBillActions`). Bills are never deleted or rewritten:
  - *Cancel* (`SalonFirestore.cancelBill`) marks the bill `status: CANCELLED`
    with `cancelReason` / `cancelledBy(Name)` / `cancelledAt`, keeps its
    number, and in one transaction takes back everything it added: stock,
    client totals and dues, package credit, pending commission, sales
    targets (`movedTargets` on the bill says how far), and the day/month
    figures. Commission already paid becomes a minus PENDING record the next
    salary slip takes off. Handing the money back is the owner's job.
  - *Edit* = New Bill prefilled on its own page (`OwnerBillingTab(editing:)`);
    saving cancels the old bill, then creates a corrected one with the next
    invoice number, `replacesId` / `replacesInvoice` / `editReason`, **dated
    like the old bill** so its day's takings stay right.
  - Neither waits for the reload after it: `refreshBehind` runs it behind, and
    `missedMeanwhile` stops it dropping a bill made in the meantime.
  - Cancelled bills live in `AppData.cancelledBills`, never in `bills`. Use
    `loadedBillCount` (not `bills.length`) to ask "is every bill loaded?".
    Anything new that reads bills from Firestore must skip `b.cancelled`.
  - Other devices learn of both through `changedAt` (read on load, watched
    live; needs the `bills (branchId, changedAt)` index). A change in a
    finished month stamps `monthlyStats/_meta.changedAt`, which makes every
    device re-read Reports' past months once.
  - **A new effect added to `createBill` / `_writeBillEffects` must also be
    reversed in `cancelBill`.**
  - Rules and the index are on every salon (2026-12-17, 273 rules tests
    passed first). Additive, so the app already on Vercel keeps working.
- **Old bills** (asked 2026-12-31; button over Billing > History, owner only,
  hidden while the PIN lock is on): pick a day before today, then add bills
  missed on it one after another (`OwnerBillingTab(oldDay:)`); the day stays
  until "Change date". `createBill(oldDay:)` dates everything by that day at
  noon (no time is asked): sales, day and month figures, commission (today
  instead when that month's slip is already paid), the second part of a split.
  The client's last visit never moves back. The number is the next one, so it
  is out of date order. The bill carries `addedLater: true`: such bills are
  always in the live month figures, never in the backfill's `pre`, and get no
  automatic WhatsApp receipt. One full reload, on leaving the page. No rules
  change; the front desk can't (her bills must carry the server's time).
- **Split / later payment** (New Bill, the third payment choice; stored
  method `PENDING` when nothing is paid): "Cash" and "UPI" boxes for what
  is paid now, the rest owed. Saved as the bigger part on the bill itself
  (`splitCounterPlan`) plus the other part as an ordinary
  `bills/{id}/payments` doc straight after (`recordPayment`, the Dues
  path), so every total already counts each part under its own method -
  no new fields, no rules change. Known limit: the automatic WhatsApp
  receipt fires on bill create and counts only the first part.
- **GST needs a GSTIN.** Salon Settings > Business has a GSTIN field
  (`settings/main.gstin`, checked by `data/gstin.dart`: format, state
  code and the GSTN check character). "Charge GST on bills" only switches
  on with a valid one, and saving with GST on and no GSTIN is refused with
  a message (never silently switched off). The GSTIN shows on the bill
  detail and the WhatsApp bill text. Settings is owner-write, so no rules
  change. A bill with GST reads as a **tax invoice**: "Tax Invoice",
  GSTIN, SAC `9997` (`kSalonServiceSac`), the salon address (WhatsApp
  text), and the tax as CGST + SGST halves (`splitGst`, `halfRateLabel` in
  `data/gstin.dart`; the halves always add back to the stored tax). Bills
  store only the total tax - the split is worked out when shown. Not yet:
  HSN codes for products, IGST for out-of-state, a client GSTIN. The old standalone tax page (`owner_tax_settings.dart`, unused)
  was removed so GST has one switch.
- Product SKU is optional in the UI; a blank one gets a generated code.
- **Typed text starts with a capital:** names, notes, reasons, titles,
  categories and addresses use `kCapitalFirst` (`lib/data/text_case.dart`)
  plus `TextCapitalization.sentences` - the formatter is what works on a
  laptop keyboard. Add it to any new free-text field; never to email,
  password, SKU, number or search boxes.
  People's names are saved through `titleName` ("neha kale" -> "Neha Kale").
- Stored codes (`CASH`, `UPI`, `PENDING`, `RENT`, `MISC`...) are never shown
  raw - use `paymentMethodLabel()` / `expenseCategoryLabel()` in
  `data/models.dart` ("Cash", "Pay later", "Rent", "Other").

## UI conventions (owner and employee apps)

- **One branch (or none) = no branch anywhere:** no name, no choice, no
  "All branches". With 2+, pages offer `BranchFilter`
  (`widgets/branch_button.dart`), which hides itself otherwise.
- **Pull down to refresh** is on every page: `PullToRefresh` wraps each tab
  and, in `router.dart`, every pushed page. Don't add another
  `RefreshIndicator`; a new on-demand provider goes in its invalidate list.
  It measures where the list starts so the spinner comes out under the
  header, and makes every list bounce (rubber band) on all platforms.
- **Bars slide away on a phone** (`widgets/hiding_bars.dart`): scrolling down
  hides the header and the bottom menu, scrolling up (or changing tab) brings
  them back. `AppPageHeader` does it by itself; a hand-made header needs
  `HidingHeader` around it. Pages that barely scroll keep their bars.
- **Every pop-up is `AppDialog`** (`lib/widgets/app_dialog.dart`, opened with
  `showAppDialog`, never `showDialog`): navy title bar with an X, white body, at the bottom on a
  phone and centred on a laptop. No `showModalBottomSheet` / `AlertDialog`.
  Forms end in one full-width button; a risky action (`submitColor` red) or
  one with a `cancelLabel` gets a second beside it. Long lists pass
  `fills: true` and scroll themselves. It carries its own Scaffold so a
  snackbar shows above it, and its own box style - a plain `TextField`
  inside needs only a label. It makes its own room for the keyboard.
- **Motion** (`lib/widgets/motion.dart`): 250 ms in, shorter out, easeOut /
  easeInOut, never a bounce. Use its pieces: `DrawnTick`, `PopBadge`,
  `Blink` (the bell's badge: 3 blinks on opening, on return, or on a new item),
  `RiseIn`, `SweepLink`, `SwipeRow` (phone only, and only ever a second way to
  a button that is also on screen). A list row that
  opens a person uses `FlyingAvatar` (`ds.dart`): the name circle flies into
  the page, one tag per list. All of them stay still under reduced motion.
- **Messages:** `AppMessenger` (around the whole app) shows the newest snackbar
  at once, gives a green one its tick and turns a raw error into what to do
  (`lib/data/plain_error.dart`). **Undo, not "Are you sure?"**, for what can be
  put back (`showUndo`): removing a client, service, product, expense, booking,
  leave, holiday or QR. Still ask first for what can't: erase, cancel bill, mark
  paid, staff removal, log out.
- **Forms:** what's wrong is said under its own box after the first try
  (`appDialogFieldDecoration(error:)`), not in a snackbar; mark optional
  fields "(optional)"; never grey out Save without saying why. Add client and
  Add staff keep their button in view.
- **Search** is `forgivingSearch` (`lib/data/fuzzy_search.dart`): a misspelt
  word still finds it, but near misses show only when nothing matches exactly.
- **iPhone keyboard:** Safari pushes the page up on top of Flutter's own
  `viewInsets`; a script in `web/index.html` puts it back.
- **The menu stays open behind a page opened from it**, so back returns to
  it. Switching tabs closes it (`_switchToTab`).

- **Look:** lively but clean (picked 2026-12-23 from a pharmacy app the owner
  liked). One navy (`primaryBlue`, the same colour as `primaryDarker`) does
  the work: buttons, links, the current tab, a picked chip, charts, and the big
  solid blocks - Home's takings card (the same card on every size), the closing
  card, the side menu, pop-up title bars - with the `onNavy*` tokens on it. A
  brighter blue for the buttons was tried and dropped the same day.
  The page is pale blue (`bgSurface`), cards white; a chart's other bars are
  `primaryMid`. The `slate*` names are kept. Beige/ivory was tried and
  rejected as dated. Use the tokens, not raw hex. Colour is flat: soft colours
  only on small icon tiles and name circles:
  teal money, blue people/time, orange spending, violet stock, rose
  birthdays. Name circles are always `DsAvatar`, never built by hand. No
  gradients, no coloured glows, no rainbow icon tiles - those read as
  AI-generated and were removed on purpose. Amber / red (and muted green
  for "Paid") are for status only. All tokens live in `lib/theme.dart`
  (`AppTheme`). Cards use `AppTheme.cardShadow` + a `borderSubtle` hairline.
- **One scale** (2026-12-24, it had grown to 25 text sizes and 20 corners): text
  12 13 14 15 16 18 20 24 28 34, never a half size; corners 16 for cards, 12 for
  buttons and boxes, 10 / 8 / 6 for small tiles, fully round for chips. Letter
  spacing is 0 for body text (Material's default is too loose for this font),
  negative only on big figures. Filters are `DsFilterChip`: the picked one is
  solid navy everywhere.
- **Building blocks** in `lib/widgets/ds.dart`: `DsCard`, `DsSectionLabel`,
  `DsSectionTitle`, `DsStatTile`/`DsStat`, `DsListRow`, `DsAvatar`,
  `DsPill`, `DsValueRow`, `DsProgressBar`. New screens should be built
  from these rather than hand-rolled containers.
- **Staff don't bill.** Only the owner (and a receptionist, see
  "Receptionist (front desk)") creates bills - `firestore.rules`
  enforces it (bills, items, payments, commissions, counters, dailyStats,
  stock and target progress are owner-only writes). Staff also don't add
  or edit clients. The staff app has a My work tab (their
  services/products) instead, and there are no discount requests any more
  (`discountRequests` is owner-read-only, no writes). Giving staff any of
  these back needs a rules change first.
- **One home per job:** the owner's bell on every tab is "Notifications":
  "Clients to message" (`lib/data/notices.dart`: birthdays today and tomorrow,
  the client's own reminders, package credit ending within 7 days) and
  "Around the salon" (pay to set, dues, low stock, clients due back -
  `widgets/needs_attention.dart`) above the payments staff collected; the
  badge counts them all (`bellCount`). Home shows the first 3 (5 on a laptop)
  with "See all". **No Firestore reads or writes:** everything is worked out
  from loaded data, and "Mark done" is kept on that device only
  (`stylux.doneNotices.<salonId>`), so another phone still shows it. In-app
  only - not phone push, which would need a server.
  Staff's bell is "Payments I collected". There is no settings gear: the
  owner's Profile (the person at the foot of the menu) holds Business
  (incl. GST/penalty/WhatsApp) and Branches, plus Log out; Team has
  visible Attendance and Payroll buttons; Clients has Dues. Don't hide daily
  work behind a gear.
- **Navigation:** the Menu tab (last slot, right edge) opens the Scaffold's
  `endDrawer` so it slides from the right; on phones the drawer omits the
  four bottom-bar tabs. Tabs change only from the bar (the PageView does
  not swipe). Billing opens on New Bill.
- **Help & support** (`features/support/help_page.dart`) is the last item of
  every role's menu (added inside `AppDrawer`, not per dashboard): WhatsApp /
  email to `support_contact.dart` with a ready message (salon name and role
  only - never client data), quick answers, legal links, and "Add Stylux to
  your home screen" (`widgets/install_app*.dart`: hidden when already
  installed and in the Android app; iPhone gets the Share > Add to Home Screen
  steps; Android Chrome gets a real install button from the
  `beforeinstallprompt` offer that `web/index.html` keeps). Keep its quick
  answers true when the screens they name change.
- **Manual WhatsApp (no Meta account):** one-tap wa.me messages from the
  salon's own phone. Bills (Bill Generated, bill sheet), birthdays (Clients >
  Birthdays, front desk Home), follow-ups (Reports > Clients), dues (each Dues
  row) and bookings (each booking row with Call, the booking sheet, and the "Booked" snackbar's WhatsApp
  action). New ones: texts in `data/whatsapp_messages.dart` (tested), opened
  with `sendWhatsApp` (`widgets/whatsapp_send.dart`), shown with
  `WhatsAppButton` (round, or with a `label`; `CallButton` matches it), never a
  hand-made icon - it hides itself for a number WhatsApp can't use. WhatsApp is
  green and Call blue everywhere (`AppTheme.whatsapp` / `call`): a white icon on
  a solid circle, always `kWhatsAppIcon` (the real logo, `StyluxIcons.ttf`) and
  `kCallIcon`, never the Phosphor ones. Nothing is logged, so two people can send the same one.
- **Stylist work view** (`features/employee/stylist_work_view.dart`,
  `StylistWorkView`): today / this week / this month - services, products,
  billed, commission and clients, from the loaded bills (says when they
  don't reach back far enough). The stylist's own My work tab, the front
  desk's stylist page ("Work", no commission) and the owner's stylist page
  ("Work and earnings", with "Send ... figures on WhatsApp" -
  `earningsText`, advances via `advancesSince`) all use it.
- **Unpaid client money has one word: "due".** The list and its filters are
  "Dues", an amount is "₹584 due", a column is "Due". Never "owes",
  "to collect", "outstanding", "unpaid" or "balance" for it. ("Pay later" is
  only the payment method's name; staff pay keeps "owed" / "Pending".)
- **Small phones (320px):** use `FittedBox` for a figure or short label rather
  than cutting it; `DsCountUp` already does.
- **No fake buttons:** Call / WhatsApp use real links via
  `widgets/open_link.dart` (web implementation; stub elsewhere). Never ship
  a button that only shows a "Calling..." snackbar.
- **Client follow-up (Reports > Clients):** blue "Due back" =
  last visit 21-44 days ago, amber "Slipping away" = 45-59, red "At risk"
  = 60+ (`recencyBandFor` in `client_retention_report.dart`), each with
  Call and a ready-written WhatsApp message. The client list's 21-day
  marker (matches the automatic WhatsApp reminder) uses the same scale
  (`_followUpColors`): grey = due soon, blue from 21 days, amber 45+,
  red 60+ - so one client never reads red in one place and green in
  another. Staff with no attendance record today are "Not in yet" (grey),
  never "Absent", on every layout. In Reports this is counts plus "Call these
  first" (top 3 by spend), so it stays short; the full lists are
  `FollowUpPage` (`follow_up_page.dart`: groups as chips, search, built lazily).
- **A row that counts something opens exactly those things**, never the whole
  list: "1 client due back" opens Clients on Due back, low stock opens Products
  on Running low, "All bills" opens the history, dues always open Dues.
- **Attendance roster** saves each mark as it is tapped (no Save button); an
  unmarked person is "Not in yet", never auto-saved as Absent.
- **The menu drawer / laptop sidebar is a dark navy panel**
  (`app_drawer.dart`, `primaryDarker`): salon monogram on top, sections,
  the signed-in person at the bottom, opening their
  profile (every role; log out is there and asks first - never one tap). White text at 85% /
  70% (icons) / 60% (small text); its icon buttons override the light-page
  hover tint.
- **Laptop = side by side, phone = pushed page.** At 960px of content
  width (`LayoutBuilder`, not `MediaQuery` - the sidebar takes room) New
  Bill is a till: the whole menu as tap-to-add cards on the left
  (`ServicePickerPage(embedded: true)`), the bill on the right with payment
  and Create pinned in view (a hidden payment choice would bill cash as UPI), Home is two columns
  (three from 1240px: today + last 7 days, appointments + staff, needs
  attention + recent bills), and Clients / Team show the open person beside the list
  (`OwnerCustomerDetailPage(embedded: true)`, `_detailSections` for staff -
  one staff design everywhere).
- **A tablet on its side gets the till too** (`_buildBody`: 740px of content,
  screen wider than tall): narrower bill, Discount scrolls with the services.
  Judged by the screen, not the space left, so a keyboard can't flip it.
  Upright it is the phone layout. The app may rotate (`web/manifest.json`).
- **An unfinished bill waits** while another tab is open or a tablet turns:
  both dashboards keep New Bill alive with `_billKey` (a GlobalKey) while
  `OwnerBillingTab.hasDraft`. A bill started for a client or a booking gets a
  new key, so it never lands on another client's bill. **Clear** on the bill
  starts over. Not saved anywhere: closing the app loses it.
- **The side menu folds** (`MenuBeside`, `desktop_menu.dart`; asked 2026-12-26):
  its top button folds it to icons, kept on that device
  (`stylux.menuFolded`; starts open). Folded, it opens over the page while the
  mouse is on it and shuts after a tap, so the page never moves; a finger on an
  icon goes straight there. The menu is laid out once at full width and only
  uncovered (`MenuFold.open`): never size its contents from the moving strip.
- **The side menu never goes away on a big screen.** `pushAppRoute` wraps
  every page in `PageBesideMenu` (`widgets/desktop_menu.dart`), which draws the
  dashboard's own menu on its left (from 900px owner, 800px staff) with that
  page's item lit. Tapping another item swaps the open page, and **a swapped page
  never reports back**: finish everything before `await pushAppRoute`, never after
  it (New Bill once stayed stuck on the old bill that way). Under that width
  a page covers the screen as before. Open pages with `pushAppRoute` /
  `openAppSubPage` only, or they lose the menu.
- **A choice drops open where it was tapped; a form or a question is a pop-up.**
  All of them go through `showDropdown` (`widgets/dropdown.dart`: under the
  button, or above it when there's no room). A button's menu or a field:
  `showAppChoices` / `AppSelectField`. People, services and branches:
  `showSearchablePicker` with `anchor:` (the tapped widget's context, from a
  `Builder`). Only a long list you search stays a pop-up on a phone, for the
  keyboard's sake. `onTapOutside` lets one click go from one open list to the
  next (Client / Done by); each hangs off its own card, or the pair where a
  card is under 280px. `recentItems` show as tiles, like the staff grid, with
  dues on them (`recentNoteOf`). Branches: `BranchFilter`, or `pickBranch` for a
  page's own button. New Bill's Discount is pinned above payment on a big
  screen, so a long bill never scrolls it away.
- **Fill a big screen with facts, not stretched cards:** put cards in
  `DsColumns` (`widgets/ds.dart`: one column on a phone, as many as fit
  otherwise). Reports, Products, Packages, Services, Expenses and Appointments
  all do. Reports has four
  sections, each answering a question: **Money** (came in, went out, left, and
  at most three things to work on), **Team**, **Clients**, **Services & stock**
  (stock is always "right now", whatever month is picked). Don't split them up
  again; the old seven read as confusing.
- **Type floor and readability:** no text under 12px, muted text is
  `textMuted` (4.5:1+), tap targets 44px+. Sentence case, never ALL CAPS
  labels.
- **Ask before the irreversible or silent:** Mark paid (commission,
  salary) and switching a WhatsApp message *off* ask first; "Remove from
  team" sits at the bottom of the staff page. Turning things on is one tap.
- **Client record:** `notes` (allergies, colour formula; max 1,000 chars,
  erased with the client) and "Usually with X" - worked out from the
  client's bills (`usualStylist`), nothing stored. A bill can be sent to
  the client on WhatsApp from its detail sheet (`billShareText`, a wa.me
  link from the owner's own phone - not the automatic Cloud Function).
- **Reports scorecard:** `ReportKpi.trend` (good/bad) sets the colour,
  `direction` (up/down) the arrow; three `headline` figures lead, the rest
  are under "More figures".
- Don't run `dart format` over the big screen files - they aren't formatted
  with it, and it rewrites thousands of unrelated lines.

## Rules deploy status

`feature/whatsapp-messages` added rules for `counters/invoices`,
`whatsappLog`, `whatsappRequests` and `whatsappSetup` (additive only). They
were deployed to all three salons (`cuts-salon`, `instyle-salon`,
`test-salon-ee06a`) on 2026-10-14, so the app can be pushed.

**2026-10-15 security tightening - deployed to all three salons on
2026-10-15.** The rules now make billing/payments/stock/clients owner-only,
scope staff to their own pay and attendance records, close deletes, stop
strangers reading the roster and stop an owner locking themselves out (see
the trust-boundary section). The app already did these things only as the
owner and already filtered staff queries by their own uid, so the live app
works with these rules before and after the app push.

**`employeePay` (pay off the roster) - rules deployed to all three salons
on 2026-10-15.** Pay has been moved for `test-salon-ee06a` (2 employees,
2026-10-15, from a local build). `cuts-salon` and `instyle-salon` move the
next time their owner opens the app after the new build is live on Vercel;
until then their staff can still technically read coworkers' pay on the
roster docs. Check by looking in the Console that `employees/*` docs no
longer have `baseSalary`.

**Reports rollups + WhatsApp page (`attendance` branch) - rules and
indexes deployed to all three salons on 2026-10-31** with
`scripts/deploy-salons.sh rules` (112 rules tests passed first): the
owner-only `monthlyStats` rule and the `whatsappLog (kind, createdAt)`
index. Additive, so the app already on Vercel keeps working; the app that
reads them can merge any time after. Functions with the per-message
settings and per-service reminders are on `test-salon-ee06a`, the only
WhatsApp salon.

**Client erasure (`attendance` branch) - rules deployed to all three
salons on 2026-11-02** with `scripts/deploy-salons.sh rules` (124 rules
tests passed first). Allows the owner to change a bill's `customerName`
and a `whatsappLog` entry's `customerName`/`to` for an erased client only.
Additive, so the app already on Vercel keeps working; the app that uses
it can merge any time after.

**Payment request shape (`attendance` branch) - rules deployed to all
three salons on 2026-11-02** (131 rules tests passed first). A staff
`paymentRequests` create must carry only the fields
`FSPaymentRequest.toFirestore` writes, short text (note <= 500 chars),
an existing `billId`, a server `createdAt` and an amount under 1 crore.
Restrictive, but the app on `main` already writes exactly that shape, so
it was safe to deploy before merging. Adding a field to payment requests
now needs this rule changed first.

**Client packages - rules deployed to all three salons on 2026-11-06** with
`scripts/deploy-salons.sh rules` (147 rules tests passed first). Additive: the
`clientPackages` rule, so the app already on Vercel keeps working;
the app that uses it can merge any time after.

**Receptionist role (`feat/receptionist`) - rules deployed to all three
salons on 2026-12-07** with `scripts/deploy-salons.sh rules` (200 rules
tests passed first). Additive (extra `allow`s only), so the app already on
Vercel keeps working; the app that uses them can merge any time after.

**Per-branch stock (`feat/branch-menu`) - rules deployed to all three
salons on 2026-12-07** with `scripts/deploy-salons.sh rules` (205 rules
tests passed first). Additive: a receptionist's bill may lower her own
branch's `branchStock` by what it lowers `stockCount`; the old total-only
allow stays for tills on the previous app.

**Appointments, receptionist expenses, front-desk "who's in"
(`feat/branch-menu`) - rules deployed to all three salons on 2026-12-08**
with `scripts/deploy-salons.sh rules` (232 rules tests passed first).
Additive: the `appointments` rule (owner, or a receptionist on her own
branch; `serviceStaff` map allowed), a receptionist's expense create, and a
receptionist's `get` (never list) of her branch stylists' attendance
records. The app already on Vercel keeps working; the app that uses them
can merge any time after.

**Staff advances (`feat/premium-redesign`) - rules deployed to
`test-salon-ee06a` only on 2026-12-09** (250 rules tests passed first).
Additive: the `staffAdvances` rule. Deploy to every salon
(`scripts/deploy-salons.sh rules`) before this app reaches `main`, or the
Advances card and the front desk's Team page error there.

**Front desk reads only her branch's bills + staffAdvances - rules and
indexes deployed to all three salons on 2026-12-09** (254 rules tests
passed first). Restrictive: the bills read rule refuses a receptionist any
other branch's bill, so the app on `main` before this branch can't load for
a receptionist - merge `feat/premium-redesign` promptly. Her bill queries
filter by `branchId` (`SalonFirestore._billsIn`), needing the
`bills (branchId, createdAt)` and `(customerId, branchId, createdAt)`
indexes. Bill items and payments are still readable by any active staff.

**Staff leave (`feat/staff-leave`) - rules deployed to all five salons on
2026-12-20** (rules tests passed first). Additive: the owner may
create a LEAVE / UNPAID_LEAVE / WEEK_OFF attendance record for any date, never
with clock times.

**Daily closing (`feat/staff-leave`) - rules deployed to all five salons on
2026-12-20** (rules tests passed first). Additive: a
receptionist's expense may carry `method` and her `branchId`, and she may read
expenses with her `branchId`. The app that uses both can merge any time after.

## Daily closing

- The front desk's Home shows no money taken (asked 2026-12-23): it is on
  this page only. Dues stay on her Home.
- Menu > Daily closing for owner and front desk
  (`features/closing/daily_closing_page.dart`; figures from the pure
  `dayClosing` in `lib/data/day_closing.dart`). Money that changed hands that
  day: today's bills, **old dues paid today** (payments ledger by
  `receivedAt`), packages sold, less expenses and advances, per method. Not
  takings. If any part fails to load it shows no total.
- Expenses carry `method` (CASH/UPI; older ones read as cash). `branchId` is
  set only on the desk's own entries, which is what lets her read those and
  never the owner's.
- The drawer count (opening cash, counted cash) is only a check, not saved.
  Not counted: salaries, refunds of an earlier day's cancelled bill (a note
  says so). Days go back as far as the loaded bills reach.

## Staff advances

- `staffAdvances/{id}` (`lib/data/staff_advance.dart`): a salary advance -
  employeeId, branchId (the stylist's), amount, method CASH/UPI, `paidBy`
  /`paidByName` (who handed it over, picked in the form), `givenBy`
  /`givenByName` (who typed it in - rules force the caller), note, server
  `createdAt`. Never edited or deleted.
- Owner: Advances card on each stylist's page in Team. Front desk:
  Menu > Team (`DeskTeamPage`, her branch's stylists, advances only - no
  pay). A stylist may read only their own. Not yet taken off payroll.

## Staff leave and holidays

- Leave is an ordinary `attendanceRecords` doc, one per day, with status
  `LEAVE` (paid), `UNPAID_LEAVE` or `WEEK_OFF` (`lib/data/staff_leave.dart`).
  Taking it off sets the status to `''`, read everywhere as no record
  (attendance is never deleted). Owner only: Team > Attendance > Leave and
  holidays, or today's roster.
- **Pay:** a confirmed unpaid day cuts base salary / days in that month
  (`unpaidLeaveCut`, in `generateSalary`, the Payroll page via `payCutFor`,
  and the staff estimate). "Absent" cuts nothing. A slip already marked paid
  is not changed.
- **Salary slips** (`salary_slips_card.dart`, owner's staff page): Make slip
  -> `generateSalary` (one month, DRAFT; that month's pending commission turns
  PAID, which can't be undone), then Mark paid, which locks it. Updating a
  draft keeps its commission and adds what came in since. Advances aren't
  taken off. The redesign (792086b) had dropped the buttons; back 2026-12-19.
- **Turning up wins:** a leave day with a clock-in reads as PRESENT
  (`effectiveStatus`, applied in `FSAttendanceRecord`), so it is never cut.
- Booking a stylist on leave only warns (`dayOffProvider`; the front desk
  fetches that one record by id and sees "On leave", never paid or unpaid).
- Salon holidays are `settings/main.holidays` ([{date, name}]);
  `saveAppointment` refuses a booking on one.
- Not built: staff asking for leave, a yearly leave balance.

## Appointments

- `appointments/{id}` (`lib/data/appointment.dart`): customerId (no client
  name copy), employeeId, branchId, startAt, serviceIds + serviceNames,
  optional `serviceStaff` ({serviceId: employeeId} only for services
  someone other than the main stylist does), notes, status
  BOOKED/DONE/CANCELLED, createdBy. Never deleted - cancelled instead.
- Owner and receptionist only (her branch). Owner bar slot 4 and the desk's
  slot 4 are Appointments (Team and Earnings moved to the menu). Start bill
  fills New Bill (client, stylist, branch, services, per-line stylists) and
  marks the booking done only when the bill is created.
- New Bill lines can each carry their own stylist (`_lineStaff`, shown once
  a bill has 2+ lines); bill items already stored a per-line employeeId,
  so commission follows the line.
- Status colours come from `bookingStatus`: blue booked, amber late, green
  done, red cancelled (the pill, and the time in the day's list).
- On a phone the calendar shows one week (tap the month's name for all of it)
  so the day's bookings are in view; Book sits beside the day's title, never
  floating over the bookings' Call and WhatsApp.
- The calendar says when the salon is closed (`settings/main.holidays`), and
  saving a booking opens the day it was booked for.
- Erasure clears appointment notes; the client export includes bookings.
  `saveAppointment` (appointments_provider.dart) rebuilds the booking field
  by field - add any new field there too, or it silently isn't saved.

## Onboarding a new salon

**Current status: eight provisioned projects - `cuts-salon`, `instyle-salon`
(onboarded 2026-10-05), `lavish-look-23bda` (project set up 2026-12-17), `newme-salon` (project set up 2026-12-17), `unixs-salon` (project set up 2026-12-26, Basic plan), `rk-salon-647b0` (project set up 2026-12-29), `ellastouch` (project set up 2026-12-30) and `test-salon-ee06a` (a test salon added 2026-10-14
for trying the WhatsApp Business API).** Consequences: every per-project
deploy (rules, indexes) has to be run against ALL of them, and it is easy to ship a
change that silently works only on the salon you happened to test. The login
fallback loop now tries every one of them, so keep each salon's people in
`emailDirectory` (see below) to keep sign-in on the fast path.


**Steps 1 (the database), 2, 4 and the `.env` half of 6 are one command:** `node scripts/new-salon.mjs <projectId>` (`--dry-run` looks only; tests: `node --test scripts/new-salon.test.mjs`). Create the project and enable Email/Password first. It asks for the Project ID again because it replaces that project's rules, refuses a database outside Mumbai, and writes the code entry last, so a failed run can be repeated. Printable version: `plans/onboard-new-salon-checklist.md`. By hand:

1. Create a new Firebase project (Console or `firebase projects:create`), enable Firestore + Email/Password Auth.
2. Deploy `mobile/firestore.rules` and `mobile/firestore.indexes.json` to it: `firebase deploy --only firestore:rules,firestore:indexes --project <newSalonId>`.
3. Create the owner's Firebase Auth account and a matching `employees/{uid}` document (role `OWNER`) plus a `settings/main` document. The operator dashboard's **Add Salon** does all three (plus steps 5 and 6) via `operator-dashboard/src/utils/provisionSalon.js`, relying on the one-time `isBootstrappingOwner()` rule in `firestore.rules` — run it right after step 2, and don't hand-create `settings/main` first or the bootstrap is refused. Manual fallback: do it in the Console, see `firestore_models.dart` for the shapes.
4. Add a `SalonFirebaseConfig` entry for it in `mobile/lib/firebase/salon_directory.dart` with that project's web config, **and** its Android config for the Android app: `firebase apps:create ANDROID "Stylux Android" --package-name com.client.salon.mobile --project <newSalonId>`, then `firebase apps:sdkconfig ANDROID <appId> --project <newSalonId>` and copy `mobilesdk_app_id` / `current_key` into the entry's `androidOptions`. Without it the Android app falls back to the web config, which Firebase may refuse.
5. If the login directory (below) is configured, add the owner's `emailDirectory/{email} -> { salonId }` doc for it too — not required (sign-in falls back to trying every project), but skipping it means every login for this salon pays the full fallback-loop cost.
6. Add the salon's id to `ALLOWED_SALON_IDS` in `directory-project/functions/.env` and redeploy that function (see QR codes above), so the owner can upload QR images.
7. If the operator salon registry (below) is set up, add a `salons/{salonId}` doc for it too — purely for your own reference, the app never reads this.

## The login directory (`salon-saas-87b6a`)

`login_directory.dart` is wired to the `salon-saas-87b6a` Firebase project (`directoryConfigured = true`) — this is a project separate from every salon's own, used only for the fast-path lookup described above, plus the unrelated operator registry below. Its Firestore rules (`mobile/firebase-directory.rules`) are deployed there (deploy again after editing that file: see the scratch-`firebase.json` approach below, since `mobile/firebase.json` points at the per-salon `firestore.rules` instead).

- `emailDirectory/{email} -> { salonId }`: one doc per person who logs in, doc id = the lowercase email. Writes are limited to signed-in operator accounts (the operator dashboard's Add Salon writes the owner's entry) or the Console. That is only safe because public sign-up is **disabled** in this project's Firebase Auth (done 2026-10-06) — never turn it back on, or anyone could create an account and repoint someone's login (see the rules file's comment). `cuts-salon`'s test accounts (`owner@cuts-salon.test`, `employee@cuts-salon.test`) still need their entries added by hand for the fast path to actually apply to them — until then they just take the fallback-loop path silently, same as before wiring this up.
- Going forward, every new salon's owner and, optionally, every new employee needs a matching `emailDirectory` doc added the same way.
- **To deploy rules here without touching `mobile/firebase.json`**: copy `mobile/firebase-directory.rules` to a scratch dir as `firestore.rules`, add a minimal `firebase.json` there (`{"firestore": {"rules": "firestore.rules"}}`), then `firebase deploy --only firestore:rules --project salon-saas-87b6a` from that scratch dir. Deploying from `mobile/` would push the *wrong* rules file (the per-salon one) to this project — that happened once already during setup and had to be corrected.

## Operator salon registry (optional)

A second, unrelated collection in the same directory project (see above): `salons/{salonId}`, a plain reference list of every provisioned salon for whoever operates this SaaS — not read by the app, not involved in login at all. Exists so you don't have to grep `salon_directory.dart` to answer "what salons exist and who owns them."

- Reuses the login directory project (`salon-saas-87b6a`, above) — don't stand up a separate project just for this.
- `mobile/firebase-directory.rules` already locks `salons/{salonId}` to `allow read, write: if false;` (Console/Admin SDK only) — there's no client code path that touches it, so it never needs to be more open than that, unlike `emailDirectory` which the app does read.
- Suggested doc shape per salon (add by hand in the Console, no fixed schema is enforced): `salonName` (string), `ownerName` (string), `ownerEmail` (string), `firebaseConfig` (map — the same fields as the `FirebaseOptions` you put in `salon_directory.dart`: `apiKey`, `appId`, `authDomain`, `projectId`, `storageBucket`, `messagingSenderId`), `createdAt` (timestamp).
- **Yearly maintenance** (the operator dashboard): a salon doc may also carry `ownerPhone`, `yearlyFee` (₹), `paidUntil` ("YYYY-MM-DD") and `payments` [{on, amount, method, note}]. Status (Active / Due in 30 days / Overdue / Not set), the money cards and the late-first order come from `operator-dashboard/src/utils/renewal.js` (`npm test` there); Record payment adds to `payments` and moves `paidUntil` on a year from the old date. Due/overdue rows with an `ownerPhone` get a wa.me renewal reminder (`reminderText`). There is no Delete: "Mark as stopped" sets `stopped` / `stoppedOn` (out of the totals, listed last, Restart undoes it). The salon app never reads any of it.
- Explicitly does **not** store passwords, employee lists, or any salon business data — those stay inside each salon's own isolated project, same as always. This registry is metadata about tenants, not a login mechanism; storing real credentials here would undo the whole point of one-Firebase-project-per-salon (a single leak here would then expose every salon at once instead of one).

## Android app

- Same Flutter code as the web build. Platform-specific pieces use conditional imports: `widgets/open_link*.dart` (url_launcher on Android) and `widgets/csv_export*.dart` (file + share sheet via share_plus on Android).
- Each salon's `SalonFirebaseConfig.androidOptions` (and `_directoryAndroidOptions` in `login_directory.dart`) holds the Android app registered in that project; `platformOptions` picks web or Android.
- `pubspec.yaml` overrides `path_provider_foundation` to 2.4.1: newer versions need Dart native assets (objective_c), which stops `flutter test` running. Web and Android don't use it.
- Building the APK on this machine: the Windows user folder ("Amit's Laptop") has an apostrophe that breaks Java's temp paths. Build with `TEMP`/`TMP` and `-Djdk.net.unixdomain.tmpdir` pointed at a plain folder (e.g. `D:\gradle-tmp`), outside the command sandbox; `android/gradle.properties` already compiles Kotlin in-process. Output: `flutter build apk --release --split-per-abi` -> `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`.
- `main()` creates a `[DEFAULT]` Firebase app (`createDefaultApp`, the login directory's project, used by nothing): Android's Firestore plugin throws `core/no-app` on every read without one, even for a named app. The web doesn't need it.
- `android/build.gradle.kts` applies the Kotlin plugin for `wakelock_plus`, which assumes built-in Kotlin; drop it once `android.builtInKotlin` is on.
- The release APK is still signed with the debug key - fine for installing directly, not for the Play Store or for updating installs signed with a different key.

## Trying changes locally

- `flutter-web` in `.claude/launch.json` runs `mobile/tool/dev.mjs`. **Leave it
  running and never rebuild by hand:** saving a file in `lib/` recompiles only
  what changed (seconds), then refresh the page. Restart it only for a new
  package or asset. A compile error keeps the last good version on screen; look
  in its log.
- Use a `--release` entry (about 50s per change) only for the final look at
  speed, or for a phone on the LAN. Don't run two `flutter test` at the same
  moment: start the second about 15s later, or they clash over one cache file.

## Deployment

- The app is a Flutter web build on Vercel (`mobile/vercel.json` + `mobile/build.sh`). There is no server to deploy or keep alive — Firestore and Firebase Auth are managed services.
- **Rules and indexes do NOT ship with the app.** Vercel auto-deploys the Flutter build on every push to `main`; `firestore.rules` and `firestore.indexes.json` only reach Firebase when someone runs the deploy below by hand. So a push can leave the app expecting rules that production doesn't have yet — the repo looks right, production 403s.

  After any change to `firestore.rules` or `firestore.indexes.json`, from the repo root:

  ```bash
  scripts/deploy-salons.sh rules
  ```

  It runs the rules emulator tests, deploys to the test salon first, asks before the first real salon, goes through every salon in `salon_directory.dart` (so a new salon can't be forgotten) and stops at the first failure. `--dry-run` prints the commands without deploying; `scripts/deploy-salons.sh rules test-salon-ee06a` deploys to the test salon alone. Functions: `scripts/deploy-salons.sh functions` (only salons with a `functions/.env.<salonId>`). The deploy replaces the live ruleset wholesale, so any edit made directly in the Firebase Console is overwritten — change rules in the repo, never in the Console.
- **How this fails when it is missed:** Firestore denies the read and the client logs `permission-denied` / HTTP 403 on `runQuery`/`runAggregationQuery`. Call sites that degrade gracefully (e.g. `countPendingPaymentRequests` in `salon_firestore.dart`, which catches and returns 0) swallow it, so nothing visibly breaks — a badge just silently reads 0. This happened for real: the `paymentRequests` rules landed with the feature on 2026-09-30 but weren't deployed until 2026-10-02, and the owner's pending-settlement badge read 0 the whole time. When one collection 403s in production while an identically-ruled one works, suspect an undeployed ruleset first.

## Releasing (salons are live - follow this every time)

1. **Branch.** Never commit to `main`: it is production, and Vercel deploys every push to it. Work on a branch and open a pull request (the template in `.github/pull_request_template.md` is the checklist).
2. **CI.** GitHub Actions (`.github/workflows/ci.yml`) runs on every pull request and every push to `main`, as three jobs - all three must be green to merge:
   - **App (analyze + tests)** - `flutter analyze --no-fatal-infos` (errors and *warnings*, e.g. an unused import, fail the job; style infos don't) then `flutter test`, Flutter 3.41.7.
   - **Cloud Functions tests** - `npm test` in `mobile/functions/` (Node 22).
   - **Firestore rules (emulator)** - `npm test` in `mobile/rules-test/` against the local emulator on a demo project (Java 21), never a real salon.

   Run the same thing locally before pushing, from `mobile/`: `flutter analyze --no-fatal-infos && flutter test`, then `(cd functions && npm test)` and `(cd rules-test && npm test)`.

   **`main` is protected** by the GitHub ruleset "Protect main" (Settings > Rules > Rulesets, active since 2026-10-31): changes only through a pull request (0 approvals required - a solo developer can't approve their own PR), the three checks above must pass, no force pushes, no deleting `main`, no bypass list. If a check name changes in `ci.yml`, update the ruleset's required checks too or every PR waits forever. The GitHub CLI (`gh`) isn't installed on the dev machine, so PRs are opened from the compare link: `https://github.com/connect-inferno/Cuts-Salon/compare/main...<branch>?expand=1`.
3. **Staging = the test salon.** Try the change on the branch's Vercel preview link signed in to `test-salon-ee06a` only - a preview build still knows every real salon, so a real login there edits real data. Rules/functions changes go to the test salon first: `scripts/deploy-salons.sh rules test-salon-ee06a`.
4. **Deploy order** (the thing that has broken production before):
   - rules that only *allow more* -> `scripts/deploy-salons.sh rules` **before** merging;
   - rules that *restrict* -> merge, wait for Vercel to finish, then deploy the rules straight away;
   - functions -> after the rules, `scripts/deploy-salons.sh functions`.
5. **Merge** (outside salon hours if the change is risky). Vercel deploys the app.
6. **Rollback:** app - Vercel > Deployments > previous one > "Promote to production"; rules - check out the previous commit's `mobile/firestore.rules` and deploy it with the script (the Console also keeps a ruleset history); functions - redeploy the previous commit. Data migrations must be safe to re-run and never destructive (see `moveLegacyPay`).
