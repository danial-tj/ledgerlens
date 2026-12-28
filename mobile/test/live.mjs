// Isolated integration target started by bin/smoke. The short-lived token arrives on stdin.
import { open } from "./database.mjs";
import assert from "node:assert/strict";
import { readFileSync, mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fork } from "node:child_process";
import { once } from "node:events";
import { active, stop, sync, pending, owner } from "../src/ledger.ts";
import { simulator } from "../src/simulation.ts";

const server = "http://127.0.0.1:" + Number(process.argv[2]);
const token = readFileSync(0, "utf8").trim();
async function api(path, body) {
  const reply = await fetch(server + "/api/v1/" + path, {method: body ? "POST" : "GET",
    headers: { Authorization: "Bearer " + token, "Content-Type": "application/json" }, body});
  assert(reply.ok, "API status " + reply.status);
  return reply;
}
const account = { ...await (await api("account")).json(), server };
const matter = account.matters.find(m => m.client === "Aster Works");
const file = join(mkdtempSync(join(tmpdir(), "ledgerlens-live-")), "device.sqlite");
const uuid = crypto.randomUUID();
const now = Date.now() - 900000;
const child = fork(new URL("./capture-child.mjs", import.meta.url), [], {stdio: ["ignore", "ignore", "inherit", "ipc"]});
const exited = once(child, "exit");
const ready = once(child, "message", {signal: AbortSignal.timeout(10000)});
child.send({ file, account: {server, workspace_id: account.workspace_id, id: account.id}, matter: matter.id, uuid, now });
assert.equal((await Promise.race([ready, exited]))[0], "recorded");
child.kill("SIGKILL");
assert.deepEqual(await exited, [null, "SIGKILL"]);
let db = open(file);
assert.equal(active(db, account).uuid, uuid);
assert.equal(active(db, account).started, Math.floor(now / 1000));
let network = simulator(db, owner(account));
assert.equal(network.state().offline, 1);
stop(db, account, now + 900000);
const statuses = [];
const payloads = [];
async function send(payload) {
  payloads.push(payload);
  return network.send(async () => {
    const reply = await api("time_entries", payload);
    statuses.push(reply.status);
    await reply.body.cancel();
    return {status:reply.status};
  });
}
const end = now + 900000;
await sync(db, account, send, () => end);
assert.deepEqual(statuses, []);
assert.equal(pending(db, account)[0].attempts, 1);
network.disconnect(false);
await sync(db, account, send, () => end + 3000);
assert.deepEqual(statuses, [201]);
assert.equal(network.state().offline, 1);
assert.equal(pending(db, account)[0].attempts, 2);
db.close();
db = open(file);
network = simulator(db, owner(account));
for (const delay of [8000, 12000]) {
  network.disconnect(false);
  await sync(db, account, send, () => end + delay);
  network.disconnect(true);
}
assert.deepEqual(statuses, [201, 200]);
assert.equal(new Set(payloads).size, 1);
assert.equal(pending(db, account).length, 0);
const draft = await (await api("matters/" + matter.id + "/draft")).json();
const rows = draft.entries.filter(line => line.client_entry_id === uuid);
assert.equal(rows.length, 1);
assert.equal(rows[0].amount_cents, 4500);
assert.equal(draft.audit_events.filter(e => e.time_entry_id === rows[0].id).length, 1);
db.close();
console.log("PASS simulated offline → killed Node timer process → SQLite recovery → dropped Rails acknowledgement → two reconnects → one CAD 45 charge and one creation event");
