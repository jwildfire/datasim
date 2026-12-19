# Helpers for tests that build small workflow sets in a temporary folder.

# Write files (a named list: relative path -> text) to a new temporary
# folder and return the folder.
write_workflows <- function(files) {
  dir <- tempfile("wf")
  for (nm in names(files)) {
    f <- file.path(dir, nm)
    dir.create(dirname(f), recursive = TRUE, showWarnings = FALSE)
    writeLines(files[[nm]], f)
  }
  dir
}

# A study workflow with the given steps (YAML text, already indented by two
# spaces) and declared Reads / Calls.
study_yaml <- function(steps, reads = "[ev]", calls = "[]", appends = "[]") {
  paste0(
    "meta:\n",
    "  Type: study\n",
    "  ID: study\n",
    "  Description: Test root.\n",
    "  Reads: ", reads, "\n",
    "  Appends: ", appends, "\n",
    "  Calls: ", calls, "\n",
    "  Params:\n",
    "    n_kids: {type: integer, default: 3}\n",
    "    prob: {type: number, default: 0.5}\n",
    "    start_dt: {type: date, default: '2024-01-01'}\n",
    "steps:\n",
    steps
  )
}

# A leaf that records each event it runs over: its id, parent, type, rep
# and the text column `note` (NULL when the events have none).
rec_leaf <- paste0(
  "meta:\n",
  "  Type: leaf\n",
  "  ID: rec\n",
  "  Description: Records the events it runs over.\n",
  "  Reads: [ev]\n",
  "  Appends: [rec]\n",
  "  Calls: []\n",
  "table:\n",
  "  name: rec\n",
  "  columns:\n",
  "    - {name: parent, type: VARCHAR}\n",
  "    - {name: etype, type: VARCHAR}\n",
  "    - {name: rep, type: INTEGER}\n",
  "    - {name: note, type: VARCHAR}\n",
  "steps:\n",
  "  - name: sim.data::Sql\n",
  "    output: rows\n",
  "    params:\n",
  "      sql: |\n",
  "        INSERT INTO rec BY NAME\n",
  "        SELECT ev.parent_id AS parent, ev.event_type AS etype, ev.rep,\n",
  "               CAST(ev.note AS VARCHAR) AS note, ev.event_id, ev.event_dt AS entered_dt\n",
  "        FROM (SELECT * FROM ev) ev\n"
)

# A leaf like rec_leaf for events without a note column.
rec_leaf_plain <- sub("CAST(ev.note AS VARCHAR)", "CAST(NULL AS VARCHAR)", rec_leaf, fixed = TRUE)

# Run a study made of `steps` plus extra files; return the run.
run_steps <- function(steps, calls = "[rec]", reads = "[ev]", appends = "[]", extra = list(),
                      leaf = rec_leaf, params = list(), max_depth = 12) {
  files <- c(
    list(
      "study/study.yaml" = study_yaml(steps, reads = reads, calls = calls, appends = appends),
      "leaf/rec.yaml" = leaf
    ),
    extra
  )
  wf <- ds_workflows(write_workflows(files))
  ds_run(params = params, seed = 1, workflows = wf, max_depth = max_depth)
}

rec_rows <- function(run) {
  ds_table(run, "rec")
}

# A new in-memory DuckDB connection (quietly, where duckdb allows it).
test_con <- function(threads = NULL) {
  con <- if ("shared_home" %in% names(formals(duckdb::duckdb))) {
    DBI::dbConnect(duckdb::duckdb(shared_home = FALSE))
  } else {
    DBI::dbConnect(duckdb::duckdb())
  }
  if (!is.null(threads)) DBI::dbExecute(con, paste0("SET threads = ", threads))
  con
}

# The package's workflows, loaded once per test file that asks.
pkg_workflows <- function() ds_workflows()
