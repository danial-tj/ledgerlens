// The integration test terminates only this child, with the SQLite file still open.
import { open } from "./database.mjs";
import { owner, start } from "../src/ledger.ts";
import { simulator } from "../src/simulation.ts";

process.once("message", ({file, account, matter, uuid, now}) => {
  const db = open(file);
  const network = simulator(db, owner(account));
  network.disconnect(true);
  network.loseReply(true);
  start(db, account, matter, uuid, "Offline sample", now);
  const timeout = setTimeout(() => process.exit(1), 10000);
  process.once("disconnect", () => clearTimeout(timeout));
  process.send("recorded");
});
