# Receptionist role: baseline (before any code change)

Recorded 2026-12-07 on `test-salon-ee06a` (the test salon). The owner was
signed in to a local release build of `feat/data-retention` at commit
`3b74841`. The full Firestore snapshot after the test bill is in
`plans/baseline-test-salon-after-owner-bill.local.json` (git-ignored because
it holds test clients' phone numbers).

## Salon state before the test bill

- **Branches:** Main Branch (`YJnPjHv0JA5wmGdyyRa0`), cuts 2 (`gG9ZZrHj7oTEmYKymMVD`)
- **Team:**
  - Amit Lad: OWNER, pay 0 / 0% / 0%
  - amit: EMPLOYEE, Main Branch, base salary 25,000, service 15%, product 5%
- **Settings:** GST off (rate 0), daily target 6,000, WhatsApp on
- **Catalogue:** 157 services (e.g. Haircut ₹350, Men's Cut ₹230)
- **Products:** Hair Gel ₹250, cost ₹150, 6 in stock
- **Invoice counter:** 22
- **Pending commission:** amit ₹150, owner ₹0
- **December so far** (`monthlyStats/2026-12`): sales 3,050, 5 bills, commission 75
- **Packages:** Priya Test, credit 6,000, balance 2,600
- **Client "Amit Lad":** 7 visits, spent 7,294, owes 700

## Test bill: INV-0023 (owner, today's code)

The bill: client Amit Lad, stylist amit, Main Branch, Cash. Haircut ₹350 and
Hair Gel ×1 ₹250, with a 10% bill discount.

What the bill wrote:
- **Bill:** subTotal 600, discount 60, tax 0, final 540, paid 540, method CASH
- **Item lines:** Haircut, commission 52.50 (15% of 350); Hair Gel, commission 12.50 (5% of 250)
- **Commission records:** 2 PENDING, 52.5 and 12.5
- **Invoice counter:** 22 → 23
- **Stock:** Hair Gel 6 → 5
- **Client:** visits 7 → 8, spent 7,294 → 7,834, reminderDueOn → 2027-01-06
- **`dailyStats/2026-12-07`** (new):
  - sales 540, billCount 1, collected_CASH 540, outstanding 0
  - discount 60, commission 65
  - serviceSales 350, productSales 250, productCost 150, productUnits 1, serviceCount 1
  - byStaff amit 600, staffBills amit 1, byBranch Main 540, byHour 11 → 1
- **`monthlyStats/2026-12`:**
  - sales 3,050 → 3,590, billCount 5 → 6, commission 75 → 140, discount +60
  - serviceSales 3,050 → 3,400, productSales +250, productCost +150
  - byStaff amit 500 → 1,100, slot `1_11` +1
- **WhatsApp:** `wa.receipts` 5 → 6 (receipt sent to the client Amit Lad)

Note: `byStaff` counts lines before the bill discount (600), while `sales`
counts after it (540). That's how the code works today; keep it.

## What "nothing affected" means after the change

1. Before any new bill, the post-change snapshot equals the JSON above.
   Every price, stock count, pay record, figure and counter is the same.
2. The same owner bill again (same client, stylist, services, product, 10%,
   Cash) gives the same bill amounts, commission 52.5 + 12.5, and the same
   rollup changes. Only ids, times and the next invoice number differ.
3. A receptionist bill with the same inputs, after the owner's app settles
   it, gives exactly these same amounts, commission and rollup changes.

## Result (2026-12-07, new code)

1. Loading the app before any bill: no document changed.
2. Owner bill INV-0024 (same inputs): same amounts, commission 52.5 + 12.5,
   same rollup changes as INV-0023.
3. Receptionist "Front Desk Test" (Main Branch) billed INV-0025 with the same
   inputs and a discount reason. Saved with `settled: false`, item commission
   0, no rollups or commission records; she can't read `dailyStats`.
   After the owner opened the app it was settled: item commission 52.5 / 12.5,
   2 PENDING commission records, `dailyStats` sales +540, commission +65,
   discount +60, serviceSales +350, productSales +250, productCost +150,
   byStaff amit +600, byHour 11 +1; `monthlyStats` the same plus slot `1_11`
   +1; counter 24 -> 25, Hair Gel stock 4 -> 3, client +1 visit +540,
   `wa.receipts` +1; bill `settled: true`. Reopening the app changed nothing.
4. Found and fixed in testing: the front desk saw a dead "Reports" link in
   bill History and a "+ New" (add to menu) button in the pickers; both are
   hidden for her now.
