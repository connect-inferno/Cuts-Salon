// node --test scripts/new-salon.test.mjs   (touches no Firebase project)
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { addSalonEntry, allowQrUploads, androidConfig, hasSalon, validProjectId } from "./new-salon.mjs";

const dart = readFileSync(new URL("../mobile/lib/firebase/salon_directory.dart", import.meta.url), "utf8");
const common = { projectId: "glow-salon", storageBucket: "glow-salon.firebasestorage.app", messagingSenderId: "12" };
const web = { ...common, apiKey: "AIzaWeb", authDomain: "glow-salon.firebaseapp.com", appId: "1:12:web:ab" };
const android = { ...common, apiKey: "AIzaAnd", appId: "1:12:android:cd" };

test("adds the salon inside the real list and changes nothing else", () => {
  for (const src of [dart.replace(/\r\n/g, "\n"), dart.replace(/\r?\n/g, "\r\n")]) {
    const out = addSalonEntry(src, "glow-salon", web, android);
    assert.ok(hasSalon(out, "glow-salon") && !hasSalon(src, "glow-salon"));
    const at = out.indexOf("salonId: 'glow-salon'");
    assert.ok(at > out.indexOf("salonFirebaseConfigs = [") && at < out.indexOf("configForSalonId("));
    const from = out.lastIndexOf("  SalonFirebaseConfig(", at);
    const to = out.indexOf("];", at);
    assert.equal(out.slice(0, from) + out.slice(to), src);
    assert.equal(/[^\r]\n/.test(out), /[^\r]\n/.test(src)); // line endings kept
  }
});

test("refuses a missing or unsafe value instead of writing broken code", () => {
  assert.throws(() => addSalonEntry(dart, "glow-salon", { ...web, apiKey: undefined }, android), /apiKey/);
  assert.throws(() => addSalonEntry(dart, "glow-salon", { ...web, appId: "x'," }, android), /appId/);
  assert.throws(() => addSalonEntry("no list here", "glow-salon", web, android), /can't find/);
});

test("QR list gains the salon once", () => {
  const once = allowQrUploads("# note\nALLOWED_SALON_IDS=a-salon,b-salon\n", "glow-salon");
  assert.equal(once, "# note\nALLOWED_SALON_IDS=a-salon,b-salon,glow-salon\n");
  assert.equal(allowQrUploads(once, "glow-salon"), once);
  assert.throws(() => allowQrUploads("", "glow-salon"));
});

test("reads google-services.json, and checks project ids", () => {
  const json = JSON.stringify({
    project_info: { project_number: "12", project_id: "glow-salon", storage_bucket: common.storageBucket },
    client: [{ client_info: { mobilesdk_app_id: "1:12:android:cd" }, api_key: [{ current_key: "AIzaAnd" }] }],
  });
  assert.deepEqual(androidConfig(json, "1:12:android:cd"), android);
  assert.ok(validProjectId("glow-salon"));
  for (const bad of ["", "Glow", "a & del", undefined]) assert.ok(!validProjectId(bad));
});
