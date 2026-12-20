import { readFileSync } from 'node:fs';
import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import {
  doc, getDoc, setDoc, updateDoc, deleteDoc, collection, query, where, getDocs, writeBatch,
  serverTimestamp, Timestamp, getCountFromServer, deleteField, runTransaction, orderBy, startAfter, limit, documentId,
} from 'firebase/firestore';

const rules = readFileSync(process.argv[2] || new URL("../firestore.rules", import.meta.url), "utf8");
const env = await initializeTestEnvironment({
  projectId: 'demo-salon-rules',
  firestore: { rules, host: '127.0.0.1', port: 8080 },
});

let pass = 0, fail = 0;
async function t(name, p) {
  try { await p; pass++; console.log('  ok  ', name); }
  catch (e) { fail++; console.log('  FAIL', name, '-', e.message.split('\n')[0]); }
}

const today = new Date(); const midnight = new Date(today.getFullYear(), today.getMonth(), today.getDate());
const yesterdayMidnight = new Date(today.getFullYear(), today.getMonth(), today.getDate() - 1);
const ymd = (d) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;

const LIVE = 'L'.repeat(24), PREV = 'P'.repeat(24), STALE = 'S'.repeat(24), OLDPREV = 'O'.repeat(24);
const punch = (extra) => ({ employeeId: 'emp1', date: Timestamp.fromDate(midnight), clockIn: serverTimestamp(), clockOut: null, status: 'PRESENT', ...extra });

async function seed() {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    const emp = (role, active, extra = {}) => ({ role, active, name: role, baseSalary: 20000, ...extra });
    await setDoc(doc(db, 'employees/owner1'), emp('OWNER', true));
    await setDoc(doc(db, 'employees/emp1'), emp('EMPLOYEE', true));
    await setDoc(doc(db, 'employees/emp2'), emp('EMPLOYEE', true));
    await setDoc(doc(db, 'employees/gone'), emp('EMPLOYEE', false));
    await setDoc(doc(db, 'employees/rec1'), emp('RECEPTIONIST', true, { branchId: 'br1' }));
    await setDoc(doc(db, 'employees/recGone'), emp('RECEPTIONIST', false, { branchId: 'br1' }));
    await setDoc(doc(db, 'settings/main'), { salonName: 'Test' });
    for (const id of ['emp1', 'emp2']) {
      await setDoc(doc(db, `salaryRecords/s_${id}`), { employeeId: id, month: 9, year: 2026 });
      await setDoc(doc(db, `commissionRecords/c_${id}`), { employeeId: id, status: 'PENDING' });
      await setDoc(doc(db, `attendanceRecords/${id}_2026-10-01`), { employeeId: id, status: 'PRESENT', date: Timestamp.fromDate(new Date(2026, 9, 1)) });
      await setDoc(doc(db, `salesTargets/t_${id}`), { employeeId: id, progressValue: 0, status: 'ACTIVE', targetValue: 1000 });
      await setDoc(doc(db, `paymentRequests/pr_${id}`), { requestedBy: id, status: 'PENDING', amount: 100 });
      await setDoc(doc(db, `employeePay/${id}`), { baseSalary: 20000, serviceCommissionPct: 10, productCommissionPct: 5 });
    }
    await setDoc(doc(db, 'bills/b1'), { customerId: 'cu1', finalAmount: 500 });
    const ago = (s) => Timestamp.fromMillis(Date.now() - s * 1000);
    for (const b of ['br1', 'br2', 'br3', 'brNew']) await setDoc(doc(db, `branches/${b}`), { name: b, active: true });
    // br1: live code issued 5s ago, previous one 35s ago (still in its 45s grace).
    await setDoc(doc(db, 'attendanceQr/br1'), { token: LIVE, issuedAt: ago(5), prevToken: PREV, prevIssuedAt: ago(35) });
    // br2: the owner's screen went off two minutes ago - nothing valid.
    await setDoc(doc(db, 'attendanceQr/br2'), { token: STALE, issuedAt: ago(120) });
    // br3: previous code is 50s old - past its grace.
    await setDoc(doc(db, 'attendanceQr/br3'), { token: 'x'.repeat(24), issuedAt: ago(20), prevToken: OLDPREV, prevIssuedAt: ago(50) });
    // emp1 started a night shift yesterday evening and is still on it.
    await setDoc(doc(db, `attendanceRecords/emp1_${ymd(yesterdayMidnight)}`), {
      employeeId: 'emp1', date: Timestamp.fromDate(yesterdayMidnight), clockIn: ago(4 * 3600), clockOut: null, status: 'PRESENT',
    });
    // emp2's day already has a status-only record (owner confirmed the roster first).
    await setDoc(doc(db, `attendanceRecords/emp2_${ymd(today)}`), { employeeId: 'emp2', status: 'PRESENT', date: Timestamp.fromDate(midnight), confirmed: true });
    await setDoc(doc(db, 'inventoryItems/i1'), { name: 'Gel', stockCount: 5, price: 100 });
    await setDoc(doc(db, 'inventoryItems/i2'), { name: 'Wax', stockCount: 10, price: 100, branchStock: { br1: 4, br2: 6 } });
    await setDoc(doc(db, 'services/sv1'), { name: 'Cut', price: 200 });
    await setDoc(doc(db, 'counters/invoices'), { last: 5 });
    await setDoc(doc(db, 'dailyStats/2026-10-01'), { revenue: 500 });
    await setDoc(doc(db, 'monthlyStats/2026-10'), { sales: 500 });
    await setDoc(doc(db, 'customers/cu1'), { name: 'Client', phone: '9999999999' });
    // cuGone: erased (eraseCustomer's first step done), bills and log not yet scrubbed.
    await setDoc(doc(db, 'customers/cuGone'), { name: 'Removed client', phone: '', erasedAt: Timestamp.now() });
    await setDoc(doc(db, 'bills/b3'), { customerId: 'cuGone', customerName: 'Old Name', finalAmount: 700 });
    await setDoc(doc(db, 'bills/b4'), { customerId: 'cu1', customerName: 'Client', finalAmount: 400 });
    await setDoc(doc(db, 'whatsappLog/wl1'), { kind: 'receipt', customerId: 'cuGone', customerName: 'Old Name', to: '919999999999', status: 'sent' });
    await setDoc(doc(db, 'whatsappLog/wl2'), { kind: 'receipt', customerId: 'cu1', customerName: 'Client', to: '919999999998', status: 'sent' });
    await setDoc(doc(db, 'expenses/e1'), { title: 'Rent', amount: 1000 });
    await setDoc(doc(db, 'discountRequests/d1'), { status: 'PENDING' });
  });
}

await seed();

console.log('Stranger (self-signed-up account, no employee record)');
{
  const db = env.authenticatedContext('stranger').firestore();
  await t('cannot list the staff roster', assertFails(getDocs(collection(db, 'employees'))));
  await t('cannot read an employee record', assertFails(getDoc(doc(db, 'employees/emp1'))));
  await t('can ask for its own (missing) record', assertSucceeds(getDoc(doc(db, 'employees/stranger'))));
  await t('cannot read customers', assertFails(getDocs(collection(db, 'customers'))));
  await t("cannot read anyone's pay", assertFails(getDoc(doc(db, 'employeePay/emp1'))));
  await t('cannot make itself an employee', assertFails(setDoc(doc(db, 'employees/stranger'), { role: 'OWNER', active: true })));
}

console.log('Deactivated employee');
{
  const db = env.authenticatedContext('gone').firestore();
  await t('can read own record (to be told why)', assertSucceeds(getDoc(doc(db, 'employees/gone'))));
  await t('cannot list the roster', assertFails(getDocs(collection(db, 'employees'))));
  await t('cannot read settings', assertFails(getDoc(doc(db, 'settings/main'))));
  await t('cannot read own salary', assertFails(getDocs(query(collection(db, 'salaryRecords'), where('employeeId', '==', 'gone')))));
}

console.log('Active employee (emp1)');
{
  const db = env.authenticatedContext('emp1').firestore();
  await t('can list the roster', assertSucceeds(getDocs(collection(db, 'employees'))));
  await t('can read own salary slips', assertSucceeds(getDocs(query(collection(db, 'salaryRecords'), where('employeeId', '==', 'emp1')))));
  await t('cannot read everyone\'s salary slips', assertFails(getDocs(collection(db, 'salaryRecords'))));
  await t('cannot read a coworker\'s slip', assertFails(getDoc(doc(db, 'salaryRecords/s_emp2'))));
  await t('can read own commissions', assertSucceeds(getDocs(query(collection(db, 'commissionRecords'), where('employeeId', '==', 'emp1'), where('status', '==', 'PENDING')))));
  await t('cannot read a coworker\'s commissions', assertFails(getDocs(query(collection(db, 'commissionRecords'), where('employeeId', '==', 'emp2')))));
  await t('cannot create a commission', assertFails(setDoc(doc(db, 'commissionRecords/fake'), { employeeId: 'emp1', amount: 9999, status: 'PENDING' })));
  await t('can read own attendance', assertSucceeds(getDocs(query(collection(db, 'attendanceRecords'), where('employeeId', '==', 'emp1')))));
  await t('cannot read all attendance', assertFails(getDocs(collection(db, 'attendanceRecords'))));
  await t('cannot read a coworker\'s day', assertFails(getDoc(doc(db, 'attendanceRecords/emp2_2026-10-01'))));
  await t('can check today\'s (missing) record before punching', assertSucceeds(getDoc(doc(db, `attendanceRecords/emp1_${ymd(today)}`))));
  const mine = doc(db, `attendanceRecords/emp1_${ymd(today)}`);
  await t('cannot read the attendance QR code', assertFails(getDoc(doc(db, 'attendanceQr/br1'))));
  await t('cannot write the attendance QR code', assertFails(setDoc(doc(db, 'attendanceQr/br1'), { token: 'z'.repeat(24), issuedAt: serverTimestamp() })));
  await t('cannot clock in without scanning', assertFails(setDoc(mine, punch({}))));
  await t('cannot clock in with a made-up code', assertFails(setDoc(mine, punch({ clockInQrToken: 'q'.repeat(24), clockInQrBranchId: 'br1' }))));
  await t('cannot clock in with an expired code', assertFails(setDoc(mine, punch({ clockInQrToken: STALE, clockInQrBranchId: 'br2' }))));
  await t('cannot clock in with a code past its grace', assertFails(setDoc(mine, punch({ clockInQrToken: OLDPREV, clockInQrBranchId: 'br3' }))));
  await t('cannot use a live code with the wrong branch', assertFails(setDoc(mine, punch({ clockInQrToken: LIVE, clockInQrBranchId: 'br3' }))));
  await t('can clock in with the live code', assertSucceeds(setDoc(mine, punch({ clockInQrToken: LIVE, clockInQrBranchId: 'br1' }))));
  await t('cannot clock out without scanning', assertFails(updateDoc(mine, { clockOut: serverTimestamp() })));
  await t('can clock out with the code that just changed', assertSucceeds(updateDoc(mine, { clockOut: serverTimestamp(), clockOutQrToken: PREV, clockOutQrBranchId: 'br1' })));
  const night = doc(db, `attendanceRecords/emp1_${ymd(yesterdayMidnight)}`);
  await t('can clock out a night shift that started yesterday', assertSucceeds(updateDoc(night, { clockOut: serverTimestamp(), clockOutQrToken: LIVE, clockOutQrBranchId: 'br1' })));
  const page = (...extra) => getDocs(query(collection(db, 'attendanceRecords'), ...extra, orderBy('date', 'desc'), orderBy(documentId(), 'desc'), limit(100)));
  await t('can page back through own history', assertSucceeds(page(where('employeeId', '==', 'emp1'))));
  await t('can continue a page from a record', assertSucceeds(getDocs(query(collection(db, 'attendanceRecords'),
    where('employeeId', '==', 'emp1'), orderBy('date', 'desc'), orderBy(documentId(), 'desc'),
    startAfter(Timestamp.fromDate(midnight), `emp1_${ymd(today)}`), limit(100)))));
  await t('cannot page through everyone\'s history', assertFails(page()));
  await t('can read own sales targets', assertSucceeds(getDocs(query(collection(db, 'salesTargets'), where('employeeId', '==', 'emp1')))));
  await t('cannot mark own target as met', assertFails(updateDoc(doc(db, 'salesTargets/t_emp1'), { progressValue: 1000, status: 'COMPLETED' })));
  await t('can read own payment requests', assertSucceeds(getDocs(query(collection(db, 'paymentRequests'), where('requestedBy', '==', 'emp1')))));
  await t('cannot read everyone\'s payment requests', assertFails(getDocs(collection(db, 'paymentRequests'))));
  await t('can file a payment request', assertSucceeds(setDoc(doc(db, 'paymentRequests/new1'), { requestedBy: 'emp1', status: 'PENDING', amount: 250, billId: 'b1' })));
  await t('cannot file a negative payment request', assertFails(setDoc(doc(db, 'paymentRequests/new2'), { requestedBy: 'emp1', status: 'PENDING', amount: -5, billId: 'b1' })));
  // The shape the app writes (FSPaymentRequest.toFirestore).
  const req = (extra) => ({
    billId: 'b1', customerId: 'cu1', customerName: 'Client', invoiceNumber: 'INV-0001', amount: 250, method: 'CASH',
    requestedBy: 'emp1', requestedByName: 'emp1', note: null, status: 'PENDING', createdAt: serverTimestamp(), ...extra,
  });
  await t('can file a payment request the way the app does', assertSucceeds(setDoc(doc(db, 'paymentRequests/new3'), req({ note: 'Paid at the counter' }))));
  await t('cannot add extra fields to a payment request', assertFails(setDoc(doc(db, 'paymentRequests/new4'), req({ approvedBy: 'owner1' }))));
  await t('cannot file a payment request with a huge note', assertFails(setDoc(doc(db, 'paymentRequests/new5'), req({ note: 'x'.repeat(501) }))));
  await t('cannot file a payment request with a non-text name', assertFails(setDoc(doc(db, 'paymentRequests/new6'), req({ customerName: { evil: true } }))));
  await t('cannot file a payment request for a bill that does not exist', assertFails(setDoc(doc(db, 'paymentRequests/new7'), req({ billId: 'nope' }))));
  await t('cannot backdate a payment request', assertFails(setDoc(doc(db, 'paymentRequests/new8'), req({ createdAt: Timestamp.fromDate(new Date(2020, 0, 1)) }))));
  await t('cannot file an absurd amount', assertFails(setDoc(doc(db, 'paymentRequests/new9'), req({ amount: 99999999 }))));
  await t('can read bills (dues list)', assertSucceeds(getDocs(collection(db, 'bills'))));
  await t('cannot create a bill', assertFails(setDoc(doc(db, 'bills/fake'), { customerId: 'cu1', finalAmount: 1 })));
  await t("cannot scrub an erased client's bill", assertFails(updateDoc(doc(db, 'bills/b3'), { customerName: 'Removed client' })));
  await t('cannot record a payment directly', assertFails(setDoc(doc(db, 'bills/b1/payments/p1'), { amount: 500, method: 'CASH' })));
  await t('cannot change stock', assertFails(updateDoc(doc(db, 'inventoryItems/i1'), { stockCount: 0 })));
  await t('cannot bump the invoice counter', assertFails(updateDoc(doc(db, 'counters/invoices'), { last: 6 })));
  await t('cannot read daily takings', assertFails(getDoc(doc(db, 'dailyStats/2026-10-01'))));
  await t('cannot read monthly takings', assertFails(getDoc(doc(db, 'monthlyStats/2026-10'))));
  await t('cannot write monthly takings', assertFails(setDoc(doc(db, 'monthlyStats/2026-11'), { sales: 1 })));
  await t('can read clients', assertSucceeds(getDocs(collection(db, 'customers'))));
  await t('cannot add a client', assertFails(setDoc(doc(db, 'customers/new'), { name: 'X', phone: '1' })));
  await t('cannot edit a client', assertFails(updateDoc(doc(db, 'customers/cu1'), { phone: '0' })));
  await t('cannot file a discount request', assertFails(setDoc(doc(db, 'discountRequests/d2'), { status: 'PENDING' })));
  await t('cannot read expenses', assertFails(getDocs(collection(db, 'expenses'))));
  await t('can read own pay', assertSucceeds(getDoc(doc(db, 'employeePay/emp1'))));
  await t("cannot read a coworker's pay", assertFails(getDoc(doc(db, 'employeePay/emp2'))));
  await t('cannot list pay', assertFails(getDocs(collection(db, 'employeePay'))));
  await t('cannot raise own pay', assertFails(setDoc(doc(db, 'employeePay/emp1'), { baseSalary: 99999, serviceCommissionPct: 10, productCommissionPct: 5 })));
  await t('cannot edit own record', assertFails(updateDoc(doc(db, 'employees/emp1'), { baseSalary: 99999 })));
}

console.log('Active employee (emp2) - day already on the roster');
{
  const db = env.authenticatedContext('emp2').firestore();
  const day = doc(db, `attendanceRecords/emp2_${ymd(today)}`);
  await t('cannot punch in on a rostered day without scanning', assertFails(updateDoc(day, { clockIn: serverTimestamp() })));
  await t('can punch in on a rostered day with the live code', assertSucceeds(updateDoc(day, { clockIn: serverTimestamp(), clockInQrToken: LIVE, clockInQrBranchId: 'br1' })));
}

console.log('Owner');
{
  const db = env.authenticatedContext('owner1').firestore();
  await t('can create a bill', assertSucceeds(setDoc(doc(db, 'bills/b2'), { customerId: 'cu1', finalAmount: 300 })));
  await t('can add a bill item', assertSucceeds(setDoc(doc(db, 'bills/b2/items/it1'), { employeeId: 'emp1', unitPrice: 300 })));
  await t('can record a payment', assertSucceeds(setDoc(doc(db, 'bills/b1/payments/p1'), { amount: 500, method: 'CASH' })));
  await t('cannot edit a bill', assertFails(updateDoc(doc(db, 'bills/b1'), { finalAmount: 1 })));
  await t('can bump the invoice counter by one', assertSucceeds(updateDoc(doc(db, 'counters/invoices'), { last: 6 })));
  await t('cannot skip invoice numbers', assertFails(updateDoc(doc(db, 'counters/invoices'), { last: 50 })));
  await t('can change stock', assertSucceeds(updateDoc(doc(db, 'inventoryItems/i1'), { stockCount: 4 })));
  await t('cannot delete a product', assertFails(deleteDoc(doc(db, 'inventoryItems/i1'))));
  await t('cannot delete a service', assertFails(deleteDoc(doc(db, 'services/sv1'))));
  await t('can archive a service', assertSucceeds(updateDoc(doc(db, 'services/sv1'), { archived: true })));
  await t('can edit own name', assertSucceeds(updateDoc(doc(db, 'employees/owner1'), { name: 'Boss' })));
  await t('cannot deactivate self', assertFails(updateDoc(doc(db, 'employees/owner1'), { active: false })));
  await t('cannot demote self', assertFails(updateDoc(doc(db, 'employees/owner1'), { role: 'EMPLOYEE' })));
  await t('can deactivate an employee', assertSucceeds(updateDoc(doc(db, 'employees/emp2'), { active: false })));
  await t('can hire (create an employee record)', assertSucceeds(setDoc(doc(db, 'employees/emp3'), { role: 'EMPLOYEE', active: true, name: 'New' })));
  await t('cannot delete an employee record', assertFails(deleteDoc(doc(db, 'employees/emp1'))));
  await t("can list everyone's pay", assertSucceeds(getDocs(collection(db, 'employeePay'))));
  await t('can set pay', assertSucceeds(setDoc(doc(db, 'employeePay/emp1'), { baseSalary: 21000, serviceCommissionPct: 12, productCommissionPct: 5 })));
  await t('cannot put other fields in a pay doc', assertFails(setDoc(doc(db, 'employeePay/emp1'), { baseSalary: 1, serviceCommissionPct: 1, productCommissionPct: 1, role: 'OWNER' })));
  await t('cannot delete a pay doc', assertFails(deleteDoc(doc(db, 'employeePay/emp1'))));
  {
    // The app's one-off move: copy pay to employeePay, strip it from the
    // roster doc - including the owner's own doc - in one batch.
    const b = writeBatch(db);
    for (const id of ['owner1', 'emp1']) {
      b.set(doc(db, `employeePay/${id}`), { baseSalary: 20000, serviceCommissionPct: 10, productCommissionPct: 5 });
      b.update(doc(db, `employees/${id}`), { baseSalary: deleteField(), serviceCommissionPct: deleteField(), productCommissionPct: deleteField() });
    }
    await t('can move pay off the roster docs', assertSucceeds(b.commit()));
  }
  await t('can start a branch\'s QR code', assertSucceeds(setDoc(doc(db, 'attendanceQr/brNew'), { token: 'n'.repeat(24), issuedAt: serverTimestamp() })));
  await t('cannot start a QR code with a phone-clock time', assertFails(setDoc(doc(db, 'attendanceQr/br9'), { token: 'n'.repeat(24), issuedAt: Timestamp.now() })));
  await t('cannot start a QR code for a branch that does not exist', assertFails(setDoc(doc(db, 'attendanceQr/nope'), { token: 'n'.repeat(24), issuedAt: serverTimestamp() })));
  await t('cannot use a short QR code', assertFails(setDoc(doc(db, 'attendanceQr/br3'), { token: 'short', issuedAt: serverTimestamp() })));
  await t('can rotate the QR code', assertSucceeds(runTransaction(db, async (tx) => {
    const ref = doc(db, 'attendanceQr/brNew');
    const cur = (await tx.get(ref)).data();
    tx.set(ref, { token: 'r'.repeat(24), issuedAt: serverTimestamp(), prevToken: cur.token, prevIssuedAt: cur.issuedAt });
  })));
  await t('cannot plant a fake previous code', assertFails(runTransaction(db, async (tx) => {
    const ref = doc(db, 'attendanceQr/brNew');
    const cur = (await tx.get(ref)).data();
    tx.set(ref, { token: 's'.repeat(24), issuedAt: serverTimestamp(), prevToken: 'f'.repeat(24), prevIssuedAt: cur.issuedAt });
  })));
  await t('cannot delete a QR code', assertFails(deleteDoc(doc(db, 'attendanceQr/brNew'))));
  await t('can clock in own shift without a QR', assertSucceeds(setDoc(doc(db, `attendanceRecords/owner1_${ymd(today)}`), {
    employeeId: 'owner1', date: Timestamp.fromDate(midnight), clockIn: serverTimestamp(), clockOut: null, status: 'PRESENT',
  })));
  await t('can read every salary slip', assertSucceeds(getDocs(collection(db, 'salaryRecords'))));
  await t('cannot delete a salary slip', assertFails(deleteDoc(doc(db, 'salaryRecords/s_emp1'))));
  await t('can page back through everyone\'s history', assertSucceeds(getDocs(query(collection(db, 'attendanceRecords'),
    orderBy('date', 'desc'), orderBy(documentId(), 'desc'), startAfter(Timestamp.fromDate(midnight), 'zzz'), limit(100)))));
  await t('can read all attendance', assertSucceeds(getDocs(collection(db, 'attendanceRecords'))));
  await t('can mark attendance', assertSucceeds(setDoc(doc(db, 'attendanceRecords/emp1_2026-10-01'), { status: 'LATE', confirmed: true }, { merge: true })));
  const ahead = Timestamp.fromMillis(Date.now() + 20 * 86400e3);
  const leave = doc(db, 'attendanceRecords/emp1_ahead');
  await t('can book leave weeks ahead', assertSucceeds(setDoc(leave, { employeeId: 'emp1', date: ahead, status: 'UNPAID_LEAVE', confirmed: true }, { merge: true })));
  await t('can take leave off again', assertSucceeds(setDoc(leave, { employeeId: 'emp1', date: ahead, status: '', confirmed: true }, { merge: true })));
  await t('cannot create a worked day weeks ahead', assertFails(setDoc(doc(db, 'attendanceRecords/emp1_ahead2'), { employeeId: 'emp1', date: ahead, status: 'PRESENT', confirmed: true })));
  await t('cannot hide clock times in a leave record', assertFails(setDoc(doc(db, 'attendanceRecords/emp1_ahead3'), { employeeId: 'emp1', date: ahead, status: 'LEAVE', clockIn: serverTimestamp() })));
  const self = env.authenticatedContext('emp1').firestore();
  await t('staff cannot give themselves leave', assertFails(setDoc(doc(self, 'attendanceRecords/emp1_ahead4'), { employeeId: 'emp1', date: ahead, status: 'LEAVE' })));
  await t('staff cannot turn unpaid leave into paid', assertFails(updateDoc(doc(self, 'attendanceRecords/emp1_ahead'), { status: 'LEAVE' })));
  await t('can read all payment requests', assertSucceeds(getDocs(collection(db, 'paymentRequests'))));
  await t('can count pending payment requests', assertSucceeds(getCountFromServer(query(collection(db, 'paymentRequests'), where('status', '==', 'PENDING')))));
  await t('can approve a payment request', assertSucceeds(updateDoc(doc(db, 'paymentRequests/pr_emp1'), { status: 'APPROVED' })));
  await t('can read and write daily stats', assertSucceeds(setDoc(doc(db, 'dailyStats/2026-10-02'), { revenue: 1 })));
  await t('can read and write monthly stats', assertSucceeds(setDoc(doc(db, 'monthlyStats/2026-10'), { sales: 1 }, { merge: true })));
  await t('can read monthly stats', assertSucceeds(getDocs(collection(db, 'monthlyStats'))));
  await t('cannot delete monthly stats', assertFails(deleteDoc(doc(db, 'monthlyStats/2026-10'))));
  await t('can add a client', assertSucceeds(setDoc(doc(db, 'customers/cu2'), { name: 'New', phone: '2' })));
  await t('can update settings', assertSucceeds(setDoc(doc(db, 'settings/main'), { gstRate: 18 }, { merge: true })));
  await t('cannot delete settings', assertFails(deleteDoc(doc(db, 'settings/main'))));
  await t('can delete an expense', assertSucceeds(deleteDoc(doc(db, 'expenses/e1'))));
  await t('can read old discount requests', assertSucceeds(getDoc(doc(db, 'discountRequests/d1'))));
  await t('can file a WhatsApp test request', assertSucceeds(setDoc(doc(db, 'whatsappRequests/w1'), { type: 'test', status: 'pending', requestedBy: 'owner1' })));
  await t('cannot write the WhatsApp set-up flag', assertFails(setDoc(doc(db, 'whatsappSetup/status'), { ready: true })));
  // Erasing a client (SalonFirestore.eraseCustomer).
  await t('can erase a client', assertSucceeds(updateDoc(doc(db, 'customers/cu2'), {
    name: 'Removed client', phone: '', whatsappOptIn: false, archived: true, erasedAt: serverTimestamp(), erasedBy: 'owner1',
  })));
  await t('cannot change an amount while scrubbing a bill', assertFails(updateDoc(doc(db, 'bills/b3'), { customerName: 'Removed client', finalAmount: 1 })));
  await t("cannot put another name on an erased client's bill", assertFails(updateDoc(doc(db, 'bills/b3'), { customerName: 'Someone' })));
  await t("cannot scrub the name off a client's bill before erasing them", assertFails(updateDoc(doc(db, 'bills/b4'), { customerName: 'Removed client' })));
  await t("can scrub an erased client's name off their bill", assertSucceeds(updateDoc(doc(db, 'bills/b3'), { customerName: 'Removed client' })));
  await t('still cannot edit that bill otherwise', assertFails(updateDoc(doc(db, 'bills/b3'), { finalAmount: 1 })));
  await t("cannot change a WhatsApp log's status", assertFails(updateDoc(doc(db, 'whatsappLog/wl1'), { status: 'failed' })));
  await t("cannot blank a log entry of a client who isn't erased", assertFails(updateDoc(doc(db, 'whatsappLog/wl2'), { customerName: 'Removed client', to: '' })));
  await t("can blank an erased client's WhatsApp log entry", assertSucceeds(updateDoc(doc(db, 'whatsappLog/wl1'), { customerName: 'Removed client', to: '' })));
  await t('cannot write a WhatsApp log entry', assertFails(setDoc(doc(db, 'whatsappLog/fake'), { kind: 'birthday', status: 'sent' })));
  await t('cannot delete a WhatsApp log entry', assertFails(deleteDoc(doc(db, 'whatsappLog/wl1'))));
}

console.log('Client packages');
{
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'customers/pk1'), { name: 'Client' });
    const base = { customerId: 'pk1', paidAmount: 5000, creditValue: 6000, paymentMethod: 'UPI', soldAt: Timestamp.now() };
    await setDoc(doc(db, 'clientPackages/live'), { ...base, balance: 6000, expiresAt: Timestamp.fromMillis(Date.now() + 86400000) });
    await setDoc(doc(db, 'clientPackages/old'), { ...base, balance: 6000, expiresAt: Timestamp.fromMillis(Date.now() - 86400000) });
  });
  const owner = env.authenticatedContext('owner1').firestore();
  const staff = env.authenticatedContext('emp1').firestore();
  const sale = (extra = {}) => ({
    customerId: 'pk1', branchId: 'br1', paidAmount: 5000, creditValue: 6000, balance: 6000, paymentMethod: 'UPI',
    months: 6, soldBy: 'owner1', soldAt: serverTimestamp(), expiresAt: Timestamp.fromMillis(Date.now() + 86400000), ...extra,
  });
  await t('owner can sell a package', assertSucceeds(setDoc(doc(owner, 'clientPackages/s1'), sale())));
  await t('staff cannot sell a package', assertFails(setDoc(doc(staff, 'clientPackages/s2'), sale())));
  await t('staff cannot read a client balance', assertFails(getDoc(doc(staff, 'clientPackages/live'))));
  await t('owner can read a client balance', assertSucceeds(getDoc(doc(owner, 'clientPackages/live'))));
  await t('a package cannot start above its value', assertFails(setDoc(doc(owner, 'clientPackages/s3'), sale({ balance: 9000 }))));
  await t('a package cannot be worth less than it cost', assertFails(setDoc(doc(owner, 'clientPackages/s4'), sale({ creditValue: 4000, balance: 4000 }))));
  await t('a package needs a real client', assertFails(setDoc(doc(owner, 'clientPackages/s5'), sale({ customerId: 'nobody' }))));
  await t('a package cannot be sold already expired', assertFails(setDoc(doc(owner, 'clientPackages/s6'), sale({ expiresAt: Timestamp.fromMillis(Date.now() - 1000) }))));
  await t('a package cannot carry extra fields', assertFails(setDoc(doc(owner, 'clientPackages/s7'), sale({ note: 'x' }))));
  await t('spending lowers the balance', assertSucceeds(updateDoc(doc(owner, 'clientPackages/live'), { balance: 5000 })));
  await t('a balance cannot go back up', assertFails(updateDoc(doc(owner, 'clientPackages/live'), { balance: 5500 })));
  await t('a balance cannot go below zero', assertFails(updateDoc(doc(owner, 'clientPackages/live'), { balance: -1 })));
  await t('an expiry cannot be moved', assertFails(updateDoc(doc(owner, 'clientPackages/live'), { balance: 4000, expiresAt: Timestamp.fromMillis(Date.now() + 999999999) })));
  await t('expired credit cannot be spent', assertFails(updateDoc(doc(owner, 'clientPackages/old'), { balance: 100 })));
  await t('staff cannot spend credit', assertFails(updateDoc(doc(staff, 'clientPackages/live'), { balance: 100 })));
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    for (const id of ['cx1', 'cx2', 'cx3']) {
      await setDoc(doc(db, `bills/${id}`), { customerId: 'cu1', branchId: 'br1', finalAmount: 500, packageDraws: { live: 500 }, settled: false });
    }
    await setDoc(doc(db, 'clientPackages/live'), { customerId: 'pk1', paidAmount: 5000, creditValue: 6000, paymentMethod: 'UPI', soldAt: Timestamp.now(), balance: 4000, expiresAt: Timestamp.fromMillis(Date.now() + 86400000) });
  });
  const cancel = (by, extra = {}) => ({
    status: 'CANCELLED', cancelReason: 'Billed twice', cancelledAt: serverTimestamp(), changedAt: serverTimestamp(),
    cancelledBy: by, cancelledByName: 'X', settled: true, ...extra,
  });
  const desk = env.authenticatedContext('rec1').firestore();
  const refund = (bill, balance) => {
    const b = writeBatch(owner);
    b.update(doc(owner, `bills/${bill}`), cancel('owner1'));
    b.update(doc(owner, 'clientPackages/live'), { balance, refundBillId: bill });
    return b.commit();
  };
  await t('staff cannot cancel a bill', assertFails(updateDoc(doc(staff, 'bills/cx1'), cancel('emp1'))));
  await t('front desk cannot cancel a bill', assertFails(updateDoc(doc(desk, 'bills/cx1'), cancel('rec1'))));
  await t('cancelling needs a reason', assertFails(updateDoc(doc(owner, 'bills/cx1'), cancel('owner1', { cancelReason: '  ' }))));
  await t('cancelling cannot touch an amount', assertFails(updateDoc(doc(owner, 'bills/cx1'), cancel('owner1', { finalAmount: 1 }))));
  await t("cancelling cannot be put in someone else's name", assertFails(updateDoc(doc(owner, 'bills/cx1'), cancel('emp1'))));
  await t('owner can cancel with a reason', assertSucceeds(updateDoc(doc(owner, 'bills/cx1'), cancel('owner1'))));
  await t('a bill cannot be cancelled twice', assertFails(updateDoc(doc(owner, 'bills/cx1'), cancel('owner1'))));
  await t('a cancelled bill cannot be brought back', assertFails(updateDoc(doc(owner, 'bills/cx1'), { status: 'COMPLETED' })));
  await t('a bill cancelled earlier gives no credit back', assertFails(updateDoc(doc(owner, 'clientPackages/live'), { balance: 4500, refundBillId: 'cx1' })));
  await t('credit cannot return without cancelling the bill', assertFails(updateDoc(doc(owner, 'clientPackages/live'), { balance: 4500, refundBillId: 'cx2' })));
  await t('a cancelled bill cannot return more credit than it took', assertFails(refund('cx2', 4600)));
  await t('cancelling a bill returns the credit it took', assertSucceeds(refund('cx2', 4500)));
  await t('a package cannot be deleted', assertFails(deleteDoc(doc(owner, 'clientPackages/live'))));
}

console.log('Staff advances');
{
  await env.withSecurityRulesDisabled(async (ctx) => {
    await updateDoc(doc(ctx.firestore(), 'employees/emp1'), { branchId: 'br1' });
    await updateDoc(doc(ctx.firestore(), 'employees/emp2'), { branchId: 'br2' });
  });
  const owner = env.authenticatedContext('owner1').firestore();
  const rec = env.authenticatedContext('rec1').firestore();
  const staff = env.authenticatedContext('emp1').firestore();
  const staff2 = env.authenticatedContext('emp2').firestore();
  const adv = (by, extra = {}) => ({
    employeeId: 'emp1', branchId: 'br1', amount: 2000, method: 'CASH', givenBy: by, givenByName: 'X', note: '', createdAt: serverTimestamp(), ...extra,
  });
  await t('owner can record an advance', assertSucceeds(setDoc(doc(owner, 'staffAdvances/v1'), adv('owner1'))));
  await t('front desk can record one for her branch', assertSucceeds(setDoc(doc(rec, 'staffAdvances/v2'), adv('rec1', { method: 'UPI' }))));
  await t('front desk cannot record for another branch', assertFails(setDoc(doc(rec, 'staffAdvances/v3'), adv('rec1', { employeeId: 'emp2', branchId: 'br2' }))));
  await t("branch must be the stylist's own", assertFails(setDoc(doc(owner, 'staffAdvances/v4'), adv('owner1', { employeeId: 'emp2' }))));
  await t("cannot record in someone else's name", assertFails(setDoc(doc(rec, 'staffAdvances/v5'), adv('owner1'))));
  await t('stylist cannot record an advance', assertFails(setDoc(doc(staff, 'staffAdvances/v6'), adv('emp1'))));
  await t('method must be cash or UPI', assertFails(setDoc(doc(owner, 'staffAdvances/v7'), adv('owner1', { method: 'CARD' }))));
  await t('amount must be above zero', assertFails(setDoc(doc(owner, 'staffAdvances/v8'), adv('owner1', { amount: 0 }))));
  await t('no extra fields', assertFails(setDoc(doc(owner, 'staffAdvances/v9'), adv('owner1', { paidBack: true }))));
  await t('date must be server time', assertFails(setDoc(doc(owner, 'staffAdvances/v10'), adv('owner1', { createdAt: Timestamp.fromMillis(0) }))));
  await t('stylist reads own advances', assertSucceeds(getDocs(query(collection(staff, 'staffAdvances'), where('employeeId', '==', 'emp1')))));
  await t("stylist cannot read others' advances", assertFails(getDocs(query(collection(staff2, 'staffAdvances'), where('employeeId', '==', 'emp1')))));
  await t('front desk reads her branch', assertSucceeds(getDocs(query(collection(rec, 'staffAdvances'), where('branchId', '==', 'br1')))));
  await t('front desk cannot read every branch', assertFails(getDocs(collection(rec, 'staffAdvances'))));
  await t('can say someone else handed it over', assertSucceeds(setDoc(doc(rec, 'staffAdvances/v11'), adv('rec1', { paidBy: 'owner1', paidByName: 'Owner' }))));
  await t('the giver must be a real person', assertFails(setDoc(doc(rec, 'staffAdvances/v12'), adv('rec1', { paidBy: 'nobody' }))));
  await t('an advance cannot be edited', assertFails(updateDoc(doc(owner, 'staffAdvances/v1'), { amount: 1 })));
  await t('an advance cannot be deleted', assertFails(deleteDoc(doc(owner, 'staffAdvances/v1'))));
}

console.log('Appointments');
{
  const owner = env.authenticatedContext('owner1').firestore();
  const rec = env.authenticatedContext('rec1').firestore();
  const staff = env.authenticatedContext('emp1').firestore();
  const appt = (by, extra = {}) => ({
    customerId: 'cu1', employeeId: 'emp1', branchId: 'br1', startAt: Timestamp.fromDate(new Date(2026, 11, 20, 15)),
    serviceIds: ['sv1'], serviceNames: ['Haircut'], notes: '', status: 'BOOKED', createdBy: by, ...extra,
  });
  await t('owner can book', assertSucceeds(setDoc(doc(owner, 'appointments/a1'), appt('owner1'))));
  await t('front desk can book her branch', assertSucceeds(setDoc(doc(rec, 'appointments/a2'), appt('rec1'))));
  await t('front desk cannot book another branch', assertFails(setDoc(doc(rec, 'appointments/a3'), appt('rec1', { branchId: 'br2' }))));
  await t("cannot book in someone else's name", assertFails(setDoc(doc(rec, 'appointments/a4'), appt('owner1'))));
  await t('stylist cannot book', assertFails(setDoc(doc(staff, 'appointments/a5'), appt('emp1'))));
  await t('stylist cannot read the book', assertFails(getDocs(collection(staff, 'appointments'))));
  await t('front desk can read the book', assertSucceeds(getDocs(collection(rec, 'appointments'))));
  await t('a booking needs a service', assertFails(setDoc(doc(owner, 'appointments/a6'), appt('owner1', { serviceIds: [], serviceNames: [] }))));
  await t('a booking needs a real client', assertFails(setDoc(doc(owner, 'appointments/a7'), appt('owner1', { customerId: 'nobody' }))));
  await t('a booking cannot carry extra fields', assertFails(setDoc(doc(owner, 'appointments/a8'), appt('owner1', { price: 1 }))));
  await t('a booking can split services between stylists', assertSucceeds(setDoc(doc(rec, 'appointments/a10'), appt('rec1', { serviceIds: ['sv1', 'sv2'], serviceNames: ['Haircut', 'Beard'], serviceStaff: { sv2: 'emp2' } }))));
  await t('the split must be a map', assertFails(setDoc(doc(owner, 'appointments/a11'), appt('owner1', { serviceStaff: ['emp2'] }))));
  await t('a booking needs a known status', assertFails(setDoc(doc(owner, 'appointments/a9'), appt('owner1', { status: 'MAYBE' }))));
  await t('front desk can cancel her branch booking', assertSucceeds(updateDoc(doc(rec, 'appointments/a1'), { status: 'CANCELLED' })));
  await t('front desk cannot move a booking to another branch', assertFails(updateDoc(doc(rec, 'appointments/a2'), { branchId: 'br2' })));
  await t('nobody can change who booked it', assertFails(updateDoc(doc(owner, 'appointments/a2'), { createdBy: 'owner1' })));
  await t('owner can mark a booking done', assertSucceeds(updateDoc(doc(owner, 'appointments/a2'), { status: 'DONE' })));
  await t('a booking cannot be deleted', assertFails(deleteDoc(doc(owner, 'appointments/a1'))));
}

console.log("Front desk: who's in today");
{
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'employees/onBr1'), { role: 'EMPLOYEE', active: true, name: 'A', branchId: 'br1' });
    await setDoc(doc(db, 'employees/onBr2'), { role: 'EMPLOYEE', active: true, name: 'B', branchId: 'br2' });
    await setDoc(doc(db, 'attendanceRecords/onBr1_2026-12-08'), { employeeId: 'onBr1', status: 'PRESENT' });
    await setDoc(doc(db, 'attendanceRecords/onBr2_2026-12-08'), { employeeId: 'onBr2', status: 'PRESENT' });
  });
  const rec = env.authenticatedContext('rec1').firestore();
  await t("front desk can see her branch stylist's day", assertSucceeds(getDoc(doc(rec, 'attendanceRecords/onBr1_2026-12-08'))));
  await t("front desk cannot see another branch's day", assertFails(getDoc(doc(rec, 'attendanceRecords/onBr2_2026-12-08'))));
  await t('front desk still cannot list attendance', assertFails(getDocs(collection(rec, 'attendanceRecords'))));
  await t("a stylist still cannot see a coworker's day", assertFails(getDoc(doc(env.authenticatedContext('emp1').firestore(), 'attendanceRecords/onBr1_2026-12-08'))));
}

console.log('Receptionist (rec1, branch br1)');
{
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'bills/onBr1'), { customerId: 'cu1', branchId: 'br1', finalAmount: 500, amountPaid: 0 });
    await setDoc(doc(db, 'bills/onBr2'), { customerId: 'cu1', branchId: 'br2', finalAmount: 500, amountPaid: 0 });
    await setDoc(doc(db, 'clientPackages/recLive'), {
      customerId: 'cu1', paidAmount: 5000, creditValue: 6000, balance: 6000, paymentMethod: 'UPI',
      soldAt: Timestamp.now(), expiresAt: Timestamp.fromMillis(Date.now() + 86400000),
    });
  });
  const db = env.authenticatedContext('rec1').firestore();
  // What createBill writes for her, in one batch.
  const recBill = (id, extra = {}, itemExtra = {}) => {
    const b = writeBatch(db);
    b.set(doc(db, `bills/${id}`), {
      invoiceNumber: 'INV-0006', customerId: 'cu1', customerName: 'Client', branchId: 'br1', subTotal: 200, discountAmount: 0,
      taxAmount: 0, finalAmount: 200, paymentMethod: 'CASH', amountPaid: 200, createdBy: 'rec1', createdAt: serverTimestamp(),
      settled: false, firstVisit: false, reminderReturn: false, ...extra,
    });
    b.set(doc(db, `bills/${id}/items/i1`), { type: 'SERVICE', serviceId: 'sv1', employeeId: 'emp1', unitPrice: 200, quantity: 1, calculatedCommission: 0, ...itemExtra });
    return b.commit();
  };
  await t('can bill her own branch', assertSucceeds(recBill('rb1')));
  await t('cannot bill another branch', assertFails(recBill('rb2', { branchId: 'br2' })));
  await t('cannot bill in someone else\'s name', assertFails(recBill('rb3', { createdBy: 'owner1' })));
  await t('cannot save a bill as already settled', assertFails(recBill('rb4', { settled: true })));
  await t('cannot backdate a bill', assertFails(recBill('rb5', { createdAt: Timestamp.fromDate(new Date(2026, 0, 1)) })));
  await t('cannot put commission on a line', assertFails(recBill('rb6', {}, { calculatedCommission: 50 })));
  await t('cannot add a line to a bill afterwards', assertFails(setDoc(doc(db, 'bills/rb1/items/late'), { employeeId: 'emp1', unitPrice: 999, calculatedCommission: 0 })));
  await t('cannot edit her bill', assertFails(updateDoc(doc(db, 'bills/rb1'), { finalAmount: 1 })));
  await t("reads her own branch's bill", assertSucceeds(getDoc(doc(db, 'bills/onBr1'))));
  await t("cannot read another branch's bill", assertFails(getDoc(doc(db, 'bills/onBr2'))));
  await t("lists her branch's bills", assertSucceeds(getDocs(query(collection(db, 'bills'), where('branchId', '==', 'br1')))));
  await t('cannot list every branch', assertFails(getDocs(collection(db, 'bills'))));
  await t('cannot mark her bill settled', assertFails(updateDoc(doc(db, 'bills/rb1'), { settled: true })));
  await t('cannot write a commission', assertFails(setDoc(doc(db, 'commissionRecords/rc'), { employeeId: 'emp1', amount: 20, status: 'PENDING' })));
  await t('can read the invoice counter', assertSucceeds(getDoc(doc(db, 'counters/invoices'))));
  await t('can bump the invoice counter by one', assertSucceeds(updateDoc(doc(db, 'counters/invoices'), { last: 7 })));
  await t('cannot skip invoice numbers', assertFails(updateDoc(doc(db, 'counters/invoices'), { last: 70 })));
  await t('can take a sold product out of stock', assertSucceeds(updateDoc(doc(db, 'inventoryItems/i1'), { stockCount: 3 })));
  await t('cannot add stock', assertFails(updateDoc(doc(db, 'inventoryItems/i1'), { stockCount: 30 })));
  await t('cannot change a price', assertFails(updateDoc(doc(db, 'inventoryItems/i1'), { price: 1 })));
  await t('can take a sold product off her own branch shelf', assertSucceeds(updateDoc(doc(db, 'inventoryItems/i2'), { stockCount: 9, 'branchStock.br1': 3 })));
  await t('cannot take stock from another branch', assertFails(updateDoc(doc(db, 'inventoryItems/i2'), { stockCount: 8, 'branchStock.br2': 5 })));
  await t('cannot let her shelf and the total disagree', assertFails(updateDoc(doc(db, 'inventoryItems/i2'), { stockCount: 7, 'branchStock.br1': 2 })));
  await t('cannot add to her own branch shelf', assertFails(updateDoc(doc(db, 'inventoryItems/i2'), { stockCount: 10, 'branchStock.br1': 4 })));
  await t('cannot take her shelf below zero', assertFails(updateDoc(doc(db, 'inventoryItems/i2'), { stockCount: 5, 'branchStock.br1': -1 })));
  await t('cannot change a service', assertFails(updateDoc(doc(db, 'services/sv1'), { price: 1 })));
  await t('can add a client', assertSucceeds(setDoc(doc(db, 'customers/recNew'), { name: 'Walk-in', phone: '3' })));
  await t('can edit a client', assertSucceeds(updateDoc(doc(db, 'customers/recNew'), { phone: '4', visitCount: 1 })));
  await t('cannot erase a client', assertFails(updateDoc(doc(db, 'customers/recNew'), { name: 'Removed client', erasedAt: serverTimestamp() })));
  await t('can collect a due on her branch', assertSucceeds(setDoc(doc(db, 'bills/onBr1/payments/rp1'), { billId: 'onBr1', amount: 100, method: 'CASH', receivedBy: 'rec1' })));
  await t('cannot collect a due on another branch', assertFails(setDoc(doc(db, 'bills/onBr2/payments/rp2'), { billId: 'onBr2', amount: 100, method: 'CASH', receivedBy: 'rec1' })));
  await t('cannot collect a due in someone else\'s name', assertFails(setDoc(doc(db, 'bills/onBr1/payments/rp3'), { billId: 'onBr1', amount: 100, method: 'CASH', receivedBy: 'owner1' })));
  await t('can add a payment to the day', assertSucceeds(setDoc(doc(db, 'dailyStats/2026-10-01'), { outstanding: -100, collected_CASH: 100 }, { merge: true })));
  await t('cannot add sales to the day', assertFails(setDoc(doc(db, 'dailyStats/2026-10-01'), { sales: 9999 }, { merge: true })));
  await t('cannot read the day\'s takings', assertFails(getDoc(doc(db, 'dailyStats/2026-10-01'))));
  await t('can add a package sale to the month', assertSucceeds(setDoc(doc(db, 'monthlyStats/2026-10'), { packageSales: 5000 }, { merge: true })));
  await t('cannot add sales to the month', assertFails(setDoc(doc(db, 'monthlyStats/2026-10'), { sales: 9999 }, { merge: true })));
  await t('cannot read monthly takings', assertFails(getDoc(doc(db, 'monthlyStats/2026-10'))));
  const sale = (extra = {}) => ({
    customerId: 'cu1', branchId: 'br1', paidAmount: 5000, creditValue: 6000, balance: 6000, paymentMethod: 'UPI',
    months: 6, soldBy: 'rec1', soldAt: serverTimestamp(), expiresAt: Timestamp.fromMillis(Date.now() + 86400000), ...extra,
  });
  await t('can sell a package at her branch', assertSucceeds(setDoc(doc(db, 'clientPackages/rs1'), sale())));
  await t('cannot sell a package for another branch', assertFails(setDoc(doc(db, 'clientPackages/rs2'), sale({ branchId: 'br2' }))));
  await t('cannot sell a package above its value', assertFails(setDoc(doc(db, 'clientPackages/rs3'), sale({ balance: 9000 }))));
  await t('can read a client balance', assertSucceeds(getDoc(doc(db, 'clientPackages/recLive'))));
  await t('can spend credit', assertSucceeds(updateDoc(doc(db, 'clientPackages/recLive'), { balance: 5000 })));
  await t('cannot top credit up', assertFails(updateDoc(doc(db, 'clientPackages/recLive'), { balance: 5500 })));
  await t("cannot read anyone's pay", assertFails(getDoc(doc(db, 'employeePay/emp1'))));
  await t('cannot list pay', assertFails(getDocs(collection(db, 'employeePay'))));
  await t("cannot read a stylist's commissions", assertFails(getDocs(query(collection(db, 'commissionRecords'), where('employeeId', '==', 'emp1')))));
  await t("cannot read a stylist's targets", assertFails(getDocs(query(collection(db, 'salesTargets'), where('employeeId', '==', 'emp1')))));
  await t('cannot read expenses', assertFails(getDocs(collection(db, 'expenses'))));
  const exp = (extra = {}) => ({ title: 'Tea', amount: 150, category: 'MISC', date: Timestamp.now(), notes: null, ...extra });
  await t('can log an expense', assertSucceeds(setDoc(doc(db, 'expenses/re1'), exp())));
  await t('can log one with how it was paid, for her branch', assertSucceeds(setDoc(doc(db, 'expenses/re4'), exp({ method: 'UPI', branchId: 'br1' }))));
  await t('cannot log one for another branch', assertFails(setDoc(doc(db, 'expenses/re5'), exp({ branchId: 'br2' }))));
  await t('cannot log one with an unknown method', assertFails(setDoc(doc(db, 'expenses/re6'), exp({ method: 'GOLD' }))));
  await t("can read her desk's expenses", assertSucceeds(getDocs(query(collection(db, 'expenses'), where('branchId', '==', 'br1')))));
  await t("cannot read another desk's", assertFails(getDocs(query(collection(db, 'expenses'), where('branchId', '==', 'br2')))));
  await t("cannot read the owner's own expense", assertFails(getDoc(doc(db, 'expenses/re1'))));
  await t("a stylist cannot read the desk's expenses", assertFails(getDocs(query(collection(env.authenticatedContext('emp1').firestore(), 'expenses'), where('branchId', '==', 'br1')))));
  await t('cannot log a zero expense', assertFails(setDoc(doc(db, 'expenses/re2'), exp({ amount: 0 }))));
  await t('cannot log an expense with extra fields', assertFails(setDoc(doc(db, 'expenses/re3'), exp({ approved: true }))));
  await t('cannot edit an expense', assertFails(updateDoc(doc(db, 'expenses/re1'), { amount: 1 })));
  await t('cannot delete an expense', assertFails(deleteDoc(doc(db, 'expenses/re1'))));
  await t('cannot change settings', assertFails(setDoc(doc(db, 'settings/main'), { gstRate: 0 }, { merge: true })));
  const hire = (id, extra = {}) => setDoc(doc(db, `employees/${id}`), {
    userId: id, email: 'new@x.test', name: 'New', phone: '9000000000', roleTitle: 'Stylist', role: 'EMPLOYEE', active: true,
    branchId: 'br1', branchName: 'br1', ...extra,
  });
  await t('can add a stylist to her branch', assertSucceeds(hire('hire1')));
  await t('cannot add one to another branch', assertFails(hire('hire2', { branchId: 'br2' })));
  await t('cannot add a receptionist', assertFails(hire('hire3', { role: 'RECEPTIONIST' })));
  await t('cannot add an owner', assertFails(hire('hire4', { role: 'OWNER' })));
  await t('cannot put pay on a new stylist', assertFails(hire('hire5', { baseSalary: 99999 })));
  await t("cannot set a new stylist's pay", assertFails(setDoc(doc(db, 'employeePay/hire1'), { baseSalary: 1, serviceCommissionPct: 1, productCommissionPct: 1 })));
  await t('cannot edit a stylist she added', assertFails(updateDoc(doc(db, 'employees/hire1'), { name: 'Other' })));
  await t('a stylist cannot add anyone', assertFails(setDoc(doc(env.authenticatedContext('emp1').firestore(), 'employees/hire6'), {
    userId: 'hire6', name: 'New', role: 'EMPLOYEE', active: true, branchId: 'br1',
  })));
  await t('cannot make herself owner', assertFails(updateDoc(doc(db, 'employees/rec1'), { role: 'OWNER' })));
  await t('cannot confirm a payment request', assertFails(updateDoc(doc(db, 'paymentRequests/pr_emp1'), { status: 'APPROVED' })));
  await t("can read her branch's bills", assertSucceeds(getDocs(query(collection(db, 'bills'), where('branchId', '==', 'br1')))));
  await t('can read clients', assertSucceeds(getDocs(collection(db, 'customers'))));
  const gone = env.authenticatedContext('recGone').firestore();
  await t('a deactivated receptionist cannot bill', assertFails(setDoc(doc(gone, 'bills/rg1'), {
    branchId: 'br1', createdBy: 'recGone', settled: false, createdAt: serverTimestamp(),
  })));

  // The owner's app finishing rb1 (SalonFirestore.settleReceptionBills).
  const owner = env.authenticatedContext('owner1').firestore();
  const settle = (billExtra = {}) => {
    const b = writeBatch(owner);
    b.update(doc(owner, 'bills/rb1/items/i1'), { calculatedCommission: 30 });
    b.set(doc(owner, 'commissionRecords/rbc1'), { employeeId: 'emp1', billId: 'rb1', amount: 30, status: 'PENDING' });
    b.update(doc(owner, 'bills/rb1'), { settled: true, movedTargets: { t_emp1: 200 }, ...billExtra });
    return b.commit();
  };
  await t('owner cannot change amounts while settling', assertFails(settle({ finalAmount: 1 })));
  await t("owner can settle a receptionist's bill", assertSucceeds(settle()));
  await t('owner cannot change commission once settled', assertFails(updateDoc(doc(owner, 'bills/rb1/items/i1'), { calculatedCommission: 99 })));
  await t('owner cannot unsettle a bill', assertFails(updateDoc(doc(owner, 'bills/rb1'), { settled: false })));
  await t("owner cannot change an owner bill's line", assertFails(updateDoc(doc(owner, 'bills/b2/items/it1'), { calculatedCommission: 1 })));
  await t('owner cannot mark an owner bill settled', assertFails(updateDoc(doc(owner, 'bills/b4'), { settled: true })));
}

console.log('Deactivated employee 2 (just deactivated by owner)');
{
  const db = env.authenticatedContext('emp2').firestore();
  await t('loses access at once', assertFails(getDocs(query(collection(db, 'salaryRecords'), where('employeeId', '==', 'emp2')))));
}

console.log('New salon bootstrap (Add Salon)');
await env.clearFirestore();
{
  const db = env.authenticatedContext('founder').firestore();
  const b = writeBatch(db);
  b.set(doc(db, 'employees/founder'), { role: 'OWNER', active: true, name: 'Founder' });
  b.set(doc(db, 'settings/main'), { salonName: 'New Salon' });
  await t('first owner can claim an empty salon', assertSucceeds(b.commit()));
  const db2 = env.authenticatedContext('latecomer').firestore();
  const b2 = writeBatch(db2);
  b2.set(doc(db2, 'employees/latecomer'), { role: 'OWNER', active: true });
  b2.set(doc(db2, 'settings/main'), { salonName: 'Hijack' });
  await t('nobody can claim it afterwards', assertFails(b2.commit()));
}

await env.cleanup();
console.log(`\n${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);
