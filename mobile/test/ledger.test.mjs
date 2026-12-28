import { test } from "node:test";
import assert from "node:assert/strict";
import { open } from "./database.mjs";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { active, history, pending, start, stop, sync, owner, deadline, deferAccount, rateLimitUntil } from "../src/ledger.ts";
import { simulator } from "../src/simulation.ts";

const alex = { id: 1, workspace_id: 1, server: "http://localhost:3100" };
const other = { ...alex, id: 2, workspace_id: 2 };
const now = Date.UTC(2027, 0, 12, 9);
const uuid = "47d6419e-5fe0-4c57-9f9a-9ba1eb9d075a";

test("simulated connection failures are account-specific and consume only one successful response", async () => {
  const db = open();
  const network = simulator(db, owner(alex));
  network.disconnect(true);
  network.loseReply(true);
  let calls = 0;
  const create = async () => { calls++; return { status: 201 }; };
  await assert.rejects(network.send(create), /offline/);
  assert.equal(calls, 0);
  assert.equal((await simulator(db, owner(other)).send(create)).status, 201);
  network.disconnect(false);
  assert.equal((await network.send(async () => ({status: 429}))).status, 429);
  await assert.rejects(network.send(create), /acknowledgement/);
  assert.equal(network.state().offline, 1);
  network.disconnect(false);
  assert.equal((await network.send(create)).status, 201);
  assert.equal(calls, 3);
  db.close();
});

test("offline restart, lost acknowledgement and two reconnects preserve one UUID and body", async () => {
  const file = join(mkdtempSync(join(tmpdir(), "capture-")), "demo.sqlite");
  let db = open(file);
  start(db, alex, 42, uuid, "Client call", now);
  db.close();
  db = open(file);
  assert.equal(active(db, alex).started, now / 1000);
  stop(db, alex, now + 900000);
  const rows = new Map();
  const send = async body => {
    const data = JSON.parse(body);
    assert.equal(data.ended_at, "2027-01-12T09:15:00Z");
    if (!rows.has(data.client_entry_id)) {
      rows.set(data.client_entry_id, body);
      throw Error("Response lost after commit");
    }
    assert.equal(body, rows.get(data.client_entry_id));
    return { status: 200 };
  };
  await sync(db, alex, send, () => now);
  assert.equal(pending(db, alex).length, 1);
  db.close();
  db = open(file);
  await sync(db, alex, send, () => now + 3000);
  await sync(db, alex, send, () => now + 6000);
  assert.equal(rows.size, 1);
  assert.equal(history(db, alex)[0].synced, 1);
  assert.equal(pending(db, alex).length, 0);
  db.close();
});

test("an account switch does not upload another person's outstanding entry", async () => {
  const db = open();
  start(db, alex, 42, uuid, "Client call", now);
  assert.equal(active(db, other), null);
  stop(db, alex, now + 5000);
  let calls = 0;
  await sync(db, other, async () => { calls++; return { status: 201 }; });
  assert.equal(calls, 0);
  assert.equal(pending(db, alex).length, 1);
  assert.equal(history(db, other).length, 0);
  assert.equal(history(db, alex, 42).length, 1);
  assert.equal(history(db, alex, 43).length, 0);
  db.close();
});

test("an invalid clock and a failed queue insert both leave the timer running", () => {
  const db = open();
  start(db, alex, 42, uuid, "Client call", now);
  assert.throws(() => stop(db, alex, now - 1), /clock/);
  db.execSync("CREATE TRIGGER fail BEFORE INSERT ON uploads BEGIN SELECT RAISE(ABORT,'disk full'); END;");
  assert.throws(() => stop(db, alex, now + 5000), /disk full/);
  assert.equal(active(db, alex).uuid, uuid);
  assert.equal(history(db, alex).length, 0);
});

test("rate limit defers retries and conflicts remain visible", async () => {
  const db = open();
  start(db, alex, 42, uuid, "Client call", now);
  stop(db, alex, now + 1000);
  await sync(db, alex, async () => ({status: 429, retryAfter: "90"}), () => now);
  await sync(db, alex, async () => ({status: 201}), () => now + 60000);
  assert.equal(pending(db, alex)[0].attempts, 1);
  await sync(db, alex, async () => ({status: 409}), () => now + 90000);
  assert.equal(pending(db, alex)[0].state, "conflict");
  await sync(db, alex, async () => ({status: 201}), () => now + 120000);
  assert.equal(history(db, alex)[0].synced, 0);
});

test("429 covers new entries and restarts without delaying another account", async () => {
  const file = join(mkdtempSync(join(tmpdir(), "limit-")), "retries.sqlite");
  let db = open(file);
  start(db, alex, 42, uuid, "First call", now);
  stop(db, alex, now + 1000);
  await sync(db, alex, async () => ({status: 429, retryAfter: "90"}), () => now + 1000);
  db.close();
  db = open(file);
  const later = uuid.slice(0, -1) + "b";
  start(db, alex, 42, later, "Second call", now + 10000);
  stop(db, alex, now + 11000);
  const sent = [];
  const send = async payload => { sent.push(JSON.parse(payload).client_entry_id); return {status: 201}; };
  await sync(db, alex, send, () => now + 11000);
  await sync(db, alex, send, () => now + 90999);
  assert.deepEqual(sent, []);
  assert.deepEqual(pending(db, alex).map(r => r.retry_at), [now + 91000, now + 91000]);
  const separate = uuid.slice(0, -1) + "c";
  start(db, other, 43, separate, "Another workspace", now + 12000);
  stop(db, other, now + 13000);
  await sync(db, other, send, () => now + 14000);
  assert.deepEqual(sent, [separate]);
  await sync(db, alex, send, () => now + 91000);
  assert.deepEqual(sent, [separate, uuid, later]);
  assert.deepEqual(pending(db, alex), []);
  db.close();
});

test("a draft rate limit keeps the longest HTTP deadline and ignores malformed dates", () => {
  const db = open();
  const until = now + 90000;
  deferAccount(db, alex, deadline({status: 429, retryAfter: new Date(until).toUTCString()}, now, 0));
  for (const retryAfter of [null, "invalid-date", "9".repeat(500), "1"]) {
    const short = deadline({status: 429, retryAfter}, now, 0);
    assert.equal(short, now + 2000);
    deferAccount(db, alex, short);
  }
  assert.equal(rateLimitUntil(db, alex), until);
  assert.equal(rateLimitUntil(db, {...alex, server: "http://localhost:3101"}), 0);
  db.close();
});
