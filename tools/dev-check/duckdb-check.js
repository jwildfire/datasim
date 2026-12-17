// Loads DuckDB-Wasm from the vendored files only, with extension loading and
// external access off and the settings locked (as the Demo page does), runs
// one query and mounts the table viewer on two tiny made-up tables.
import * as duckdb from "../vendor/duckdb-wasm/duckdb-browser.bundle.mjs";

const out = document.getElementById("out");
const result = { ok: false };
window.__check = result;

function url(rel) {
  return new URL(rel, import.meta.url).href;
}

async function run() {
  const bundles = {
    mvp: {
      mainModule: url("../vendor/duckdb-wasm/duckdb-mvp.wasm"),
      mainWorker: url("../vendor/duckdb-wasm/duckdb-browser-mvp.worker.js"),
    },
    eh: {
      mainModule: url("../vendor/duckdb-wasm/duckdb-eh.wasm"),
      mainWorker: url("../vendor/duckdb-wasm/duckdb-browser-eh.worker.js"),
    },
  };
  const bundle = await duckdb.selectBundle(bundles);
  result.bundle = bundle.mainModule.split("/").pop();
  const worker = new Worker(bundle.mainWorker);
  const db = new duckdb.AsyncDuckDB(new duckdb.VoidLogger(), worker);
  await db.instantiate(bundle.mainModule, bundle.pthreadWorker);
  const conn = await db.connect();
  await conn.query("SET autoinstall_known_extensions = false");
  await conn.query("SET autoload_known_extensions = false");
  await conn.query("SET enable_external_access = false");
  await conn.query("SET lock_configuration = true");
  const ver = await conn.query("SELECT version() AS v");
  result.duckdb = String(ver.toArray()[0].v);
  const q =
    "SELECT md5_number_lower('a|b|c') >> 11 AS x, " +
    "(md5_number_lower('a|b|c') >> 11) / 9007199254740992.0 AS u";
  const res = await conn.query(q);
  const row = res.toArray()[0];
  result.x = String(row.x);
  result.u = String(row.u);
  const s = await conn.query(
    "SELECT current_setting('autoinstall_known_extensions') AS i, current_setting('autoload_known_extensions') AS l"
  );
  const sr = s.toArray()[0];
  result.autoinstall = String(sr.i);
  result.autoload = String(sr.l);
  await conn.close();
  await db.terminate();
  worker.terminate();
}

function mountViewer() {
  if (typeof StudyViewer === "undefined") throw new Error("StudyViewer not loaded");
  StudyViewer.mount("#viewer", {
    study: {
      name: "Made-up check study",
      kind: "Simulated",
      tables: [
        {
          id: "subjects",
          label: "Subjects",
          group: "Raw",
          records: [
            { subjid: "S-001", sex: "F", age: 54 },
            { subjid: "S-002", sex: "M", age: 61 },
          ],
        },
        {
          id: "events",
          label: "Events",
          group: "Raw",
          records: [
            { subjid: "S-001", event: "visit", day: 1 },
            { subjid: "S-002", event: "visit", day: 1 },
            { subjid: "S-002", event: "adverse event", day: 9 },
          ],
        },
      ],
    },
  });
  result.viewer = document.querySelector("#viewer").textContent.trim().slice(0, 300);
  result.viewerElements = document.querySelectorAll("#viewer *").length;
}

try {
  mountViewer();
} catch (e) {
  result.viewerError = String(e && e.message ? e.message : e);
}
try {
  await run();
  result.ok = true;
} catch (e) {
  result.error = String(e && e.message ? e.message : e);
}
out.textContent = JSON.stringify(result, null, 2);
document.title = result.ok ? "check done" : "check failed";
