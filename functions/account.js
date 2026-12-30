"use strict";

const LOCKS = "_deletionLocks";
const LOCK_MS = 65 * 60 * 1000;
const MAX_AUTH_AGE_SECONDS = 300;

// 전체 순위나 다른 이용자의 이름을 내려받지 않고 주차 키만 조회한다.
async function weeklyKeys({ databaseURL, credential, fetchImpl = fetch }) {
  const url = new URL("/leaderboards/weekly.json?shallow=true", databaseURL);
  if (url.protocol !== "https:" || !/\.(firebaseio\.com|firebasedatabase\.app)$/.test(url.hostname)) {
    throw new Error("Invalid Realtime Database URL");
  }
  const { access_token: token } = await credential.getAccessToken();
  const response = await fetchImpl(url, {
    headers: { Authorization: "Bearer " + token },
    redirect: "error",
    signal: AbortSignal.timeout(15000),
  });
  if (response.status !== 200) throw new Error("Weekly lookup failed");
  const weeks = await response.json();
  if (weeks === null) return [];
  if (typeof weeks !== "object" || Array.isArray(weeks) ||
      Object.entries(weeks).some(([key, value]) => !/^w-?\d+$/.test(key) || value !== true)) {
    throw new Error("Unexpected weekly data");
  }
  return Object.keys(weeks);
}

async function forEachKey(snapshot, action) {
  const keys = [];
  snapshot.forEach(child => { keys.push(child.key); });
  for (let i = 0; i < keys.length; i += 20) {
    await Promise.all(keys.slice(i, i + 20).map(action));
  }
}

async function erase(uid, { auth, db, listWeeks, now }) {
  // 먼저 발급된 토큰으로도 삭제 중이거나 삭제된 계정의 정보를 다시 쓸 수 없도록 한다.
  await db.ref(LOCKS).child(uid).set(now() + LOCK_MS);
  const names = db.ref("names");
  const [weeks, owned] = await Promise.all([listWeeks(), names.orderByValue().equalTo(uid).get()]);
  await forEachKey(owned, key => names.child(key).transaction(current => {
    // 첫 호출은 캐시가 비어 null일 수 있다. 서버의 실제 값이 다르면 콜백이 다시 실행된다.
    if (current === null || current === uid) return null;
    return undefined;
  }));
  const removals = { ["saves/" + uid]: null, ["leaderboards/endless/" + uid]: null };
  for (const week of weeks) removals["leaderboards/weekly/" + week + "/" + uid] = null;
  await db.ref().update(removals);
  // DB 정리가 실패한 경우에는 본인이 다시 인증할 수 있도록 Auth 계정을 남긴다.
  await auth.deleteUser(uid);
}

function accountHandler({ auth, db, listWeeks, now = Date.now }) {
  return async (req, res) => {
    res.set("Cache-Control", "no-store");
    if (req.method !== "POST") {
      res.set("Allow", "POST");
      return res.status(405).json({ error: "method-not-allowed" });
    }
    if (!req.is("application/json") || req.body?.confirm !== true ||
        Object.keys(req.body).length !== 1 || Object.keys(req.query).length !== 0) {
      return res.status(400).json({ error: "confirmation-required" });
    }
    const bearer = /^Bearer ([^\s,]+)$/i.exec(req.get("Authorization") || "");
    if (!bearer) return res.status(401).json({ error: "authentication-required" });
    let claims;
    try {
      claims = await auth.verifyIdToken(bearer[1], true);
    } catch {
      return res.status(401).json({ error: "authentication-required" });
    }
    const { uid, firebase } = claims;
    const anonymous = firebase?.sign_in_provider === "anonymous";
    const issued = anonymous ? claims.iat : claims.auth_time;
    const age = Math.floor(now() / 1000) - issued;
    if (typeof uid !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(uid) ||
        (!anonymous && firebase?.sign_in_provider !== "google.com") ||
        !Number.isSafeInteger(issued) || age < 0 || age > MAX_AUTH_AGE_SECONDS) {
      return res.status(403).json({ error: "recent-login-required" });
    }
    try {
      // 익명 세션 생성 뒤 Google 계정으로 전환된 경우 오래된 익명 토큰은 받지 않는다.
      if (anonymous && (await auth.getUser(uid)).providerData.length !== 0) {
        return res.status(403).json({ error: "recent-login-required" });
      }
      await erase(uid, { auth, db, listWeeks, now });
    } catch {
      return res.status(503).json({ error: "deletion-unconfirmed" });
    }
    return res.status(200).json({ deleted: true });
  };
}

async function purgeLocks(db, cutoff = Date.now()) {
  const locks = db.ref(LOCKS);
  const expired = await locks.orderByValue().endAt(cutoff).limitToFirst(1000).get();
  await forEachKey(expired, key => locks.child(key).transaction(current => {
    // 조회 뒤 재시도가 잠금을 갱신했으면 새 만료 시각을 유지한다.
    if (current === null || (typeof current === "number" && current <= cutoff)) return null;
    return undefined;
  }));
}

module.exports = { accountHandler, purgeLocks, weeklyKeys };
