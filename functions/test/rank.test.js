"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const { candidate, improve } = require("../rank");
const now = 1767225600000;
const week = Math.floor((now - 313200000) / 604800000);
const profile = { name: "Kim", service_channel: "live", games_played: 3, games_won: 2, gold: 50, time: 2,
  best_scores: { 4: 450 }, high_score: 500, round_best: 3, audit: { week, waves: 5, won: false, score: 5000040 } };
const check = (patch, mode = "endless") => candidate({ data: JSON.stringify({ ...profile, ...patch }) }, mode, now, "live");

test("reject mixed profiles, invalid counters and inconsistent score", () => {
  assert.equal(check({}).rounds, 3);
  for (const patch of [{ service_channel: "test" }, { gold: -1 }, { time: 3.5 }, { games_won: 4 },
    { high_score: 400 }, { round_best: -1 }, { best_scores: { 4: 123 } }]) assert.equal(check(patch), null);
});
test("server week and completed waves bound the audit score", () => {
  assert.equal(check({}, "weekly").score, 5000040);
  const waves = [10, 11, 11, 12, 12][week % 5];
  const completed = { week, won: true, waves, score: waves * 1000000 + 834510 };
  assert.equal(check({ audit: completed }, "weekly").score, completed.score);
  assert.equal(check({ audit: { ...completed, won: false } }, "weekly"), null);
  for (const patch of [{ week: week - 1 }, { waves: 2 }, { score: 5800000 }])
    assert.equal(check({ audit: { ...profile.audit, ...patch } }, "weekly"), null);
});
test("duplicate and lower rankings do not move the original timestamp", () => {
  const row = check({});
  assert.equal(improve(row, { ...row, updated: 123 }), undefined);
  assert.equal(improve(row, { ...row, rounds: 2 }), undefined);
  assert.equal(improve(row, { ...row, updated: 123, name: "Lee" }).updated, row.updated);
});

test("refuse unsigned, anonymous or client-supplied scores before touching storage", async () => {
  const { rankHandler } = require("../rank");
  const handler = rankHandler({ auth: { async verifyIdToken(token) {
    if (!token) throw new Error();
    return { uid: "anonymous", firebase: { sign_in_provider: "anonymous" } };
  } } });
  for (const [body, authorization, expected] of [
    [{ mode: "weekly", score: 100 }, "Bearer local", 400],
    [{ mode: "endless" }, "", 401],
    [{ mode: "weekly" }, "Bearer local", 401],
  ]) {
    await handler({ body, method: "POST", is: () => true, get: () => authorization },
      { set() {}, status(n) { assert.equal(n, expected); return this; }, json() {} });
  }
});
