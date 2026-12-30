"use strict";

const integer = (n, max) => Number.isSafeInteger(n) && n >= 0 && n <= max;

// 순위 요청에는 점수나 UID를 받지 않는다. 인증한 계정의 마지막 동기화 기록만 사용한다.
function candidate(snapshot, mode, now, channel) {
  if (typeof snapshot?.data !== "string" || Buffer.byteLength(snapshot.data) > 262144) return null;
  let p;
  try { p = JSON.parse(snapshot.data); } catch { return null; }
  if (!p || (p.service_channel ?? "test") !== channel ||
      typeof p.name !== "string" || !p.name.trim() || [...p.name].length > 10 || /[\x00-\x1f]/.test(p.name) ||
      !integer(p.gold, 1e12) || !integer(p.time, 1e8) || !integer(p.corp_card ?? 0, 1e8) ||
      !integer(p.games_played, Number.MAX_SAFE_INTEGER) || !integer(p.games_won, p.games_played)) return null;
  const base = { name: p.name, updated: Math.floor(now / 1000) };
  if (mode === "weekly") {
    const week = Math.floor((now - 313200000) / 604800000);
    const a = p.audit;
    // Weekly.MAPS 순서의 각 근무지 웨이브 수. 승리 시 남은 목숨은 1~8이다.
    const last = [10, 11, 11, 12, 12][week % 5];
    if (!a || a.week !== week || !integer(a.score, 12899999) || !a.score ||
        !integer(a.waves, last) || a.won !== (a.waves === last) ||
        Math.floor(a.score / 1000000) !== a.waves ||
        (a.score % 1000000 >= 100000) !== a.won || a.score % 1000000 >= 900000) return null;
    return { ...base, week, score: a.score };
  }
  if (mode !== "endless") return null;
  const rounds = p.round_best;
  const score = p.best_scores?.["4"];
  if (!integer(rounds, 1e8) || !rounds || !integer(score, Number.MAX_SAFE_INTEGER) ||
      score % 10 !== 0 || score > (rounds + 1) * (5000 + rounds) ||
      !integer(p.high_score, Number.MAX_SAFE_INTEGER) || score > p.high_score) return null;
  return { ...base, rounds, score };
}

function improve(old, next) {
  if (!old) return next;
  if (old.score > next.score || (old.rounds ?? 0) > (next.rounds ?? 0)) return;
  if (old.score === next.score && old.rounds === next.rounds) {
    return old.name === next.name ? undefined : { ...old, name: next.name };
  }
  return next;
}

function rankHandler({ auth, db, channel, now = Date.now }) {
  return async (req, res) => {
    res.set("Cache-Control", "no-store");
    if (req.method !== "POST" || !req.is("application/json") ||
        !["weekly", "endless"].includes(req.body?.mode) || Object.keys(req.body).length !== 1)
      return res.status(400).json({ error: "invalid-request" });
    const bearer = /^Bearer (\S+)$/.exec(req.get("authorization") || "");
    let uid;
    try {
      const token = await auth.verifyIdToken(bearer?.[1] || "", true);
      if (token.firebase?.sign_in_provider !== "google.com") throw new Error();
      uid = token.uid;
    } catch { return res.status(401).json({ error: "authentication" }); }
    try {
      const lock = db.ref("_deletionLocks").child(uid);
      if ((await lock.get()).exists()) return res.status(403).json({ error: "locked" });
      const snapshot = (await db.ref("saves").child(uid).get()).val();
      const next = candidate(snapshot, req.body.mode, now(), channel);
      if (!next) return res.status(422).json({ error: "invalid-record" });
      const row = db.ref(next.week ? "leaderboards/weekly/w" + next.week : "leaderboards/endless").child(uid);
      const result = await row.transaction(old => improve(old, next));
      if ((await lock.get()).exists()) {
        await row.remove();
        return res.status(403).json({ error: "locked" });
      }
      return res.status(200).json(result.snapshot.val());
    } catch { return res.status(503).json({ error: "unavailable" }); }
  };
}

module.exports = { candidate, improve, rankHandler };
