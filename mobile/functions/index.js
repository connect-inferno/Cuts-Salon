// WhatsApp messages for one salon, sent from that salon's own WhatsApp
// Business number through Meta's WhatsApp Cloud API.
//
// Deployed per salon project, like everything else here (one Firebase
// project per salon), and only to salons that use WhatsApp - see
// functions/whatsapp.md for setup. Each salon's Meta access token lives in
// ITS project's Secret Manager (WHATSAPP_TOKEN), never in Firestore or the
// app: anyone holding it can send messages as the salon.
//
// Everything is gated on settings/main.whatsappEnabled (the owner's switch
// in Settings) and, per customer, on customers/{id}.whatsappOptIn - a client
// who hasn't agreed to WhatsApp messages never gets one.
//
// Every send is recorded in whatsappLog/{key}, created BEFORE the send with
// create() so a retried trigger or a second "run now" can't message the
// same client twice for the same thing. Clients can only read that log
// (owner-only, see firestore.rules); only this code writes it.

const { initializeApp } = require('firebase-admin/app');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const { setGlobalOptions } = require('firebase-functions/v2');
const { onDocumentCreated } = require('firebase-functions/v2/firestore');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { defineSecret, defineString, defineInt } = require('firebase-functions/params');
const logger = require('firebase-functions/logger');
const core = require('./whatsapp_core');

initializeApp();
const db = getFirestore();

// Every salon project's Firestore is in asia-south1 (Mumbai), and a
// Firestore trigger has to run in its database's region.
setGlobalOptions({ region: 'asia-south1', maxInstances: 5 });

const WHATSAPP_TOKEN = defineSecret('WHATSAPP_TOKEN');
// Not secret - set per salon in functions/.env.<projectId>.
const PHONE_NUMBER_ID = defineString('WHATSAPP_PHONE_NUMBER_ID', {
  description: "The salon's WhatsApp 'Phone number ID' from Meta (API Setup page) - not the phone number itself",
});
// Template names as approved in that salon's WhatsApp Manager. The wording
// to submit for each is in whatsapp.md.
const TEMPLATE_BILL = defineString('WHATSAPP_TEMPLATE_BILL', { default: 'bill_receipt' });
const TEMPLATE_BIRTHDAY = defineString('WHATSAPP_TEMPLATE_BIRTHDAY', { default: 'birthday_wish' });
const TEMPLATE_REMINDER = defineString('WHATSAPP_TEMPLATE_REMINDER', { default: 'visit_reminder' });
const TEMPLATE_LANGUAGE = defineString('WHATSAPP_TEMPLATE_LANGUAGE', { default: 'en' });
// Same 21 days as kFollowUpDays in the app's client list. Only the default:
// the owner picks the real gap on the app's WhatsApp page
// (settings/main.whatsappReminderDays).
const REMINDER_DAYS = defineInt('WHATSAPP_REMINDER_DAYS', { default: 21 });

const GRAPH_API = 'https://graph.facebook.com/v25.0';

// --- Sending -----------------------------------------------------------

async function sendToWhatsApp(message) {
  const res = await fetch(`${GRAPH_API}/${PHONE_NUMBER_ID.value()}/messages`, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${WHATSAPP_TOKEN.value()}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify(message),
  });
  const body = await res.json().catch(() => ({}));
  if (!res.ok) {
    const err = body.error || {};
    throw new Error(`WhatsApp API ${res.status}: ${err.message || 'unknown error'}${err.code ? ` (code ${err.code})` : ''}`);
  }
  return body.messages?.[0]?.id ?? null;
}

/**
 * Sends one template message at most once per [logKey]. Returns 'sent',
 * 'failed' or 'duplicate' (already sent or in flight under that key).
 *
 * A key whose last attempt FAILED is tried again rather than treated as
 * done - otherwise one bad day (an expired token, a template Meta had not
 * approved yet) used up a client's birthday wish for the whole year.
 */
async function sendOnce(logKey, { kind, customerId, customerName, to, template, params }) {
  const logRef = db.collection('whatsappLog').doc(logKey);
  try {
    await logRef.create({
      kind,
      customerId: customerId ?? null,
      customerName: customerName ?? null,
      to,
      template,
      status: 'sending',
      createdAt: FieldValue.serverTimestamp(),
    });
  } catch (err) {
    if (err.code !== 6 /* ALREADY_EXISTS */) throw err;
    // Claim the failed attempt inside a transaction, so two runs at once
    // can't both retry it and message the client twice.
    const retry = await db.runTransaction(async (tx) => {
      const snap = await tx.get(logRef);
      if (!core.canRetryLog(snap.data())) return false;
      tx.update(logRef, {
        status: 'sending',
        to,
        error: FieldValue.delete(),
        attempts: FieldValue.increment(1),
        retriedAt: FieldValue.serverTimestamp(),
      });
      return true;
    });
    if (!retry) return 'duplicate';
  }
  try {
    const messageId = await sendToWhatsApp(core.templateMessage({
      to,
      template,
      language: TEMPLATE_LANGUAGE.value(),
      params,
    }));
    await logRef.update({ status: 'sent', messageId, sentAt: FieldValue.serverTimestamp() });
    await recordSent(kind, customerId);
    return 'sent';
  } catch (err) {
    logger.warn(`WhatsApp ${kind} to ${to} failed`, { logKey, error: err.message });
    await logRef.update({ status: 'failed', error: err.message.slice(0, 500) });
    return 'failed';
  }
}

/**
 * Counts a delivered send in this month's Reports totals, and for a
 * come-back reminder stamps the client so their next bill (within 30 days)
 * is credited to it - see createBill in the app. Best effort: the message
 * has already gone, so a failure here is logged, not retried.
 */
async function recordSent(kind, customerId) {
  const counter = core.sendCounterFor(kind);
  if (!counter) return;
  try {
    const month = core.istMonthKey();
    const [y, m] = month.split('-').map(Number);
    const writes = [
      db.collection('monthlyStats').doc(month).set({
        // Same first-of-month as the app writes (IST midnight).
        month: core.istMidnight({ y, m, d: 1 }),
        wa: { [counter]: FieldValue.increment(1) },
      }, { merge: true }),
    ];
    if (kind === 'reminder' && customerId) {
      writes.push(db.collection('customers').doc(customerId).update({
        lastReminderAt: FieldValue.serverTimestamp(),
        // The app's client list only re-reads clients whose updatedAt moved.
        updatedAt: FieldValue.serverTimestamp(),
      }));
    }
    await Promise.all(writes);
  } catch (err) {
    logger.warn(`Could not record WhatsApp ${kind} in Reports`, { error: err.message });
  }
}

async function getSettings() {
  const snap = await db.collection('settings').doc('main').get();
  return snap.data() || {};
}

/** Null when the client can't be messaged: archived, not opted in, or no usable number. */
function messageableCustomer(snap) {
  if (!snap.exists) return null;
  const c = snap.data();
  if (c.archived || c.whatsappOptIn !== true) return null;
  const to = core.normalizePhone(c.phone);
  return to ? { id: snap.id, name: c.name || '', to } : null;
}

// --- Bill receipt (right after billing) --------------------------------

exports.whatsappBillReceipt = onDocumentCreated(
  { document: 'bills/{billId}', secrets: [WHATSAPP_TOKEN] },
  async (event) => {
    const bill = event.data?.data();
    // addedLater: an old bill typed in days after the visit.
    if (!bill || !bill.customerId || bill.addedLater) return;
    const settings = await getSettings();
    if (settings.whatsappEnabled !== true) return;
    if (!core.taskSettings(settings).bill) return;

    const customer = messageableCustomer(await db.collection('customers').doc(bill.customerId).get());
    if (!customer) return;

    // createBill writes the bill and its items in one transaction, so the
    // items are already there when this fires.
    const items = await event.data.ref.collection('items').get();
    const total = Number(bill.finalAmount) || 0;
    const paid = Number(bill.amountPaid ?? bill.finalAmount) || 0;

    await sendOnce(`bill_${event.params.billId}`, {
      kind: 'bill',
      customerId: customer.id,
      customerName: customer.name,
      to: customer.to,
      template: TEMPLATE_BILL.value(),
      params: [
        core.firstName(customer.name),
        settings.salonName || 'our salon',
        bill.invoiceNumber || event.params.billId,
        core.describeItems(items.docs.map((d) => d.data())),
        core.formatRupees(total),
        core.formatRupees(paid),
        core.formatRupees(Math.max(0, total - paid)),
      ],
    });
  },
);

// --- Birthdays and come-back reminders (once a day) --------------------

async function runDailyMessages(now = new Date()) {
  const settings = await getSettings();
  if (settings.whatsappEnabled !== true) return { disabled: true };
  const salonName = settings.salonName || 'our salon';
  const today = core.istDate(now);
  // The owner's per-message switches and timing (the app's WhatsApp page).
  const tasks = core.taskSettings(settings, REMINDER_DAYS.value());
  const counts = { birthdays: 0, reminders: 0, failed: 0, skipped: 0, alreadySent: 0 };

  const tally = (result, key) => {
    if (result === 'sent') counts[key] += 1;
    else if (result === 'failed') counts.failed += 1;
    else if (result === 'duplicate') counts.alreadySent += 1;
  };

  // Birthdays: an equality match on the "MM-DD" the app stores, so no index
  // needed. With "the day before" chosen, today greets tomorrow's birthdays.
  const birthdayDay = core.birthdayDayFor(today, tasks.birthdayDaysBefore);
  const birthdaySnap = tasks.birthday
    ? await db.collection('customers')
      .where('birthday', 'in', core.birthdayKeysFor(birthdayDay))
      .get()
    : { docs: [] };
  for (const doc of birthdaySnap.docs) {
    const customer = messageableCustomer(doc);
    if (!customer) { counts.skipped += 1; continue; }
    // Once per birthday date - see core.birthdayLogKey.
    tally(await sendOnce(core.birthdayLogKey(customer.id, birthdayDay), {
      kind: 'birthday',
      customerId: customer.id,
      customerName: customer.name,
      to: customer.to,
      template: TEMPLATE_BIRTHDAY.value(),
      params: [core.firstName(customer.name), salonName],
    }), 'birthdays');
  }

  // Reminders, two ways:
  //  - a client whose last bill had a service with its own gap carries the
  //    date it's due (reminderDueOn, set by the app's createBill; the
  //    earliest gap on the bill wins) - an equality match, no index needed;
  //  - everyone else: last visit exactly the salon's general N days ago, one
  //    range filter on one field, which Firestore indexes automatically.
  //    Clients with their own date are left out of this one.
  const { start, end } = core.reminderWindow(today, tasks.reminderDays);
  const [dueSnap, generalSnap] = tasks.reminder
    ? await Promise.all([
      db.collection('customers').where('reminderDueOn', '==', core.dayKey(today)).get(),
      db.collection('customers')
        .where('lastVisitAt', '>=', start)
        .where('lastVisitAt', '<', end)
        .get(),
    ])
    : [{ docs: [] }, { docs: [] }];
  const reminderDocs = [
    ...dueSnap.docs,
    ...generalSnap.docs.filter((d) => !d.data().reminderDueOn),
  ];
  for (const doc of reminderDocs) {
    const customer = messageableCustomer(doc);
    if (!customer) { counts.skipped += 1; continue; }
    const lastVisit = doc.data().lastVisitAt?.toDate?.();
    if (!lastVisit) { counts.skipped += 1; continue; }
    // Keyed on the visit being followed up, so a client is reminded once
    // per lapse however many times this runs, and by whichever path.
    const visitDay = core.visitKey(lastVisit);
    tally(await sendOnce(`reminder_${customer.id}_${visitDay}`, {
      kind: 'reminder',
      customerId: customer.id,
      customerName: customer.name,
      to: customer.to,
      template: TEMPLATE_REMINDER.value(),
      params: [core.firstName(customer.name), salonName],
    }), 'reminders');
  }

  logger.info('WhatsApp daily run', counts);
  return counts;
}

exports.whatsappDaily = onSchedule(
  { schedule: 'every day 10:00', timeZone: 'Asia/Kolkata', secrets: [WHATSAPP_TOKEN] },
  async () => {
    await runDailyMessages();
  },
);

// --- Owner's test buttons (Settings > WhatsApp) -------------------------
//
// The app can't call Meta itself (that would put the token in the app), so
// the owner's buttons write a whatsappRequests doc - firestore.rules lets
// only an active OWNER create one - and this picks it up and writes the
// outcome back onto the same doc for the app to show.

exports.whatsappRequest = onDocumentCreated(
  { document: 'whatsappRequests/{requestId}', secrets: [WHATSAPP_TOKEN] },
  async (event) => {
    const req = event.data?.data();
    if (!req || req.status !== 'pending') return;
    const ref = event.data.ref;

    // The rules already check this; re-checked here because this code acts
    // with full access whatever the rules say.
    const owner = await db.collection('employees').doc(req.requestedBy || '-').get();
    if (!owner.exists || owner.data().role !== 'OWNER' || owner.data().active !== true) {
      await ref.update({ status: 'failed', error: 'Only the salon owner can do this.' });
      return;
    }

    try {
      if (req.type === 'test') {
        const to = core.normalizePhone(req.phone);
        if (!to) throw new Error('That phone number does not look valid.');
        // hello_world is the one template every WhatsApp account has
        // pre-approved, so this proves the number and token work before any
        // of the salon's own templates are approved.
        await sendToWhatsApp(core.templateMessage({ to, template: 'hello_world', language: 'en_US' }));
        await ref.update({ status: 'done', result: `Test message sent to +${to}.` });
      } else if (req.type === 'daily') {
        const counts = await runDailyMessages();
        await ref.update({ status: 'done', result: core.dailyResultText(counts) });
      } else {
        await ref.update({ status: 'failed', error: `Unknown request type "${req.type}".` });
      }
    } catch (err) {
      logger.warn('WhatsApp request failed', { requestId: event.params.requestId, error: err.message });
      await ref.update({ status: 'failed', error: err.message.slice(0, 500) });
    }
  },
);
