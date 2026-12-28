import { DatabaseSync } from "node:sqlite";
import { prepare } from "../src/ledger.ts";

export function open(filename = ":memory:") {
  const sql = new DatabaseSync(filename);
  const db = {
    execSync: s => sql.exec(s),
    runSync: (s, ...v) => sql.prepare(s).run(...v),
    getFirstSync: (s, ...v) => sql.prepare(s).get(...v) ?? null,
    getAllSync: (s, ...v) => sql.prepare(s).all(...v),
    withTransactionSync: work => {
      sql.exec("BEGIN");
      try { work(); sql.exec("COMMIT"); }
      catch (e) { sql.exec("ROLLBACK"); throw e; }
    },
    close: () => sql.close()
  };
  prepare(db);
  return db;
}
