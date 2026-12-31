# Project tooling

Development and maintenance tools live under `tools/<tool-name>/`. Executable scripts stay under `tools/<tool-name>/script/`, and tool-specific support files stay inside each tool directory. Do not add new project tooling directly to the repository root or top-level `scripts/`.

| Tool | Purpose | Shortest command | Details / tests |
| --- | --- | --- | --- |
| `remote-context` | Fetch remote branches, summarize diff from `main`, list recent unmerged branches | `python tools/remote-context/script/sync_remote_context.py` | `--active-days` / `--max-branches`, `tests/test_remote_context.py` |
| `affected-tests` | Map changed files to candidate tests and signal broader fallback | `python tools/affected-tests/script/affected_tests.py --base origin/main...HEAD` | `tests/test_context_tools.py` |
| `import-map` | Emit compact JSON index of Python files and imports | `python tools/import-map/script/python_import_map.py` | `tests/test_context_tools.py` |
| `task-workflow` | Pick one open Issue (`p0 -> p1(gdscript first) -> p2 -> p3 -> p4`) | `tools\task-workflow\script\start_task.bat` | [Issue priority policy](../docs/ワークフロー/Issue優先度方針.md), [migration units](../docs/ワークフロー/GDScript移行実装単位.md), `tests/test_task_priority.py` |
| `code-docs` | Generate/check AST `REPO_MAP.md` and Mermaid class diagrams without importing game code | `python tools/code-docs/script/generate_repo_map.py --check` | `python tools/code-docs/script/generate_class_diagram.py --source src/kadoka_quest/application --output docs/generated/application_class_diagram.mmd --check`, `tests/test_repo_map.py` |
| `comment-check` | Static declaration-comment coverage and signature guard (Python/GDScript/bat/CI) | `python tools/comment-check/script/check_comments.py` | [COMMENT_RULES](../docs/開発者向け/COMMENT_RULES.md), `tests/test_comment_contract.py` |
| `format` | Format/check added Python (`ruff==0.15.22`) and GDScript (`gdtoolkit==4.5.0`, `--line-length=127`) files on branch | `python tools/format/script/format_changed.py` | `--check`, `tools/format/requirements.txt`, `tests/test_format_changed.py` |
| `python-trust` | Verify pinned pip, certifi and CA bundles for Windows distribution CI and Linux Python quality CI | `python -I tools/python-trust/script/check_toolchain.py` | [CI trust toolchain](python-trust/README.md) |
| `project-integrity` | Static check of required paths, pygame/file-I/O-free `core/`, and inheritance depth | `python tools/project-integrity/script/check_project_rules.py` | [CODING_RULES](../docs/開発者向け/CODING_RULES.md), `tests/test_project_integrity.py` |
| `upd-commander` | Architecture/responsibility check from upstream `tomiya7688/upd-commander-base-design` | `python tools/upd-commander/script/check.py` | `--advisory` (non-blocking), `tools/upd-commander/requirements.txt`, [CODING_RULES](../docs/開発者向け/CODING_RULES.md#upd-commander-checker) |
| `performance-check` | Dev/CI-only Python/UI/GDScript microbenchmarks (never imported by Player) | `python tools/performance-check/script/check_runtime_performance.py` | [performance-check README](performance-check/README.md) |
| `e2e-catalog` | Static check of `docs/testing/E2E_EXPECTATIONS.md` and source E2E references | `python tools/e2e-catalog/script/check_e2e_catalog.py` | `--missing`, `tests/test_e2e_catalog.py` |
| `local-ci` | Run `.github/workflows/python-app.yml` jobs locally (`KADOKA_GODOT_EXECUTABLE` 4.7.2 required) | `python tools/local-ci/script/run_local_ci.py` | [Prepare the pinned Python tools](python-trust/README.md), `--list`, `--skip <job>` |
| `check_docs.py` / `check_links.py` | Check `docs/` relative links, index reachability, and explicit Markdown links | `python tools/check_docs.py docs` | `python tools/check_links.py AGENTS.md docs/README.md` |
| `character-sprites` | Build bundled <=64px monster PNGs from external five-view source sheets | `python tools/character-sprites/script/build_character_sprites.py` | `--maru-portrait`, `--kadoka-portrait` |
| `object-art` | Deterministic rebuild of map object PNGs under `assets/appearance/objects/` | `python tools/object-art/script/make_objects.py` | — |
| `sample-data` | Generate/diff bundled sample JSON under `data/` without overwriting existing files | `python tools/sample-data/script/generate_sample_data.py --check` | [sample-data README](sample-data/script/README.md) |
| `build` | Build and smoke-test PyInstaller Player/Developer distributions | `python tools/build/build.py --targets all` | `python tools/build/test_distribution.py` |

## Upstream and local policy notes

- `code-docs` and `task-workflow` patterns were adapted from `tomiya7688/AI_game_player`.
- `affected-tests` and `import-map` were adapted from MIT-licensed `tomiya7688/ai-context-reducer` principles and kept local to this repository.
- `upd-commander` is fetched from MIT-licensed `tomiya7688/upd-commander-base-design` (`pip install --no-cache-dir --upgrade --force-reinstall -r tools/upd-commander/requirements.txt`); report checker issues upstream rather than forking inside Kadoka Quest.
- Project-specific OCR, screen capture, Windows input, and GUI automation are intentionally not imported.
