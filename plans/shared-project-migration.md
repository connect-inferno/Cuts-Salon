# Plan: move every salon into one shared Firebase project

Status: proposal, not started. Today each salon has its own Firebase project
(`cuts-salon`, `instyle-salon`, `test-salon-ee06a`) plus the directory project
`salon-saas-87b6a`. This plan moves them into one project, salon by salon,
without losing data or breaking a salon that is open for business.

## Why

- One deploy of rules, indexes and functions instead of one per salon.
- A new salon is a document, not an app release (`salon_directory.dart`).
- One sign-in, so no email directory and no fallback loop.
- One place for support, billing and totals across salons.

## The shape after the move

- **One project:** the existing `salon-saas-87b6a` (it already has Hosting,
  Storage, the QR function and the directory), or a fresh one. Decide in
  step 1.
- **Data:** everything a salon has today moves under its own document:
  `salons/{salonId}/{collection}/{id}`, using the same 26 collections
  (`bills`, `customers`, `employees`, `settings`, `dailyStats`, ...) with
  the same document shapes and ids. Only the path changes.
- **Logins:** one Firebase Auth user per person. Each carries a custom
  claim `{ salonId, role }`, set by a Cloud Function, never by the app.
- **Rules:** every rule gets one extra check first:
  `request.auth.token.salonId == salonId`. Everything inside a salon stays
  as it is today (owner-only writes, staff read only their own records,
  receptionist on her branch).
- **Big clients:** a chain that wants its own project can still have one.
  The app keeps the ability to point at a separate project.

## Steps

### 1. Decide and set up (1-2 days)
1. Choose the project: reuse `salon-saas-87b6a` or create `stylux-main`.
   Recommendation: a fresh project, so salon data never shares a project
   with the public website's Hosting.
2. Turn on the Blaze plan, Firestore (same region as today), Email/Password
   Auth with public sign-up **off**.
3. Write down each salon's current monthly reads and writes from the
   Console, to compare costs afterwards.

### 2. Rules for the new layout (3-4 days)
1. Copy `firestore.rules` and wrap every `match` in
   `match /salons/{salonId} { ... }`.
2. Add `inSalon(salonId)` (the claim matches) and use it in every rule's
   helper (`isOwner`, `isStaff`, `isReceptionist`...), so a person from
   salon A can never read or write salon B, even with a guessed id.
3. Owner and role checks read `salons/{salonId}/employees/{uid}`, the same
   as today, so deactivating someone still works instantly.
4. Rules tests (`mobile/rules-test`): run every existing case under a
   salon path, and add cross-salon cases: salon A's owner, staff and
   receptionist are refused on every collection of salon B.
   **Gate:** all tests pass before any code changes.

### 3. Login claims (2 days)
1. A Cloud Function `setSalonClaims` (callable, operator-only), plus a
   trigger on `salons/{salonId}/employees/{uid}` writes that keeps
   `{ salonId, role }` in step with the roster.
2. The operator dashboard's Add Salon creates the salon doc, the owner's
   login and its claim in the new project (replaces `provisionSalon.js`'s
   per-project flow).
3. Adding staff in the app calls a function to create the login, since the
   app can't set claims itself.

### 4. App changes (4-6 days)
1. `SalonFirestore`: every `collection('x')` becomes
   `doc('salons/$salonId').collection('x')`. It's one place
   (about 116 calls in `salon_firestore.dart`), so make it a helper
   `_col('x')` first, then change the helper.
2. `SalonAuth` / `auth_provider.dart`: sign in once to the shared project
   and read `salonId` from the token's claims. Keep the old multi-project
   path behind a flag (`useSharedProject`) until every salon has moved.
3. `salon_qr.dart` and the QR upload function: check the salon from the
   claim instead of a token from another project.
4. `firestore.indexes.json`: same indexes, under collection group scope
   where needed.
5. `flutter analyze` + `flutter test` green; add tests for the path helper.

### 5. Cloud Functions (2-3 days)
1. WhatsApp functions trigger on `salons/{salonId}/bills/{id}` and loop
   over salons in the daily job.
2. Each salon's Meta token stays a secret, named per salon
   (`WHATSAPP_TOKEN_<salonId>`), so one salon's token never sends another's
   messages. Phone number ids move from `.env.<salonId>` to a
   function-only doc per salon.
3. Unit tests (`functions/`) updated and green.

### 6. Migration script (3-4 days)
A Node script with the Admin SDK, run by hand, per salon:
1. Read every collection (and subcollections: `bills/*/items`,
   `bills/*/payments`) from the old project.
2. Write to `salons/{salonId}/...` in the new one with the **same ids**
   and fields, timestamps kept as they are.
3. Export Auth users from the old project (`firebase auth:export`,
   password hashes included), import them into the new one
   (`auth:import` with the same hash settings), so **nobody needs a new
   password**. Uids stay the same, so `employees/{uid}` keeps working.
4. Set each user's claim.
5. Verify: count of documents per collection, sum of bill totals, last
   invoice number - old and new must match. Print a report.
6. Safe to re-run: it overwrites with the same data, never deletes.

### 7. Move the test salon (1 day + a week of use)
1. Freeze `test-salon-ee06a` (no use for an hour), run the script, check
   the report.
2. Deploy the app with `useSharedProject` on for that salon only.
3. Test everything on the Vercel preview: billing, dues, packages,
   attendance QR, receptionist, appointments, Reports, WhatsApp, erase a
   client, CSV export. Use it for a week.

### 8. Move the real salons, one at a time (1 evening each)
For `instyle-salon`, then `cuts-salon`:
1. Tell the owner the time (after closing). Take a Firestore export of
   the old project as a backup (`gcloud firestore export`).
2. Put the old project's rules into read-only for that evening.
3. Run the script, check the report against the old counts and totals.
4. Switch that salon to the shared project, sign in as the owner and as a
   staff member, make one test bill and remove it via the usual path.
5. Next morning, check with the owner that yesterday's totals look right.

**Rollback** for a salon: switch it back to its old project (still
untouched apart from read-only rules) and lift the read-only rules. Only
bills made after the switch would need copying back by hand, which is why
each move is done after closing.

### 9. Clean up (1-2 days, a month later)
1. Remove the old multi-project code path, `salon_directory.dart` entries,
   the email directory lookup and `deploy-salons.sh`'s per-salon loop.
2. Keep the old projects read-only for 3 months as a backup, then delete
   them (after a final export).
3. Update `CLAUDE.md`: multi-tenancy model, deploy steps, onboarding.

## Time

About 3-4 weeks of work in total, plus a week of the test salon running on
the new setup before any real salon moves.

## Risks and how this plan handles them

| Risk | Handled by |
| --- | --- |
| A rule mistake shows one salon's data to another | Cross-salon rules tests in step 2; claims set only by functions |
| Lost or changed data | Same ids, re-runnable script, count and total checks, backup export before each move |
| People locked out | Auth import keeps passwords and uids; old project kept for rollback |
| A salon's bad night | Moves after closing, one salon at a time, test salon first |
| One salon's load affects others | Firestore scales per collection; watch the shared quota and billing alerts |
| One bill for everyone | Budget alerts; usage per salon from the rollup docs for charging salons |

## Not in this plan

- Changing any document shape or business logic: only paths and login move.
- The laptop redesign or any new feature.
