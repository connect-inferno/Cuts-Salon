# Onboarding a new salon — checklist

Written 2026-12-12 for the onboarding on 2026-12-13. Tick each box as you go.
Replace `NEW-ID` below with the salon's project ID (e.g. `glow-salon`).

## Tonight / before you start

- [ ] **Save the current work first.** `feat/help-support` has a lot of uncommitted work.
      Commit and push it so nothing gets mixed into the new-salon change.
- [ ] Firebase CLI is logged in (checked 2026-12-12: yes, the operator Google account).
- [ ] Collect from the salon:
  - Salon name (as it should show in the app)
  - Owner's full name, **email** (their login), phone
  - A password for the owner (they type it in, or you set one and they change it)
  - Branch name(s) and address
  - Yearly maintenance fee and the start date
  - Their service menu / price list (photo or PDF)
  - Receptionist name + email, if they have one
  - GSTIN, only if they charge GST

## Part A — Firebase Console (about 10 minutes)

- [ ] 1. console.firebase.google.com → **Add project** → name it. Note the **Project ID** (= `NEW-ID`).
      Google Analytics: off.
- [ ] 2. **Build → Firestore Database → Create database** → location **asia-south1 (Mumbai)** →
      Production mode.
- [ ] 3. **Build → Authentication → Get started → Sign-in method → Email/Password → Enable**.
- [ ] 4. **Project settings → Your apps → Web (</>)** → nickname "Stylux web" → Register →
      copy the `firebaseConfig = {...}` block somewhere.
- [ ] 5. Don't create any documents by hand.

## Part B — rules (terminal, from the `mobile` folder)

- [ ] 6. Deploy rules and indexes to the new project:
      `firebase deploy --only firestore:rules,firestore:indexes --project NEW-ID`
      (`scripts/deploy-salons.sh` won't work yet: it only knows salons already in the code.)

## Part C — operator dashboard

- [ ] 7. Start the dashboard (`operator-dashboard` in the browser pane), sign in.
- [ ] 8. **Add Salon**: Salon ID = `NEW-ID`, name, owner name / email / password / phone,
      **yearly fee + paid until**, paste the config from step 4 → Save.
      Success toast = owner login + profile + settings + fast-login entry are all made.
      "Permission denied" = step 6 wasn't done.

## Part D — the app's code (new branch from `main`, NOT feat/help-support)

- [ ] 9. `git switch main && git pull && git switch -c onboard/NEW-ID`
- [ ] 10. Dashboard → **View / copy config** on the new salon → copy the Dart snippet into
      `mobile/lib/firebase/salon_directory.dart`.
- [ ] 11. Android (only if they'll use the Android app):
      `firebase apps:create ANDROID "Stylux Android" --package-name com.client.salon.mobile --project NEW-ID`
      then `firebase apps:sdkconfig ANDROID <appId> --project NEW-ID` → copy `mobilesdk_app_id`
      and `current_key` into the entry's `androidOptions`.
- [ ] 12. Add `NEW-ID` to `ALLOWED_SALON_IDS` in `directory-project/functions/.env`, then from
      `directory-project`: `firebase deploy --only functions --project salon-saas-87b6a`
      (QR uploads).
- [ ] 13. Update CLAUDE.md's "Current status" line under *Onboarding a new salon* (four salons now).
- [ ] 14. Commit, push, open the PR
      (https://github.com/connect-inferno/Cuts-Salon/compare/main...onboard/NEW-ID?expand=1),
      wait for 3 green checks, merge. Vercel puts it live in a few minutes.

## Part E — first sign-in with the owner (together)

- [ ] 15. Owner signs in on stylux (their phone). The app makes **Main Branch** by itself —
      rename it in Profile → Branches, add more branches if needed.
- [ ] 16. Profile → Business: salon name, address, phone, GST (only with a GSTIN).
- [ ] 17. Menu → Services: add their menu (or send us the price list to load it in bulk).
- [ ] 18. Team → Add: receptionist / stylists, then set each stylist's salary and commission.
- [ ] 19. Profile: payment QR and Google review QR (needs step 12).
- [ ] 20. Help & support → "Add Stylux to your home screen" on their phone.
- [ ] 21. Make one test bill, then show them Bills → it's there. (Or skip, to keep their data clean.)

## If something goes wrong

| What you see | Why | Fix |
|---|---|---|
| Add Salon: "permission denied" | Rules not deployed | Step 6, then Add Salon again |
| Add Salon: settings already exist | A doc was made by hand | Delete `settings/main` in the Console, retry |
| Owner can sign in but app says salon not found | Step 10 not live yet | Wait for Vercel after merging |
| QR upload refused | Step 12 not deployed | Deploy the function |
| Login slow (5–10 s) | Owner email missing from fast-login list | Edit the salon in the dashboard → Save (re-adds it) |
