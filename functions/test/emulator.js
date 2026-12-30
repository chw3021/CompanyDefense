"use strict";

// 격리된 RTDB 에뮬레이터에만 연결한다. 인증은 로컬 테스트 대역이다.
const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const { join } = require("node:path");
const { initializeApp, deleteApp } = require("firebase-admin/app");
const { getDatabase } = require("firebase-admin/database");
const { accountHandler, purgeLocks, weeklyKeys } = require("../account");

const { rankHandler } = require("../rank");
const host = process.env.FIREBASE_DATABASE_EMULATOR_HOST;
assert.match(host || "", /^127\.0\.0\.1:\d+$/);
const projectId = "demo-company-defense";
const databaseURL = "https://" + projectId + ".firebaseio.com";
const credential = { getAccessToken: async () => ({ access_token: "owner", expires_in: 3600 }) };
const apps = [];

function client(uid, provider = "google.com") {
  const options = { projectId, databaseURL, credential };
  if (uid) options.databaseAuthVariableOverride = { uid, token: { firebase: { sign_in_provider: provider } } };
  const app = initializeApp(options, uid || "admin");
  apps.push(app);
  return getDatabase(app);
}

const local = (path, query = "") => "http://" + host + path + "?ns=" + projectId + query;

async function run() {
  const rules = readFileSync(join(__dirname, "../../database.rules.json"), "utf8");
  assert.deepEqual(JSON.parse(rules), require("../../database.rules.console.json"));
  const loaded = await fetch(local("/.settings/rules.json"), {
    method: "PUT", headers: { Authorization: "Bearer owner" }, body: rules,
  });
  assert.equal(loaded.status, 200, await loaded.text());
  const db = client();
  const owner = client("alice");
  const other = client("bob");
  const anon = client("previous", "anonymous");
  const now = Date.now();
  const week = Math.floor((now - 313200000) / 604800000);
  const weekly = "leaderboards/weekly/w" + week + "/alice";
  const rank = { week, name: "Alice", score: 300, updated: now };
  const endless = { rounds: 3, name: "Alice", score: 300, updated: now };
  const profile = { name: "Alice", gold: 1000, time: 5, games_played: 1, games_won: 0, high_score: 300,
    round_best: 3, best_scores: { 4: 300 }, audit: { week, score: 300, waves: 0, won: false } };
  const save = { name: "Alice", updated: Math.floor(now / 1000), data: JSON.stringify(profile) };
  await assert.rejects(owner.ref("saves/alice").set("invalid"), /permission.denied/i);
  await owner.ref("saves/alice").set(save);
  await other.ref("saves/bob").set(save);
  await owner.ref("names/name1").set("alice");
  await anon.ref("names/name2").set("previous");
  await anon.ref("names/name2").set("alice");
  await other.ref("names/name3").set("bob");
  const handler = rankHandler({ db, auth: { verifyIdToken: async () =>
    ({ uid: "alice", firebase: { sign_in_provider: "google.com" } }) }, channel: "test", now: () => now });
  async function publish(mode, status) {
    const request = { method: "POST", is: () => true, get: () => "Bearer local", body: { mode } };
    const response = { set() {}, status(code) { assert.equal(code, status); return this; }, json(row) { return row; } };
    return handler(request, response);
  }
  await assert.rejects(owner.ref(weekly).set(rank), /permission.denied/i);
  assert.equal((await publish("weekly", 200)).score, 300);
  assert.equal((await publish("weekly", 200)).score, 300);
  assert.equal((await publish("endless", 200)).rounds, 3);
  await db.ref("leaderboards/weekly/w1/alice").set(rank);
  await db.ref("leaderboards/weekly/w1/bob").set(rank);
  await assert.rejects(owner.ref("leaderboards/endless/alice").set(endless), /permission.denied/i);
  await assert.rejects(other.ref("saves/alice").get(), /permission.denied/i);
  await assert.rejects(other.ref("names/name1").set("bob"), /permission.denied/i);
  await assert.rejects(owner.ref("_deletionLocks/alice").set(1), /permission.denied/i);

  const handle = accountHandler({
    db,
    auth: {
      verifyIdToken: async () => ({ uid: "alice", auth_time: Math.floor(now / 1000), firebase: { sign_in_provider: "google.com" } }),
      deleteUser: async uid => {
        assert.equal(uid, "alice");
        assert.equal((await db.ref("saves/alice").get()).exists(), false);
      },
    },
    listWeeks: () => weeklyKeys({
      databaseURL, credential,
      fetchImpl: (url, options) => fetch(local(url.pathname, "&" + url.searchParams), options),
    }),
  });
  const result = await handle({
    method: "POST", is: () => true, get: () => "Bearer fake", body: { confirm: true }, query: {},
  }, {
    set() {}, status(code) { this.code = code; return this; }, json(body) { return [this.code, body]; },
  });
  assert.deepEqual(result, [200, { deleted: true }]);
  const value = (await db.ref().get()).val();
  assert.deepEqual(value.saves, { bob: save });
  assert.deepEqual(value.names, { name3: "bob" });
  assert.deepEqual(value.leaderboards, { weekly: { w1: { bob: rank } } });
  assert.ok(value._deletionLocks.alice > now);
  await publish("weekly", 403);
  await assert.rejects(owner.ref("saves/alice").set(save), /permission.denied/i);
  await assert.rejects(owner.ref("names/name1").set("alice"), /permission.denied/i);
  await assert.rejects(owner.ref(weekly).set(rank), /permission.denied/i);
  await assert.rejects(owner.ref("leaderboards/endless/alice").set(endless), /permission.denied/i);
  await anon.ref("names/legacy").set("previous");
  await assert.rejects(anon.ref("names/legacy").set("alice"), /permission.denied/i);
  await other.ref("names/name1").set("bob");
  await purgeLocks(db, now + 66 * 60000);
  assert.equal((await db.ref("_deletionLocks").get()).exists(), false);
  console.log("RTDB emulator: PASS");
}

run().finally(() => Promise.all(apps.map(app => deleteApp(app))));
