"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const { accountHandler, purgeLocks, weeklyKeys } = require("../account");

const now = 1720000000000;
const claims = { uid: "owner", auth_time: now / 1000, firebase: { sign_in_provider: "google.com" } };
const legacy = { uid: "owner", iat: now / 1000, firebase: { sign_in_provider: "anonymous" } };

function fixture(failAt = "") {
  const calls = [];
  const record = what => {
    calls.push(what);
    if (what === failAt) throw new Error("private error detail");
  };
  const values = {
    "saves/owner": "mine", "saves/other": "theirs",
    "leaderboards/endless/owner": 2, "leaderboards/endless/other": 3,
    "leaderboards/weekly/w1/owner": 4, "leaderboards/weekly/w2/owner": 5,
    "leaderboards/weekly/w2/other": 6,
    "names/one": "owner", "names/two": "owner", "names/transferred": "owner", "names/other": "other",
  };
  function ref(path = "") {
    let include = () => true;
    return {
      child: key => ref(path + "/" + key),
      set: async value => { record("lock"); values[path] = value; },
      orderByValue() { return this; },
      equalTo(who) { include = v => v === who; return this; },
      endAt(cutoff) { include = v => v <= cutoff; return this; },
      limitToFirst() { return this; },
      get: async () => {
        record(path);
        const keys = Object.keys(values).filter(k => k.startsWith(path + "/") && include(values[k]));
        if (path === "names") values["names/transferred"] = "other";
        if (path === "_deletionLocks") values["_deletionLocks/renewed"] = now + 1;
        return { forEach: cb => keys.forEach(k => cb({ key: k.split("/")[1] })) };
      },
      transaction: async fn => {
        record("transaction");
        if (fn(values[path]) === null) delete values[path];
      },
      update: async patch => {
        record("update");
        assert.equal(path, "");
        for (const [key, value] of Object.entries(patch)) {
          assert.equal(value, null);
          delete values[key];
        }
      },
    };
  }
  const deps = {
    now: () => now, db: { ref },
    auth: {
      verifyIdToken: async (token, checkRevoked) => {
        record("verify");
        assert.equal(token, "fake");
        assert.equal(checkRevoked, true);
        return claims;
      },
      getUser: async () => ({ providerData: [] }),
      deleteUser: async uid => { record("delete:" + uid); },
    },
    listWeeks: async () => { record("weeks"); return ["w1", "w2"]; },
  };
  const request = async (req = {}) => {
    const res = {
      set() {},
      status(code) { this.code = code; return this; },
      json(body) { return { code: this.code, body }; },
    };
    return accountHandler(deps)({
      method: "POST", is: () => true, get: () => "Bearer fake", body: { confirm: true }, query: {}, ...req,
    }, res);
  };
  return { deps, request, calls, values };
}

test("verified account only, preserves transferred names, Auth last", async () => {
  const { calls, values, request } = fixture();
  assert.deepEqual(await request(), { code: 200, body: { deleted: true } });
  assert.deepEqual(calls.slice(0, 2), ["verify", "lock"]);
  assert.deepEqual(calls.slice(-2), ["update", "delete:owner"]);
  assert.deepEqual(values, {
    "_deletionLocks/owner": now + 65 * 60000,
    "saves/other": "theirs", "leaderboards/endless/other": 3,
    "leaderboards/weekly/w2/other": 6, "names/other": "other", "names/transferred": "other",
  });
});

test("no ambiguous confirmation, requester-supplied UID or missing Bearer", async () => {
  const { request, calls } = fixture();
  for (const req of [
    { method: "GET" }, { body: null }, { body: { confirm: "true" } }, { is: () => false },
    { body: { confirm: true, uid: "other" } }, { query: { uid: "other" } }, { get: () => "" },
  ]) assert.ok((await request(req)).code >= 400);
  assert.deepEqual(calls, []);
});

test("provider-specific five minute window and linked legacy accounts", async () => {
  for (const rejected of [
    { ...claims, auth_time: claims.auth_time - 301, iat: claims.auth_time },
    { ...claims, auth_time: claims.auth_time + 1 }, { ...claims, auth_time: undefined },
    { ...claims, uid: "invalid/path" }, { ...claims, firebase: { sign_in_provider: "password" } },
    { ...legacy, iat: legacy.iat - 301 }, legacy,
  ]) {
    const { deps, request, calls } = fixture();
    deps.auth.verifyIdToken = async () => rejected;
    if (rejected === legacy) deps.auth.getUser = async () => ({ providerData: [{ providerId: "google.com" }] });
    assert.equal((await request()).code, 403);
    assert.deepEqual(calls, []);
  }
  for (const accepted of [{ ...claims, auth_time: claims.auth_time - 300 }, { ...legacy, iat: legacy.iat - 300 }]) {
    const { deps, request } = fixture();
    deps.auth.verifyIdToken = async () => accepted;
    assert.equal((await request()).code, 200);
  }
});

test("failure at any step never reports success or leaks the cause", async () => {
  for (const fail of ["verify", "lock", "weeks", "names", "transaction", "update", "delete:owner"]) {
    const { calls, request } = fixture(fail);
    const { code, body } = await request();
    assert.equal(code, fail === "verify" ? 401 : 503);
    assert.equal(body.deleted, undefined);
    assert.equal(JSON.stringify(body).includes("private"), false);
    if (fail !== "delete:owner") assert.ok(!calls.includes("delete:owner"));
  }
});

test("scheduled purge keeps fresh and concurrently renewed locks", async () => {
  const { deps, values } = fixture();
  values["_deletionLocks/renewed"] = now;
  values["_deletionLocks/expired"] = now;
  values["_deletionLocks/fresh"] = now + 1;
  await purgeLocks(deps.db, now);
  assert.equal(values["_deletionLocks/expired"], undefined);
  assert.equal(values["_deletionLocks/renewed"], now + 1);
  assert.equal(values["_deletionLocks/fresh"], now + 1);
});

test("shallow week enumeration validates results and keeps authorization out of URL", async () => {
  const read = (data, status = 200) => weeklyKeys({
    databaseURL: "https://demo.firebaseio.com/",
    credential: { getAccessToken: async () => ({ access_token: "test-only" }) },
    fetchImpl: async (url, options) => {
      assert.equal(url.href, "https://demo.firebaseio.com/leaderboards/weekly.json?shallow=true");
      assert.equal(options.headers.Authorization, "Bearer test-only");
      return { status, json: async () => data };
    },
  });
  assert.deepEqual(await read(null), []);
  assert.deepEqual(await read({ w5: true, w42: true }), ["w5", "w42"]);
  await assert.rejects(read(null, 403));
  await assert.rejects(read({ "w5/someone": true }));
  await assert.rejects(read({ w5: { someone: "score" } }));
});
