# Vendored files

Everything the site loads at runtime is in this folder or elsewhere under `site/`. Nothing is fetched from another host.
Files are copied at exact versions. Do not edit them by hand.

## DuckDB-Wasm 1.32.0 (in `duckdb-wasm/`)

- Name: DuckDB-Wasm, npm package `@duckdb/duckdb-wasm`, exact version 1.32.0 (a stable release).
- Source: the npm registry. The source repository is named in `hosts.md` at the root of the sim.data repository.
- Engine inside: DuckDB v1.4.3 (`SELECT version()` in the browser).
- License: MIT (copyright DuckDB Foundation), in `duckdb-wasm/LICENSE`.
- Files copied unchanged from the package's `dist/` folder:
  - `duckdb-eh.wasm`, `duckdb-mvp.wasm`: the engine (WebAssembly, exception-handling build and baseline build).
  - `duckdb-browser-eh.worker.js`, `duckdb-browser-mvp.worker.js`: the worker scripts for those two builds.
- `duckdb-browser.bundle.mjs` is built, not copied. The package's `duckdb-browser.mjs` imports `apache-arrow` by bare name, which a browser cannot resolve under our content security policy (no inline import map). `tools/bundle-duckdb-wasm.sh` bundles that file with `apache-arrow` 17.0.0 and its dependencies `flatbuffers` 24.12.23 and `tslib` 2.9.1 inlined, using esbuild 0.28.2 (minified, license comments left out). The script installs all five at these exact versions.
- apache-arrow 17.0.0 (inlined in the bundle): Apache-2.0, in `duckdb-wasm/LICENSE-apache-arrow.txt` and `duckdb-wasm/NOTICE-apache-arrow.txt`.
- flatbuffers 24.12.23 (inlined in the bundle, The FlatBuffers project): Apache-2.0, in `duckdb-wasm/LICENSE-flatbuffers.txt` (the package's `LICENSE`; it has no NOTICE file).
- tslib 2.9.1 (inlined in the bundle, copyright Microsoft Corporation): 0BSD, in `duckdb-wasm/LICENSE-tslib.txt` (the package's `LICENSE.txt`).
- The `.map` comments at the end of some files point to source maps that are not shipped. That is harmless.
- DuckDB extensions are not used. Before any workflow SQL, the Demo page turns off extension auto-install and auto-load and DuckDB's external access (`SET enable_external_access = false`, so DuckDB reads no file or URL), then locks the configuration.

| File | Bytes | sha256 |
|---|---|---|
| duckdb-wasm/duckdb-eh.wasm | 34242586 | 4c221bfa59c11f24dbd750e70c90b9252eca6eec5633936e6a2ec766e55fd879 |
| duckdb-wasm/duckdb-mvp.wasm | 39362651 | 45d72a81fba8e57693d890da837c7041310e385e75619a8559839b15388dfe97 |
| duckdb-wasm/duckdb-browser-eh.worker.js | 772759 | f8ab72b6b90b3ad83077d47426d4a99d5d9a4c7e07cba1a2be37d655adc7c1ab |
| duckdb-wasm/duckdb-browser-mvp.worker.js | 844644 | b0387027f174e2b60c2d5cfa31cecca9b89d8a9762346b6449a784cd1c4dde3c |
| duckdb-wasm/duckdb-browser.bundle.mjs | 227413 | 69c7e67b41c57e9092ccf9eb609d94c12f917a41949863a56edeaabfeb4b6c62 |
| duckdb-wasm/LICENSE | 1072 | 7e17fd31249fa875cb3b1c5e05c6c3e99b75509f6a2804ca176c217834de1dcb |
| duckdb-wasm/LICENSE-apache-arrow.txt | 110423 | 229dbe29e4e1344e95172f6f3a4277ec0da5c7850cb03897c47f3a24b7afce08 |
| duckdb-wasm/NOTICE-apache-arrow.txt | 3032 | b62ea242642d3a18f1e29b0c1fe082415a6943fe158ee22b48cff3762f354009 |
| duckdb-wasm/LICENSE-flatbuffers.txt | 11358 | cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30 |
| duckdb-wasm/LICENSE-tslib.txt | 655 | 210b19e543130388c68654b7497e967119ce17145f66ab7d85688fbd70f08751 |

Both wasm files are under GitHub's 100 MB per-file limit. A visitor's browser loads only one of them (the `eh` build when supported).

## Study Builder table viewer 0.9.0 (in `study-builder/`)

- Name: Study Builder, file `dist/study.viewer.js` (global `StudyViewer`).
- Source: the Study Builder repository named in `hosts.md` at the root of the sim.data repository, release v0.9.0, commit b86d6c45deaf547a9897c6f83e55cdf7686ac43e, file copied unchanged.
- License: Apache-2.0, text in `study-builder/LICENSE`.
- The file adds its own stylesheet to the page as a `<style>` element. The Demo page's content security policy allows exactly that stylesheet by its sha256 hash (`sha256-EOZGLqmvCtk44zwQO66XdSuLrr2xi05Y16sPPrQVRO4=`), not `unsafe-inline`. If the file is updated, the hash must be recomputed (the browser console names the new one).

| File | Bytes | sha256 |
|---|---|---|
| study-builder/study.viewer.js | 38243 | ab70c7c485b1cd422fba0150dda076a18a2bfea894a3409200400c1421d33e97 |
| study-builder/LICENSE | 11357 | c71d239df91726fc519c6eb72d318ec65820627232b2f796219e87dcf35d0ab4 |
