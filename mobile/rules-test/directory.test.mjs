// The shared salon-saas project's rules (../firebase-directory.rules), on the
// same local emulator - never the real project.
import { readFileSync } from 'node:fs';
import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { collection, deleteDoc, doc, getDoc, getDocs, setDoc } from 'firebase/firestore';

const env = await initializeTestEnvironment({
  projectId: 'demo-directory-rules',
  firestore: { rules: readFileSync(new URL('../firebase-directory.rules', import.meta.url), 'utf8'), host: '127.0.0.1', port: 8080 },
});
let pass = 0, fail = 0;
async function t(name, p) {
  try { await p; pass++; console.log('  ok  ', name); }
  catch (e) { fail++; console.log('  FAIL', name, '-', e.message.split('\n')[0]); }
}

const anyone = env.unauthenticatedContext().firestore();
const operator = env.authenticatedContext('op').firestore();
const plan = (db) => doc(db, 'salonPlans/s1');
const basic = { plan: 'BASIC', extras: ['products'] };

await t('operator sets a plan', assertSucceeds(setDoc(plan(operator), basic)));
await t('operator changes a plan', assertSucceeds(setDoc(plan(operator), { plan: 'FULL', extras: [] })));
await t('a salon app reads its plan', assertSucceeds(getDoc(plan(anyone))));
await t('a salon app cannot change it', assertFails(setDoc(plan(anyone), basic)));
await t('nobody lists plans', assertFails(getDocs(collection(anyone, 'salonPlans'))));
await t('no unknown plan', assertFails(setDoc(plan(operator), { plan: 'GOLD', extras: [] })));
await t('operator sets the day it is paid until', assertSucceeds(setDoc(plan(operator), { ...basic, paidUntil: '2027-03-31' })));
await t('that day must be a date', assertFails(setDoc(plan(operator), { ...basic, paidUntil: 'soon' })));
await t('no other fields', assertFails(setDoc(plan(operator), { ...basic, ownerPhone: '9' })));
await t('extras must be a list', assertFails(setDoc(plan(operator), { plan: 'BASIC', extras: 'products' })));
await t('a plan is never deleted', assertFails(deleteDoc(plan(operator))));
await t('strangers cannot read the salon registry', assertFails(getDoc(doc(anyone, 'salons/s1'))));
await t('strangers cannot repoint a login', assertFails(setDoc(doc(anyone, 'emailDirectory/a@b.c'), { salonId: 'x' })));
await t('sign-in can look an email up', assertSucceeds(getDoc(doc(anyone, 'emailDirectory/a@b.c'))));

console.log(`\ndirectory rules: ${pass} passed, ${fail} failed`);
await env.cleanup();
process.exit(fail ? 1 : 0);
