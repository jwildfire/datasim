#' Run SQL as a workflow step
#'
#' The first of the two step functions. 'workr' calls it as `sim.data::Sql`
#' from a workflow file. It runs inside [ds_run()], [ds_run_workflow()] or
#' [ds_snapshot()] and takes the database connection from the active run.
#' The view `ev` holds the events the workflow is running over.
#'
#' @param sql One or more DuckDB statements separated by `;`. Each statement
#'   runs on its own, and each is recorded in the step trace with the rows it
#'   changed.
#' @param when Optional SQL boolean evaluated once against the run
#'   parameters (the one-row table `params`). When it is false the step does
#'   nothing.
#'
#' @return The number of rows the statements changed.
#' @export
Sql <- function(sql, when = NULL) {
  frame <- ds_frame("sim.data::Sql")
  step <- next_step(frame)
  run <- frame$run
  con <- run$con
  when <- sql_text(when)
  if (!is.null(when) && !eval_when(run, when, frame, step)) {
    add_trace(frame, step, "Sql", NULL, paste("-- skipped: when", when), 0, 0)
    return(0)
  }
  total <- 0
  for (s in sql_split(sql_text(sql))) {
    t0 <- Sys.time()
    n <- tryCatch(
      DBI::dbExecute(con, s),
      error = function(e) {
        stop(sprintf(
          "SQL failed in workflow '%s', step '%s' (chain %s):\n%s\n\nStatement:\n%s",
          frame$workflow, step, paste(frame$chain, collapse = " > "),
          conditionMessage(e), s
        ), call. = FALSE)
      }
    )
    add_trace(frame, step, "Sql", NULL, s, n, elapsed_ms(t0))
    total <- total + n
  }
  total
}

#' Call another workflow as a workflow step
#'
#' The second of the two step functions. 'workr' calls it as
#' `sim.data::Call`. It builds a table of events from the current events
#' (`ev`): each event row is joined with the rows of `from`, repeated
#' `repeat` times, given a new id when `as` is set, filtered by `where` and
#' extended with the `with` columns. Then the callee runs over that table.
#' The callee finishes, depth first, before the next step of the caller
#' starts. When the table is empty the callee does not run.
#'
#' The exact SQL is described in the authoring guide shipped with the
#' package (`system.file("workflows", "README.md", package = "sim.data")`).
#'
#' @param workflow Id of the workflow to run.
#' @param as Optional event type. When given, each row becomes a new event
#'   with id `<parent id>/<as>:<key>` and a row in `event_log`.
#' @param where Optional SQL boolean, evaluated on each new event row as it
#'   is before `with` is applied.
#' @param repeat Optional SQL integer, evaluated on each parent event row; the
#'   row is repeated that many times with column `rep` = 1..n. Rows with
#'   n <= 0 drop out. Without `repeat`, `rep` is 1. The parent's own rep is
#'   `ev.parent_rep` here.
#' @param with Optional named list of new or replaced columns: SQL
#'   expressions evaluated on each new event row. The entries do not see each
#'   other.
#' @param from Optional table, with an optional alias, joined to each parent
#'   event row; its columns are added to the new event rows. Neither may be
#'   `ev`, `rep`, `parent_rep` or start with `_`.
#' @param key Optional SQL expression that names each child under its parent
#'   (default `rep`, the new rep; the parent's rep is `ev.parent_rep`). Needed
#'   with `from` and `as`. It must not be NULL on any row the Call builds,
#'   before `where`: a NULL key stops the run even on a row `where` would
#'   drop.
#' @param when Optional SQL boolean evaluated once against the run
#'   parameters. When it is false the step does nothing.
#'
#' @return The number of events the callee ran over.
#' @export
Call <- function(workflow, as = NULL, where = NULL, `repeat` = NULL, with = NULL,
                 from = NULL, key = NULL, when = NULL) {
  frame <- ds_frame("sim.data::Call")
  step <- next_step(frame)
  run <- frame$run
  con <- run$con
  when <- sql_text(when)

  if (!is.null(when) && !eval_when(run, when, frame, step)) {
    add_trace(frame, step, "Call", workflow, paste("-- skipped: when", when), 0, 0)
    return(0)
  }
  depth <- frame$depth + 1L
  chain <- c(frame$chain, workflow)

  run$ev_counter <- run$ev_counter + 1L
  tbl <- paste0("_ev_", run$ev_counter)
  sql <- tryCatch(
    call_sql(con, tbl,
      as = sql_text(as), where = sql_text(where), rep_expr = sql_text(`repeat`),
      with = with, from = sql_text(from), key = sql_text(key)
    ),
    error = function(e) {
      stop(sprintf(
        "Call of '%s' in workflow '%s', step '%s': %s",
        workflow, frame$workflow, step, conditionMessage(e)
      ), call. = FALSE)
    }
  )

  inner <- attr(sql, "inner")
  sql <- as.vector(sql)
  failed <- function(e) {
    stop(sprintf(
      "Call of '%s' failed in workflow '%s', step '%s' (chain %s):\n%s\n\nStatement:\n%s",
      workflow, frame$workflow, step, paste(frame$chain, collapse = " > "),
      conditionMessage(e), sql
    ), call. = FALSE)
  }

  t0 <- Sys.time()
  # A NULL key gives a NULL event id. Look for one before `where` runs: a
  # `where` that reads ev.event_id would drop such rows without a word.
  if (!is.null(as) && !is.null(key)) {
    nk <- tryCatch(
      DBI::dbGetQuery(con, null_key_sql(inner)),
      error = failed
    )
    if (nk$nul[[1]] > 0) {
      stop(sprintf(
        paste0(
          "Call of '%s' as '%s' in workflow '%s', step '%s': the `key` is NULL for %d ",
          "of %d new events, so they have no event id; give a `key` that is never NULL."
        ),
        workflow, as, frame$workflow, step, as.integer(nk$nul[[1]]), as.integer(nk$n[[1]])
      ), call. = FALSE)
    }
  }
  tryCatch(DBI::dbExecute(con, sql), error = failed)
  on.exit(DBI::dbExecute(con, paste0("DROP TABLE IF EXISTS ", tbl)), add = TRUE)
  n <- DBI::dbGetQuery(con, paste0("SELECT count(*) AS n FROM ", tbl))$n[[1]]

  # Only a Call that would run its callee counts towards the depth: a chain
  # whose `where` has left no rows has ended.
  if (n > 0 && depth > run$max_depth) {
    stop(sprintf(
      paste0(
        "Call depth %d exceeds max_depth = %d. Chain: %s. ",
        "A workflow that calls itself needs a `where` that eventually leaves no rows."
      ),
      depth, run$max_depth, paste(chain, collapse = " > ")
    ), call. = FALSE)
  }

  if (!is.null(as) && n > 0) {
    check <- DBI::dbGetQuery(con, paste0(
      "SELECT (SELECT count(*) FILTER (WHERE event_id IS NULL) FROM ", tbl, ") AS nul, ",
      "(SELECT count(event_id) - count(DISTINCT event_id) FROM ", tbl, ") AS dup, ",
      "(SELECT count(*) FROM ", tbl, " t JOIN event_log l ON t.event_id = l.event_id) AS seen"
    ))
    if (check$nul > 0) {
      stop(sprintf(
        paste0(
          "Call of '%s' as '%s' in workflow '%s', step '%s': the `key` is NULL for %d ",
          "of %d new events, so they have no event id; give a `key` that is never NULL."
        ),
        workflow, as, frame$workflow, step, as.integer(check$nul), as.integer(n)
      ), call. = FALSE)
    }
    if (check$dup > 0 || check$seen > 0) {
      stop(sprintf(
        paste0(
          "Call of '%s' as '%s' in workflow '%s', step '%s' makes event ids that are ",
          "not unique; give a `key` that names each child."
        ),
        workflow, as, frame$workflow, step
      ), call. = FALSE)
    }
    cols <- DBI::dbListFields(con, tbl)
    dt <- if ("event_dt" %in% cols) "CAST(event_dt AS DATE)" else "CAST(NULL AS DATE)"
    DBI::dbExecute(con, paste0(
      "INSERT INTO event_log SELECT (SELECT coalesce(max(seq), 0) FROM event_log) + ",
      "row_number() OVER (ORDER BY event_id), event_id, parent_id, event_type, ",
      sql_quote(workflow), ", ", dt, " FROM ", tbl
    ))
  }
  add_trace(frame, step, "Call", workflow, sql, n, elapsed_ms(t0))

  if (n == 0) {
    return(0)
  }
  on.exit(bind_ev(con, frame$ev_table), add = TRUE, after = FALSE)
  run_workflow_in(run, workflow, tbl, depth, chain, n_events = n, trace = frame$trace)
  n
}

eval_when <- function(run, when, frame, step) {
  v <- tryCatch(
    DBI::dbGetQuery(
      run$con,
      paste0("SELECT CAST((", when, ") AS BOOLEAN) AS v FROM params")
    )$v,
    error = function(e) {
      stop(sprintf(
        "`when` failed in workflow '%s', step '%s': %s",
        frame$workflow, step, conditionMessage(e)
      ), call. = FALSE)
    }
  )
  isTRUE(v[[1]])
}

event_cols <- c("event_id", "parent_id", "event_type", "rep")

# Names the engine uses inside a Call's SQL; no event column, `with` entry or
# `from` alias may take them.
call_reserved <- c(event_cols, "parent_rep", "ev", "_ds_rep")

# The SQL that builds the callee's event table. Two layers, both named ev:
#
#   inner: one row per (parent event, from row, rep). Here `ev` is the parent
#          event; `repeat` and `key` are evaluated on it. The parent's rep is
#          `ev.parent_rep`, so that a bare `rep` (the alias `_ds_rep`) is the
#          new one. It gives each row the child's event_id, parent_id,
#          event_type and rep.
#   outer: `where` filters and `with` adds or replaces columns. Here `ev` is
#          the new event row (its own event_id, rep, inherited columns and
#          the from columns).
call_sql <- function(con, tbl, as = NULL, where = NULL, rep_expr = NULL, with = NULL,
                     from = NULL, key = NULL) {
  parent_cols <- names(DBI::dbGetQuery(con, "SELECT * FROM ev LIMIT 0"))
  inherited <- setdiff(parent_cols, event_cols)

  from_cols <- character()
  from_sel <- NULL
  if (!is.null(from)) {
    parts <- strsplit(trimws(from), "\\s+")[[1]]
    parts <- parts[tolower(parts) != "as"]
    from_cols <- names(DBI::dbGetQuery(con, paste0("SELECT * FROM ", parts[[1]], " LIMIT 0")))
    clash <- intersect(from_cols, c(parent_cols, event_cols, "parent_rep"))
    if (length(clash)) {
      stop(sprintf(
        "columns of `from` (%s) clash with event columns: %s",
        from, paste(clash, collapse = ", ")
      ), call. = FALSE)
    }
    from_sel <- paste0(parts[[length(parts)]], ".*")
  }

  if (is.null(as)) {
    id_sql <- "ev.event_id"
    parent_sql <- "ev.parent_id"
    type_sql <- "ev.event_type"
  } else {
    id_sql <- paste0(
      "ev.event_id || '/' || ", sql_quote(as), " || ':' || CAST((", key %||% "_ds_rep.rep", ") AS VARCHAR)"
    )
    parent_sql <- "ev.event_id"
    type_sql <- sql_quote(as)
  }
  rep_sql <- if (is.null(rep_expr)) {
    "(SELECT 1 AS rep) _ds_rep"
  } else {
    paste0("LATERAL (SELECT unnest(range(1, CAST((", rep_expr, ") AS BIGINT) + 1)) AS rep) _ds_rep")
  }
  inner_sel <- c(
    if (length(inherited)) "ev.* EXCLUDE (event_id, parent_id, event_type, parent_rep)",
    from_sel,
    paste0(id_sql, " AS event_id"),
    paste0(parent_sql, " AS parent_id"),
    paste0(type_sql, " AS event_type"),
    "CAST(_ds_rep.rep AS INTEGER) AS rep"
  )
  inner <- paste0(
    "  SELECT ", paste(inner_sel, collapse = ",\n         "),
    "\n  FROM (SELECT * EXCLUDE (rep), rep AS parent_rep FROM ev) ev",
    if (!is.null(from)) paste0(",\n       ", from) else "",
    ",\n       ", rep_sql
  )

  cols <- c(inherited, from_cols, event_cols)
  replace <- character()
  added <- character()
  for (nm in names(with)) {
    expr <- sql_text(with[[nm]])
    if (nm %in% cols) {
      replace <- c(replace, paste0("(", expr, ") AS ", nm))
    } else {
      added <- c(added, paste0("(", expr, ") AS ", nm))
    }
  }
  outer_sel <- paste0(
    "ev.*",
    if (length(replace)) paste0(" REPLACE (", paste(replace, collapse = ", "), ")") else ""
  )
  outer_sel <- paste(c(outer_sel, added), collapse = ",\n       ")
  out <- paste0(
    "CREATE TEMP TABLE ", tbl, " AS\n",
    "SELECT ", outer_sel, "\n",
    "FROM (\n", inner, "\n) ev",
    if (!is.null(where)) paste0("\nWHERE ", where) else ""
  )
  # The inner select (one row per new event, before `where`), for the NULL
  # key check.
  attr(out, "inner") <- inner
  out
}

# Counts the new events (before `where`) and those whose id is NULL.
null_key_sql <- function(inner) {
  paste0(
    "SELECT count(*) FILTER (WHERE event_id IS NULL) AS nul, count(*) AS n FROM (\n",
    inner, "\n) ev"
  )
}
