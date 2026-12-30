"use strict";

const { initializeApp } = require("firebase-admin/app");
const { getAuth } = require("firebase-admin/auth");
const { getDatabase } = require("firebase-admin/database");
const { onRequest } = require("firebase-functions/v2/https");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const { accountHandler, purgeLocks, weeklyKeys } = require("./account");

const app = initializeApp();
const region = "us-central1";

exports.deleteAccount = onRequest({ region, invoker: "public", cors: true, timeoutSeconds: 120 }, (req, res) => {
  const db = getDatabase(app);
  return accountHandler({
    auth: getAuth(app),
    db,
    listWeeks: () => weeklyKeys({ databaseURL: db.ref().toString(), credential: app.options.credential }),
  })(req, res);
});

exports.purgeDeletionLocks = onSchedule({ region, schedule: "every 60 minutes" }, async () => {
  try {
    await purgeLocks(getDatabase(app));
  } catch {
    throw new Error("Deletion lock cleanup failed");
  }
});

const { rankHandler } = require("./rank");
exports.submitRank = onRequest({ region, invoker: "public", timeoutSeconds: 20 }, (req, res) =>
  rankHandler({
    db: getDatabase(app), auth: getAuth(app),
    channel: process.env.GCLOUD_PROJECT === "company-defense" ? "test" : "live",
  })(req, res));
