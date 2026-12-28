import type { Store } from "./ledger";

// Simulator loopback can still reach Rails while the Mac has no Wi-Fi.
// These controls only run in an Expo development session or the integration test.
export function simulator(db: Store, key: string) {
  db.execSync("CREATE TABLE IF NOT EXISTS simulator_state (owner TEXT PRIMARY KEY, offline INTEGER, lose_reply INTEGER)");
  db.runSync("INSERT OR IGNORE INTO simulator_state VALUES (?,0,0)", key);
  function state() {
    return db.getFirstSync<{offline: number; lose_reply: number}>(
      "SELECT offline, lose_reply FROM simulator_state WHERE owner=?", key)!;
  }
  return {
    state,
    disconnect: (value: boolean) => db.runSync("UPDATE simulator_state SET offline=? WHERE owner=?", +value, key),
    loseReply: (value: boolean) => db.runSync("UPDATE simulator_state SET lose_reply=? WHERE owner=?", +value, key),
    async send<T extends {status: number}>(post: () => Promise<T>) {
      if (state().offline) throw Error("Simulated offline connection");
      const reply = await post();
      if ((reply.status === 201 || reply.status === 200) && state().lose_reply) {
        // Also pause retries so a reviewer can inspect the committed entry first.
        db.runSync("UPDATE simulator_state SET offline=1, lose_reply=0 WHERE owner=?", key);
        throw Error("Dropped acknowledgement after commit");
      }
      return reply;
    }
  };
}
