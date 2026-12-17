#!/usr/bin/env node
// Sets up a new salon's Firebase project and adds it to the app's code.
//
//   node scripts/new-salon.mjs <projectId> [--dry-run]
//
// First, in the Firebase Console: create the project and turn on
// Authentication > Email/Password. Then this command:
//   1. creates the Firestore database in Mumbai (can never be moved later)
//   2. deploys the salon rules + indexes
//   3. registers the web and Android apps (or reuses them)
//   4. allows its QR uploads (directory-project/functions/.env)
//   5. adds it to mobile/lib/firebase/salon_directory.dart
// and prints the config to paste into the operator dashboard's Add Salon.
//
// Safe to run again if a step fails: finished steps are reused, and the code
// entry is written last. Uses your own `firebase login`; stores no keys.

import { execSync } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { createInterface } from "node:readline/promises";
import { fileURLToPath } from "node:url";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..");
const DIRECTORY = join(ROOT, "mobile/lib/firebase/salon_directory.dart");
const QR_ENV = join(ROOT, "directory-project/functions/.env");
const REGION = "asia-south1";
const PACKAGE = "com.client.salon.mobile";
const OPERATOR_PROJECT = "salon-saas-87b6a";

export const validProjectId = (id) => /^[a-z][a-z0-9-]{4,28}[a-z0-9]$/.test(id || "");
export const hasSalon = (dart, id) => dart.includes(`salonId: '${id}'`);

/** The Dart file with this salon added at the end of salonFirebaseConfigs. */
export function addSalonEntry(dart, id, web, android) {
  const eol = dart.includes("\r\n") ? "\r\n" : "\n";
  const start = dart.indexOf("salonFirebaseConfigs = [");
  const end = start < 0 ? -1 : dart.indexOf(`${eol}];`, start);
  if (end < 0) throw new Error("can't find the salonFirebaseConfigs list in salon_directory.dart");
  const options = (name, cfg, keys) => [
    `    ${name}: FirebaseOptions(`,
    ...keys.map((k) => {
      if (!/^[\w.:-]+$/.test(cfg[k] || "")) throw new Error(`Firebase gave no usable ${k} for ${name}`);
      return `      ${k}: '${cfg[k]}',`;
    }),
    "    ),",
  ];
  const entry = [
    "  SalonFirebaseConfig(",
    `    salonId: '${id}',`,
    ...options("options", web, ["apiKey", "authDomain", "projectId", "storageBucket", "messagingSenderId", "appId"]),
    ...options("androidOptions", android, ["apiKey", "appId", "messagingSenderId", "projectId", "storageBucket"]),
    "  ),",
  ];
  return dart.slice(0, end) + eol + entry.join(eol) + dart.slice(end);
}

/** The .env text with this salon in ALLOWED_SALON_IDS (unchanged if it's there). */
export function allowQrUploads(env, id) {
  const line = /^ALLOWED_SALON_IDS=([^\r\n]*)/m;
  const found = env.match(line);
  if (!found) throw new Error("no ALLOWED_SALON_IDS line in directory-project/functions/.env");
  const ids = found[1].split(",").map((s) => s.trim()).filter(Boolean);
  return ids.includes(id) ? env : env.replace(line, `ALLOWED_SALON_IDS=${[...ids, id].join(",")}`);
}

/** The Android app's values out of its google-services.json. */
export function androidConfig(json, appId) {
  const g = JSON.parse(json);
  const client = g.client.find((c) => c.client_info.mobilesdk_app_id === appId);
  if (!client) throw new Error("Firebase returned no config for the Android app");
  return {
    apiKey: client.api_key[0]?.current_key,
    appId,
    messagingSenderId: g.project_info.project_number,
    projectId: g.project_info.project_id,
    storageBucket: g.project_info.storage_bucket,
  };
}

function firebaseJson(args) {
  let out;
  try {
    out = execSync(`firebase ${args} --json --non-interactive`, { cwd: ROOT, encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] });
  } catch (err) {
    let message = err.message;
    try {
      message = JSON.parse(err.stdout.slice(err.stdout.indexOf("{"))).error;
    } catch { /* not JSON: keep the plain message */ }
    throw new Error(typeof message === "string" ? message : JSON.stringify(message));
  }
  return JSON.parse(out.slice(out.indexOf("{"))).result;
}

/** Is Email/Password on? Tries a login that can't exist and reads the refusal. */
async function emailLoginOn(apiKey) {
  const res = await fetch(`https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=${apiKey}`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ email: "setup-check@example.com", password: "not-a-real-login" }),
  });
  const code = (await res.json()).error?.message || "";
  return /^(INVALID_LOGIN_CREDENTIALS|EMAIL_NOT_FOUND|INVALID_PASSWORD)/.test(code);
}

async function main() {
  const args = process.argv.slice(2);
  const dryRun = args.includes("--dry-run");
  const [id, ...extra] = args.filter((a) => a !== "--dry-run");
  if (!validProjectId(id) || extra.length) {
    throw new Error("usage: node scripts/new-salon.mjs <projectId> [--dry-run]   (the Project ID, e.g. glow-salon)");
  }
  if (id === OPERATOR_PROJECT) throw new Error(`${id} is the operator project, not a salon.`);

  const dart = readFileSync(DIRECTORY, "utf8");
  if (hasSalon(dart, id) && !dryRun) throw new Error(`${id} is already in salon_directory.dart - nothing to set up.`);
  const env = readFileSync(QR_ENV, "utf8");

  const project = firebaseJson("projects:list").find((p) => p.projectId === id);
  if (!project) throw new Error(`your Firebase login can't see a project with the ID "${id}". Create it in the Console, or check the ID.`);

  console.log(`\nProject: ${project.displayName} (${id})${dryRun ? "   DRY RUN - nothing will change" : ""}`);
  if (!dryRun) {
    console.log("This REPLACES the project's Firestore rules, so it must be the new, empty salon project.");
    const rl = createInterface({ input: process.stdin, output: process.stdout });
    const typed = await rl.question("Type the Project ID again to continue: ");
    rl.close();
    if (typed.trim() !== id) throw new Error("stopped - nothing was changed");
  }

  console.log("\n1. Firestore database");
  let dbs = [];
  try {
    dbs = firebaseJson(`firestore:databases:list --project ${id}`) || [];
  } catch { /* a brand-new project has Firestore switched off; creating below says if that's a problem */ }
  const existing = dbs.find((d) => d.name.endsWith("/(default)"));
  if (existing) {
    if (existing.locationId !== REGION) throw new Error(`its database is in ${existing.locationId}, not Mumbai (${REGION}), and can't be moved. Make a new project.`);
    console.log("   already there, in Mumbai");
  } else if (dryRun) {
    console.log(`   would create it in Mumbai (${REGION})`);
  } else {
    try {
      firebaseJson(`firestore:databases:create "(default)" --location ${REGION} --project ${id}`);
    } catch (err) {
      throw new Error(`couldn't create the database (${err.message}).\nCreate it by hand, location ${REGION}, then run this again:\nhttps://console.firebase.google.com/project/${id}/firestore`);
    }
    console.log("   created in Mumbai");
  }

  console.log("\n2. Rules and indexes");
  const deploy = `firebase deploy --only firestore:rules,firestore:indexes --project ${id} --non-interactive`;
  if (dryRun) console.log(`   would run: ${deploy}`);
  else execSync(deploy, { cwd: join(ROOT, "mobile"), stdio: "inherit" });

  console.log("\n3. Web and Android apps");
  const apps = firebaseJson(`apps:list --project ${id}`) || [];
  const appId = (label, found, create) => {
    if (found) console.log(`   ${label}: already there`);
    else if (dryRun) console.log(`   ${label}: would create it`);
    else {
      found = firebaseJson(`${create} --project ${id}`);
      console.log(`   ${label}: created`);
    }
    return found?.appId;
  };
  const webId = appId("Web", apps.find((a) => a.platform === "WEB"), 'apps:create WEB "Stylux web"');
  const androidId = appId("Android", apps.find((a) => a.platform === "ANDROID" && a.namespace === PACKAGE), `apps:create ANDROID "Stylux Android" --package-name ${PACKAGE}`);
  if (!webId || !androidId) return console.log("\nDry run finished. Nothing was changed.");

  const web = firebaseJson(`apps:sdkconfig WEB ${webId} --project ${id}`).sdkConfig;
  const android = androidConfig(firebaseJson(`apps:sdkconfig ANDROID ${androidId} --project ${id}`).fileContents, androidId);

  console.log("\n4. QR uploads and 5. app code");
  const newEnv = allowQrUploads(env, id);
  if (hasSalon(dart, id)) console.log("   already in the app's code");
  else {
    const newDart = addSalonEntry(dart, id, web, android);
    if (!dryRun) {
      writeFileSync(QR_ENV, newEnv);
      writeFileSync(DIRECTORY, newDart); // last: its entry means "set up"
    }
    console.log(`   ${dryRun ? "would add" : "added"} ${id} to both files`);
  }

  if (!(await emailLoginOn(web.apiKey))) {
    console.log(`\n!! Email/Password login looks OFF. Turn it on before Add Salon:\n   https://console.firebase.google.com/project/${id}/authentication/providers`);
  }
  if (dryRun) return console.log("\nDry run finished. Nothing was changed.");

  const { apiKey, authDomain, projectId, storageBucket, messagingSenderId, appId: webAppId } = web;
  console.log(`
Done. Still to do:
  a. Operator dashboard > Add Salon. Salon ID: ${id}. Paste this config:

const firebaseConfig = ${JSON.stringify({ apiKey, authDomain, projectId, storageBucket, messagingSenderId, appId: webAppId }, null, 2)};

  b. Turn on its QR uploads, from directory-project/:
     firebase deploy --only functions --project ${OPERATOR_PROJECT}
  c. Commit salon_directory.dart, open a pull request and merge it.
     The owner can sign in once Vercel has finished.`);
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  main().catch((err) => {
    console.error(`\nerror: ${err.message}`);
    process.exitCode = 1;
  });
}
