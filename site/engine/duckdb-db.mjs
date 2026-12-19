// The database interface sim.data-engine.mjs expects, for a DuckDB-Wasm
// connection (AsyncDuckDBConnection in the browser, the blocking connection
// in Node; both return Apache Arrow tables).
//
//   query(sql) -> { columns, rows }  rows are plain objects:
//                 DATE as "YYYY-MM-DD", TIMESTAMP as "YYYY-MM-DD HH:MM:SS",
//                 BIGINT as a number, NULL as null
//   exec(sql)  -> the rows the statement changed (DuckDB's Count), else 0
//
// No dependencies.

// Apache Arrow type ids (stable across Arrow JS versions).
const ARROW_INT = 2;
const ARROW_DECIMAL = 7;
const ARROW_DATE = 8;
const ARROW_TIMESTAMP = 10;

function pad(n, w = 2) {
  return String(n).padStart(w, "0");
}

function toMillis(v) {
  if (v instanceof Date) return v.getTime();
  if (typeof v === "bigint") return Number(v);
  return Number(v);
}

export function formatDate(v) {
  const d = new Date(toMillis(v));
  return d.getUTCFullYear() + "-" + pad(d.getUTCMonth() + 1) + "-" + pad(d.getUTCDate());
}

export function formatTimestamp(v) {
  const d = new Date(toMillis(v));
  return (
    formatDate(d) + " " + pad(d.getUTCHours()) + ":" + pad(d.getUTCMinutes()) + ":" + pad(d.getUTCSeconds())
  );
}

function converter(type) {
  switch (type.typeId) {
    case ARROW_DATE:
      return formatDate;
    case ARROW_TIMESTAMP: {
      // Arrow JS gives timestamps in milliseconds whatever the unit.
      return formatTimestamp;
    }
    case ARROW_INT:
      return (v) => (typeof v === "bigint" ? Number(v) : v);
    case ARROW_DECIMAL:
      return (v) => String(v);
    default:
      return (v) => (typeof v === "bigint" ? Number(v) : v);
  }
}

export function arrowToRows(table) {
  const fields = table.schema.fields;
  const columns = fields.map((f) => f.name);
  const conv = fields.map((f) => converter(f.type));
  const vecs = fields.map((_, i) => table.getChildAt(i));
  const rows = new Array(table.numRows);
  for (let r = 0; r < table.numRows; r++) {
    const o = {};
    for (let i = 0; i < columns.length; i++) {
      const v = vecs[i].get(r);
      o[columns[i]] = v === null || v === undefined ? null : conv[i](v);
    }
    rows[r] = o;
  }
  return { columns, rows };
}

export function wrapConnection(conn) {
  return {
    async query(sql) {
      return arrowToRows(await conn.query(sql));
    },
    async exec(sql) {
      const t = await conn.query(sql);
      const f = t.schema.fields;
      if (f.length === 1 && f[0].name === "Count" && t.numRows === 1) {
        const v = t.getChildAt(0).get(0);
        return v === null ? 0 : Number(v);
      }
      return 0;
    },
  };
}
