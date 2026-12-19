# sim.data

sim.data simulates the raw data of a clinical trial. The simulation is a set of
composable YAML workflows whose steps are SQL, run by
[workr](https://github.com/Gilead-Public/workr) with [DuckDB](https://duckdb.org)
in R. The same workflow files also run in the browser, on DuckDB-Wasm, and every
value is a pure function of a seed, so the same seed gives the same data in both.
All data is simulated; no real study, site or person is involved.
sim.data was released as datasim 0.1.0.

Site: <https://jwildfire.github.io/sim.data/>

- [Home](https://jwildfire.github.io/sim.data/): what sim.data is.
- [Demo](https://jwildfire.github.io/sim.data/demo/): run a study in your browser and trace any row back to the step that made it.
- [Design](https://jwildfire.github.io/sim.data/design/): how the workflows fit together, with a map you can click.

The study is simulated once, on one timeline: sites open, participants are
screened, enrolled, dosed and visited, adverse events and deviations happen,
participants finish or leave, and forms are entered, queried and changed. Every
row records the event that made it and the day it reached the database, so a
snapshot at any date is the rows entered by that date. Raw column names are the
ones the 'gsm' mapping workflows read.

## Install

```r
# install.packages("pak")
pak::pak("jwildfire/sim.data")
```

workr is not on CRAN. It comes from its public repository, pinned to tag
v1.1.1, through the `Remotes` line in `DESCRIPTION`, so `pak` installs it for
you. Every other dependency is on CRAN.

## Example

```r
library(sim.data)

run <- ds_run(list(n_participants = 100, n_sites = 10), seed = 1)
snap <- ds_snapshot(run, "2024-12-31")
sapply(snap, nrow)
head(snap$Raw_AE[, c("subjid", "mdrpt_nsv", "aetoxgr", "aest_dt", "aeongo")], 3)

# Monthly snapshots, as a list of raw data by date
snaps <- ds_snapshots(run, seq(as.Date("2024-02-01"), by = "month", length.out = 11) - 1)
sapply(snaps, function(s) nrow(s$Raw_AE))

ds_close(run)
```

- `ds_params()` lists the study parameters and their defaults.
- `ds_event_log(run)` lists every event, and `ds_trace(run)` shows which step made what.
- `ds_graph()` describes every workflow, for drawing.
- A default run takes about one second.

## Raw domains

Row counts are from the example above (seed 1, 100 participants screened, 10
sites) in the snapshot at 2024-12-31. "Made by" is the leaf workflow that
appends the rows and the event workflow that calls it.

| Table | Made by | Rows |
|---|---|---|
| Raw_STUDY | `raw_study`, from `study` | 1 |
| Raw_SITE | `raw_site`, from `site` | 10 |
| Raw_SUBJ | `raw_subj`, from `participant_record` | 100 |
| Raw_ENROLL | `raw_enroll`, from `enrollment` | 100 |
| Raw_Randomization | `raw_randomization`, from `enrollment` | 68 |
| Raw_IE | `raw_ie`, from `screening` | 1000 |
| Raw_Baseline | `raw_baseline`, from `screening` | 100 |
| Raw_VISIT | `raw_visit`, from `visit` | 538 |
| Raw_VS | `raw_vs`, from `visit` | 537 |
| Raw_LB | `raw_lb`, from `lab_panel` | 16354 |
| Raw_PK | `raw_pk`, from `visit` | 320 |
| Raw_OverallResponse | `raw_overallresponse`, from `visit` | 189 |
| Raw_AE | `raw_ae`, from `adverse_event` | 204 |
| Raw_ConMeds | `raw_conmeds`, from `adverse_event` | 150 |
| Raw_PD | `raw_pd`, from `deviations` | 107 |
| Raw_AntiCancer | `raw_anticancer`, from `anticancer` | 7 |
| Raw_SDRGCOMP | `raw_sdrgcomp`, from `treatment_end` | 64 |
| Raw_STUDCOMP | `raw_studcomp`, from `study_end` | 67 |
| Raw_Consents | `raw_consents`, from `study_end` | 5 |
| Raw_Death | `raw_death`, from `death` | 1 |
| Raw_DATAENT | `raw_dataent`, from `data_entry` | 2778 |
| Raw_DATACHG | `raw_datachg`, from `data_entry` | 11576 |
| Raw_QUERY | `raw_query`, from `data_query` | 803 |

- Deaths are the share `death_rate` (default 5%) of enrolled participants'
  fates. A participant whose death would come after the study end is still
  on study then and is closed out alive, so fewer deaths are recorded than
  the share suggests; this study has one.
- Raw_AE grades run from 1 to 4; a grade 4 event is always serious, and a
  lower grade is serious less often (grade 3 30%, grade 2 10%, grade 1 3%).
  A death whose cause is an adverse event also has its fatal adverse event:
  grade 5, serious, ending on the day of death.
- The tests check the 21 raw tables that the 'gsm' mapping workflows read
  against a kept list of the columns and types they read
  (`tests/testthat/fixtures/gsm_raw_columns.csv`, taken from gsm.mapping
  1.1.6); the mappings do not read Raw_VS or Raw_ConMeds. gsm.mapping is
  not on CRAN, so the package does not use it and CI does not install it. `tools/gsm-mapping-check.R` is a local check for a
  machine that has gsm.mapping 1.1.6: it compares the kept list with it and
  runs all its mapping workflows on full snapshots of the default study with
  seeds 1 and 2 and on a mid-study snapshot of a larger study. Of the 23
  mappings, 22 run there; the Consents mapping needs `gsm.endpoints`, and is
  reported as skipped when that is not installed. Mapped_SUBJ holds enrolled
  participants only, so the screening forms of a screen failure come out of
  the Mapped_DATAENT, Mapped_DATACHG and Mapped_QUERY mappings without a
  subjid; the check allows that and nothing else.

## Not in 0.2.0

- Optional study design and study results, such as outcomes by arm.
- Lab result modeling beyond simple draws (each result is one draw with a
  grade share, and the related results of a sample follow it; no trends, no
  drug effect).
- ECG and questionnaires.
- Outlier intensity and site hotspots.
- Injected runs of identical vital signs.
- Renaming to mapped names: tables come back with raw names only.
- Data entry rows for records made outside a visit: Raw_DATAENT holds the
  forms of every visit (screening forms included) and of adverse events;
  enrollment, randomization, deviations, medications, new anticancer
  therapy, consent withdrawal, death and the end-of-study records of a
  participant with no closing visit have no entry row.
- Prior therapy: Raw_AntiCancer holds only new therapy started after first dose.
- Follow-up as its own phase: a participant who finishes treatment has the
  Follow-up visit two visit gaps after End of Treatment and leaves the study
  on the last day on study; there are no further follow-up contacts.
- Treatment that stops on progression: once a response visit records
  progressive disease, every later response is progressive disease, but
  treatment and visits go on as planned. Each participant's fate and last
  day are drawn once, before any visit, and every domain conforms to them;
  ending treatment at progression means drawing the response before the
  fate, a change to how every domain is driven that 0.2.0 does not make.
- Lab, vital sign and response values that change over time: each value is
  drawn on its own at each visit, kept within plausible limits.
- Visit, form, lab and pharmacokinetic sample lists as parameters: they are
  fixed reference tables.
- A TypeScript engine (planned for a later release). The browser engine in 0.2.0 is
  JavaScript on DuckDB-Wasm.

## Differences from gsm.datasim

- One timeline with snapshots as views, instead of regenerating the data for each snapshot.
- Adverse event terms come from a reference table.
- Subject ids are sequential (`S0001`, `S0002`, ...).
- Deaths are the share `death_rate` (default 5%) of participant fates, drawn once per participant; a participant whose death would fall after the study end is still on study then, and is closed out alive.
- A third of the participants who leave early leave before their first dose:
  they end within four weeks of enrollment, with no visits.
- Participants still on study when the study ends get end-of-treatment and
  end-of-study records dated the study's last day, with the reason 'Study
  Terminated by Sponsor': the study closes at its planned end, and they did
  not finish their course. This is on purpose. In a study shorter than the
  treatment course (seven visit gaps after first dose, plus enrollment) most
  participants end this way and every site shows a high discontinuation
  rate; make `months` at least `enroll_months` plus about seven months for
  default rates.
- A participant who finishes treatment has an End of Treatment visit on the
  day treatment ends; one who stops treatment early but stays on study has it
  on the last day on study.
- Raw_SITE `site_status` and Raw_STUDY `status` follow the snapshot date:
  Active until the site closes or the database locks, then Closed.
- Deviations that cite an eligibility criterion come only from the criteria
  the participant failed; the general deviation slots draw other terms.
- End dates and ongoing flags are derived from the snapshot date.
- Dates are real: each row falls inside the participant's own time on study, and nothing after enrollment exists for screen failures.
- Raw_ENROLL keeps screen failures, and Raw_SUBJ matches it.
- Visits are dated from each participant's own screening and first-dose dates, not one shared chain of dates per batch.
- Every screened participant has the Screening visit (vital signs, labs and the screening forms); only dosed participants get later visits, and a visit is kept only if its planned day is on or before the participant's end.
- Raw_LB has 34 tests written fresh, with numeric results, units and ranges, drawn at every visit but follow-up. Hematocrit and erythrocytes follow hemoglobin, and neutrophils and lymphocytes follow (and never add up to more than) leukocytes.
- Raw_OverallResponse has one row per response visit, with a different response mix.
- Raw_PK has 5 samples per participant at the first three visits.
- Raw_VS has height drawn once per participant, weight as a baseline plus small variation, and body surface area computed.
- Raw_DATAENT also holds visit forms, each entered the day its table is.
- Raw_SUBJ time on treatment runs from first dose to the end of treatment date in Raw_SDRGCOMP; age (18 to 85, mean about 62) and race (by the site's country) fit an oncology study.
- Raw_ConMeds draws each medication from two listed for its adverse event term, and a snapshot blanks end dates after its date, as Raw_AE does.
- Raw_DATACHG has one row per field of each entered form, and its changes stop at the study end; a snapshot counts only the changes made by its date.
- Raw_QUERY has one row per query, with re-queries up to three per form; status and age are worked out from the open, answer and close dates as of the snapshot.
- Raw_IE has one row per criterion for every screened participant, and the results follow the enrollment decision.
- Raw_Baseline has one row per screened participant, dated after the participant's own screening.
- Raw_PD belongs to enrolled participants only, with a real term from a reference table; some deviations come from a criterion the participant did not meet.
- Randomization, end of treatment, end of study, consent withdrawal, death and new anticancer therapy follow each participant's own fate and dates.

## Adding a domain

1. Add a leaf workflow, `inst/workflows/leaf/raw_<x>.yaml`, that declares its table and appends rows with one SQL statement.
2. Add an event workflow if it needs one, and one `Call` step to the parent workflow (for example `participant_record`).
3. Run `ds_workflows()`: it checks every workflow and names any mismatch.

The full guide, with a worked example, is
[`inst/workflows/README.md`](inst/workflows/README.md).

## The browser engine and the parity check

The Demo page runs the same SQL in `site/engine/sim.data-engine.mjs`, a small
JavaScript engine over DuckDB-Wasm. `tools/parity/` checks that it makes
exactly the rows the R package makes: it runs five studies in both engines and
compares every table, the snapshots (with their row order) and the order of
every statement, then runs a small set of test workflows that skip steps by
`when` and stop with errors, and checks that both engines accept or reject the
same parameters and seeds alike. Both engines run with the same DuckDB
settings as the Demo page (no extensions, no file or network access, settings
locked). The check
runs on your machine only (`npm install --prefix tools/parity`, then
`Rscript tools/build-site-data.R` and `node tools/parity/parity.mjs`); CI does
not run it. See `tools/parity/README.md`.

CI does check that `site/data/engine.json` and `site/data/graph.json` match
the workflow files: it rebuilds them with
`Rscript tools/build-site-data.R --no-prebuilt` and fails on any difference.

The Demo page's DuckDB never reads a file or a URL: before any workflow SQL it
turns off extension auto-install and auto-load and DuckDB's external access,
then locks the settings. See `hosts.md` for every outside host the project
uses.

## License

Apache License 2.0 (`Apache License (== 2.0)` in `DESCRIPTION`). See
`LICENSE.md`, and `NOTICE` for what follows gsm.datasim, where the kept column
list comes from, and the vendored files the site serves.
sim.data is not affiliated with or endorsed by anyone.
