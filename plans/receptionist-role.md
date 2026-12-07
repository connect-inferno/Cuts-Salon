# Receptionist role - plan

## What the receptionist can do

A new role, `RECEPTIONIST`, tied to **one branch** (the `branchId` every
employee already has).

| Can | Can't |
|---|---|
| Create bills, **only for her own branch** | See Home figures, Reports, P&L, expenses |
| Change a price / give a discount, **with a typed reason** | See anyone's salary or commission % |
| Add and edit clients | Change services, prices, settings, team |
| Collect dues on her branch's bills | Erase clients, confirm staff payment requests |
| Use package credit, sell packages (her branch) | Bill another branch |
| Clock in/out by QR, see her own pay (like staff) | |

## How it works (no Cloud Functions, commission % hidden)

**Her phone writes the bill. Your phone finishes it.**

1. The receptionist saves the bill, its lines, the invoice number, the client's
   visit count, stock, package balance and any dues payment, just as the owner's
   bill does now. It also saves `settled: false`.
   She **does not** write commission, sales-target progress, or the daily or
   monthly figures, because all of those need the stylists' commission %.
2. The next time **the owner's app opens**, before Home loads, it finds every
   `settled: false` bill, payment and package sale and, for each one in a
   single transaction:
   - writes the commission records (commission % comes from `employeePay`,
     which only the owner can read)
   - adds the bill to `dailyStats` / `monthlyStats` for **the day the bill was
     made**, not the day it was settled
   - moves sales-target progress
   - sets `settled: true`. Running it twice can never count a bill twice.
3. The rollup and commission maths come from the **same code** the owner's
   `createBill` uses now. It is pulled into one shared function, so the
   numbers can't drift apart.

Known limit: staff see commission from reception bills only after you've
opened the app (usually the same day). Your Home is always right, because
settling runs before Home loads.

## Nothing changes for the owner or for staff

- The owner's `createBill` keeps writing exactly what it writes today. Its
  bills have no `settled` field, and the app treats "no field" as settled.
- Existing data needs no migration: no prices, bills, pay or figures change.
- The rules changes are **additive only**: new `isReceptionist()` permissions,
  plus four narrow owner updates for settling (below). No existing `allow` gets
  stricter, so deploying the rules first can't break the live app.

## Changes

### `firestore.rules` (+ a rules test for each)
- `isReceptionist()` = active employee with role `RECEPTIONIST`; `myBranch()` =
  her `branchId`.
- **bills create:** receptionist, `branchId == myBranch()`, `createdBy == uid`,
  `settled == false`.
- **bills/items create:** receptionist, parent bill is hers (getAfter),
  `calculatedCommission == 0`.
- **bills/payments create:** receptionist, the bill's branch is hers,
  `receivedBy == uid`, `settled == false`.
- **counters/invoices:** receptionist may read and +1 (same rule as owner).
- **customers create/update:** receptionist too, but never `erasedAt` /
  `erasureDone`.
- **inventoryItems update:** receptionist may only lower `stockCount`.
- **clientPackages:** receptionist may read; create (own branch,
  `settled: false`); and lower the balance (same rule as owner).
- **Owner's settling updates:** bill `settled` false -> true only; item
  `calculatedCommission` once, while its bill is unsettled; payment and package
  `settled` false -> true only.
- Not opened to her: `employeePay`, `dailyStats`, `monthlyStats`,
  `commissionRecords` (other than her own), `salesTargets` (other than her own),
  `expenses`, `settings` writes.
- `firestore.indexes.json`: a collection-group index on `payments.settled` (to
  find unsettled dues payments).

### App (`mobile/lib`)
- `auth_state.dart`: `isReceptionist`, `canBill` (owner or receptionist).
- `app_data_provider.dart`: `createBill`, `recordPayment`, `addCustomer`,
  `updateCustomer`, `sellPackage` accept the receptionist (`_requireBiller()`).
  Her bills must use her branch. A changed price or a discount needs a reason.
- `salon_firestore.dart`:
  - a receptionist variant of `createBill`'s write (no commission, rollups or
    targets; `settled: false`; reason saved on the line)
  - the shared rollup/commission helper pulled out of `createBill`
  - `settlePending()` for the owner
- `firestore_app_data.dart`: the owner's `loadAppData` runs `settlePending()`
  first. If it fails, it logs the error and loads anyway, and the next open
  tries again. The receptionist loads like staff (own records only), plus
  clients, packages and her branch's bills.
- `router.dart` + a receptionist shell, built from the existing owner screens
  (no new designs):
  - New Bill, branch fixed to hers, stylists from her branch
  - Clients, with Dues and packages
  - Attendance (QR punch) and My pay, as staff have now
  - Menu
- **Team > Add:** a "Role: Stylist / Receptionist" choice. Branch is already
  required there. The team list shows "Receptionist".
- Bill detail shows "Billed by <name>" and the price-change reason.
- `CLAUDE.md`: a short "Receptionist role" section, plus an update to "Staff
  don't bill".

## Testing (test salon only: `test-salon-ee06a`)

**Before any code (baseline).** You sign in to the test salon as owner in the
browser pane; I read and note:
1. Prices of a few services and products, and their stock.
2. Today's Home figures, this month's Reports figures, and one stylist's
   pending commission.
3. One owner test bill (fixed services, stylist and client) with its total, GST
   and commission, and how much Home and Reports moved.

**After building (local build, signed in to the test salon only):**
1. The same prices, stock and figures as the baseline: nothing moved without a
   bill.
2. The same owner test bill again gives identical total, GST, commission and
   Home/Reports changes.
3. Team > Add Receptionist (Branch A). She bills the **same** services, then
   the owner opens the app: commission and figures match the owner's bill
   exactly.
4. She can't open Home, Reports, pay or settings, and can't bill Branch B.
   This is tested in the app and in the rules tests.
5. `flutter analyze --no-fatal-infos && flutter test`, functions tests, and the
   rules tests (every existing test passes unchanged, plus the new ones).

## Release order
1. Rules + index: `scripts/deploy-salons.sh rules test-salon-ee06a`, run the
   checks above, then `scripts/deploy-salons.sh rules` for all salons. They're
   additive, so this is safe before merging.
2. Open a PR, get CI green, merge. Vercel deploys the app.
3. Add a real receptionist only after that. Add her to `emailDirectory` for
   fast sign-in.
