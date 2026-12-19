// Step-name check for the JavaScript engine (site/engine/sim.data-engine.mjs).
//
// The engine runs a step by its name: sim.data::Sql or sim.data::Call, and,
// for workflows written for datasim 0.1.x, datasim::Sql or datasim::Call.
// Any other name must stop the run with an error rather than skip the step.
// This check needs no database and no packages: it runs a one-step workflow
// on a stand-in database that only records the statements it is given.
//
// Run from the repository root:  node tools/parity/step-names.mjs
// Exits 1 on any failure. See tools/parity/README.md.

import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const repo = path.resolve(here, "..", "..");
const { runStudy, stepKind } = await import(path.join(repo, "site", "engine", "sim.data-engine.mjs"));

let failed = 0;
function check(label, ok) {
  console.log((ok ? "ok        " : "FAILED    ") + label);
  if (!ok) failed++;
}

// A database that records every statement and changes no rows.
function recordingDb() {
  const log = [];
  return {
    log,
    async exec(sql) {
      log.push(sql);
      return 0;
    },
    async query(sql) {
      log.push(sql);
      return { columns: [], rows: [] };
    },
  };
}

// A workflow set of one study workflow with one Sql step named `name`.
function engineWith(name) {
  return {
    root: "study",
    params: {},
    macros: "",
    macro_statements: [],
    tables: [],
    reference: [],
    workflows: {
      study: {
        id: "study",
        level: "study",
        meta: {},
        steps: [{ name, output: "go", params: { sql: "SELECT 42" }, statements: ["SELECT 42"] }],
      },
    },
  };
}

async function runWith(name) {
  const db = recordingDb();
  try {
    const run = await runStudy(db, engineWith(name), { seed: 1 });
    return { ran: db.log.includes("SELECT 42"), trace: run.trace.map((t) => t.statement), error: null };
  } catch (e) {
    return { ran: db.log.includes("SELECT 42"), trace: null, error: String(e && e.message ? e.message : e) };
  }
}

check("stepKind(sim.data::Sql) is Sql", stepKind("sim.data::Sql") === "Sql");
check("stepKind(sim.data::Call) is Call", stepKind("sim.data::Call") === "Call");
check("stepKind(datasim::Sql) is Sql (datasim 0.1.x name)", stepKind("datasim::Sql") === "Sql");
check("stepKind(datasim::Call) is Call (datasim 0.1.x name)", stepKind("datasim::Call") === "Call");
for (const bad of ["datasim::Query", "sim.data::sql", "Sql", "base::print", "toString", "__proto__", ""]) {
  check("stepKind(" + JSON.stringify(bad) + ") is null", stepKind(bad) === null);
}

const now = await runWith("sim.data::Sql");
const old = await runWith("datasim::Sql");
check("a sim.data::Sql step runs", now.error === null && now.ran);
check("a datasim::Sql step runs", old.error === null && old.ran);
check("both names give the same trace", now.trace !== null && now.trace.length > 0 && JSON.stringify(now.trace) === JSON.stringify(old.trace));

const unknown = await runWith("datasim::Query");
check(
  "an unknown step name stops the run with an error",
  unknown.error !== null && unknown.error.includes("unknown step datasim::Query") && !unknown.ran
);

if (failed) {
  console.log(failed + " check(s) failed");
  process.exit(1);
}
console.log("step names: ok");
