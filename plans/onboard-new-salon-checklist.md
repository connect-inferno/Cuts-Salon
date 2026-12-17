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

## Part A — Firebase Console (about 3 minutes)

- [ ] 1. console.firebase.google.com → **Add project** → name it. Note the **Project ID** (= `NEW-ID`).
      Google Analytics: off.
- [ ] 2. **Build → Authentication → Get started → Sign-in method → Email/Password → Enable**.
- [ ] 3. Don't create anything else by hand. The script makes the database and the apps.

## Part B — one command (terminal, from the repo's main folder)

Use a new branch from an up-to-date `main` (the script must be merged there first):
`git switch main`, `git pull`, `git switch -c onboard/NEW-ID`

- [ ] 4. Look first, changes nothing: `node scripts/new-salon.mjs NEW-ID --dry-run`
- [ ] 5. Run it: `node scripts/new-salon.mjs NEW-ID`
      It makes the database (Mumbai), deploys the rules, registers the web and Android apps, and adds
      the salon to the app's code and the QR list. If a step fails, fix what it says and run it again.
- [ ] 6. Keep the `firebaseConfig` it prints for the next part.

## Part C — operator dashboard

- [ ] 7. Start the dashboard (`operator-dashboard` in the browser pane), sign in.
- [ ] 8. **Add Salon**: Salon ID = `NEW-ID`, name, owner name / email / password / phone,
      **yearly fee + paid until**, paste the config from step 6 → Save.

## Part D — put it live

- [ ] 9. QR uploads, from `directory-project`:
      `firebase deploy --only functions --project salon-saas-87b6a`
- [ ] 10. Update CLAUDE.md's "Current status" line under *Onboarding a new salon*.
- [ ] 11. Commit, push, open the PR
      (https://github.com/connect-inferno/Cuts-Salon/compare/main...onboard/NEW-ID?expand=1),
      wait for 3 green checks, merge. Vercel puts it live in a few minutes.

## Part E — first sign-in with the owner (together)

- [ ] 12. Owner signs in on stylux (their phone). The app makes **Main Branch** by itself —
      rename it in Profile → Branches, add more branches if needed.
- [ ] 13. Profile → Business: salon name, address, phone, GST (only with a GSTIN).
- [ ] 14. Menu → Services: add their menu (or send us the price list to load it in bulk).
- [ ] 15. Team → Add: receptionist / stylists, then set each stylist's salary and commission.
- [ ] 16. Profile: payment QR and Google review QR (needs step 9).
- [ ] 17. Help & support → "Add Stylux to your home screen" on their phone.
- [ ] 18. Make one test bill, then show them Bills → it's there. (Or skip, to keep their data clean.)

## If something goes wrong

| What you see | Why | Fix |
|---|---|---|
| Add Salon: "permission denied" | Rules not deployed | Step 5, then Add Salon again |
| Add Salon: settings already exist | A doc was made by hand | Delete `settings/main` in the Console, retry |
| Owner can sign in but app says salon not found | Step 11 not live yet | Wait for Vercel after merging |
| QR upload refused | Step 9 not deployed | Deploy the function |
| Login slow (5–10 s) | Owner email missing from fast-login list | Edit the salon in the dashboard → Save (re-adds it) |
