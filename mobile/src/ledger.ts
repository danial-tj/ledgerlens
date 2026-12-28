// This small interface is implemented by Expo SQLite and by the Node SQLite test adapter.
type Value = string | number | null;
export interface Store {
  execSync(sql: string): void;
  runSync(sql: string, ...values: Value[]): unknown;
  getFirstSync<T>(sql: string, ...values: Value[]): T | null;
  getAllSync<T>(sql: string, ...values: Value[]): T[];
  withTransactionSync(work: () => void): void;
}

export type Account = { server: string; workspace_id: number; id: number };
export type Capture = { uuid: string; started: number; matter: number; note: string; ended: number | null };
export type Pending = { uuid: string; payload: string; attempts: number; retry_at: number;
  state: "pending" | "conflict" | "blocked"; message: string };
type Reply = { status: number; retryAfter?: string | null; message?: string };
type Sender = (payload: string) => Promise<Reply>;

export function owner(account: Account) {
  return JSON.stringify([account.server, account.workspace_id, account.id]);
}

export function prepare(db: Store) {
  db.execSync(`PRAGMA journal_mode=WAL;
    PRAGMA foreign_keys=ON;
    CREATE TABLE IF NOT EXISTS captures (
      uuid TEXT PRIMARY KEY, owner TEXT NOT NULL, workspace INTEGER NOT NULL,
      timekeeper INTEGER NOT NULL, matter INTEGER NOT NULL, started INTEGER NOT NULL,
      ended INTEGER, note TEXT NOT NULL, synced INTEGER NOT NULL DEFAULT 0,
      CHECK(ended IS NULL OR ended > started));
    CREATE UNIQUE INDEX IF NOT EXISTS active_timer ON captures(owner) WHERE ended IS NULL;
    CREATE TABLE IF NOT EXISTS uploads (
      uuid TEXT PRIMARY KEY REFERENCES captures(uuid), owner TEXT NOT NULL, payload TEXT NOT NULL,
      attempts INTEGER NOT NULL DEFAULT 0, retry_at INTEGER NOT NULL DEFAULT 0,
      state TEXT NOT NULL DEFAULT 'pending', message TEXT NOT NULL DEFAULT '');
    CREATE INDEX IF NOT EXISTS due ON uploads(owner, state, retry_at);
    CREATE TABLE IF NOT EXISTS account_limits (
      owner TEXT PRIMARY KEY, retry_at INTEGER NOT NULL);`);
}

export function active(db: Store, account: Account) {
  return db.getFirstSync<Capture>("SELECT * FROM captures WHERE owner=? AND ended IS NULL", owner(account));
}

export function pending(db: Store, account: Account) {
  // A capture completed during a cooldown inherits the same deadline, even after restart.
  return db.getAllSync<Pending>(`SELECT u.uuid, u.payload, u.attempts, u.state, u.message,
    MAX(u.retry_at, COALESCE(l.retry_at, 0)) AS retry_at FROM uploads u
    LEFT JOIN account_limits l ON u.owner=l.owner WHERE u.owner=? ORDER BY u.rowid`, owner(account));
}

export function rateLimitUntil(db: Store, account: Account) {
  return db.getFirstSync<{retry_at: number}>(
    "SELECT retry_at FROM account_limits WHERE owner=?", owner(account))?.retry_at ?? 0;
}

export function deferAccount(db: Store, account: Account, until: number) {
  db.runSync(`INSERT INTO account_limits(owner, retry_at) VALUES (?,?)
    ON CONFLICT(owner) DO UPDATE SET retry_at=MAX(retry_at,excluded.retry_at)`, owner(account), until);
}

export function history(db: Store, account: Account, matter?: number) {
  return db.getAllSync<Capture & {synced: number}>(
    `SELECT * FROM captures WHERE owner=? AND ended IS NOT NULL
      AND (? IS NULL OR matter=?) ORDER BY started DESC LIMIT 10`, owner(account), matter ?? null, matter ?? null);
}

export function start(db: Store, account: Account, matter: number, uuid: string, note: string, now: number) {
  if (!note.trim() || note.length > 500) throw Error("Enter a work description.");
  db.runSync(`INSERT INTO captures(uuid, owner, workspace, timekeeper, matter, started, note)
    VALUES (?,?,?,?,?,?,?)`, uuid, owner(account), account.workspace_id, account.id,
    matter, Math.floor(now / 1000), note.trim());
}

const utc = (seconds: number) => new Date(seconds * 1000).toISOString().replace(".000Z", "Z");

export function stop(db: Store, account: Account, now: number) {
  db.withTransactionSync(() => {
    const timer = active(db, account);
    const end = Math.floor(now / 1000);
    if (!timer || end <= timer.started) throw Error("The clock has not advanced. Check the device time and retry.");
    const payload = JSON.stringify({ client_entry_id: timer.uuid, note: timer.note, matter_id: timer.matter,
      started_at: utc(timer.started), ended_at: utc(end) });
    db.runSync("UPDATE captures SET ended=? WHERE uuid=? AND owner=?", end, timer.uuid, owner(account));
    db.runSync("INSERT INTO uploads(uuid, owner, payload) VALUES (?,?,?)", timer.uuid, owner(account), payload);
  });
}

export function deadline(reply: Reply, now: number, attempts: number) {
  const backoff = Math.min(300000, 2000 * 2 ** Math.min(attempts, 8));
  const header = reply.retryAfter;
  const retryAt = header && (/^\d+$/.test(header) ? now + Number(header) * 1000 : Date.parse(header));
  return Math.max(now + backoff, typeof retryAt === "number" && Number.isSafeInteger(retryAt) ? retryAt : 0);
}

export async function sync(db: Store, account: Account, send: Sender, now = Date.now,
                           stillCurrent: () => boolean = () => true) {
  const key = owner(account);
  if (rateLimitUntil(db, account) > now()) return;
  for (const item of pending(db, account)) {
    if (!stillCurrent()) return;
    if (item.state !== "pending" || item.retry_at > now()) continue;
    let reply: Reply;
    try {
      reply = await send(item.payload);
    } catch {
      reply = {status: 0, message: "No acknowledgement. Retry scheduled."};
    }
    if (reply.status === 200 || reply.status === 201) {
      db.withTransactionSync(() => {
        db.runSync("UPDATE captures SET synced=1 WHERE uuid=? AND owner=?", item.uuid, key);
        db.runSync("DELETE FROM uploads WHERE uuid=? AND owner=?", item.uuid, key);
      });
    } else {
      const transient = [0, 401, 408, 429].includes(reply.status) || reply.status >= 500;
      const state = transient ? "pending" : reply.status === 409 ? "conflict" : "blocked";
      const message = reply.message || (transient ? "Retry scheduled." : "Check the record in the review desk.");
      const retryAt = deadline(reply, now(), item.attempts);
      db.withTransactionSync(() => {
        db.runSync(`UPDATE uploads SET state=?, message=?, attempts=attempts+1, retry_at=?
          WHERE uuid=? AND owner=?`, state, message, retryAt, item.uuid, key);
        if (reply.status === 429) deferAccount(db, account, retryAt);
        if (reply.status === 401) {
          db.runSync("UPDATE uploads SET retry_at=MAX(retry_at, ?) WHERE owner=?", retryAt, key);
        }
      });
      if ([401, 429].includes(reply.status)) return;
    }
  }
}
