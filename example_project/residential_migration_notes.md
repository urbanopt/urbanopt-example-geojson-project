# Residential workflow migration notes

Running notes for the migration to OpenStudio 3.11 and option-based BuildResidentialHPXML.
They go with the migration plan document ("URBANopt residential workflow migration to OpenStudio 3.11 and
option-based BuildResidentialHPXML"). Entries are added during each phase and committed with that phase's work.
Copy them into the plan document as needed. Remove this file before porting to the CLI.

## Findings

Facts discovered during the work that a later phase needs.

| Phase found | Finding | Affects |
|---|---|---|
| 1 | We pinned ResStock PR 1530 at its current head, 69044d3 (2026-12-07, merge from develop), not the 26c992d (2026-07-14) named in the plan. `resources/hpxml-measures`, `resources/options_lookup.tsv` and `project_national/housing_characteristics` are identical at both commits, so the plan's option and label-map analysis still holds. Among the files URBANopt uses, only 6 differ (38 lines): constant-emissions support in `ResStockArguments` and `ResStockArgumentsPostHPXML` (one new argument each) and a one-line change in `resources/buildstock.rb`. | Phase 2 (`ResStockArgumentsPostHPXML`) |
| 1 | The new ResStock tree adds a top-level `.claude/` folder. It was added to the `update_resources` removal list. | Rakefile |
| 1 | On Windows, `FileUtils.rm_rf` in `update_resources` silently skipped three `postprocessing/.../income_maps/*.parquet` files with paths of about 270 characters. They were deleted by hand. The task now warns when a listed folder survives. | Rakefile; anyone running `update_resources` on Windows |
| 1 | Argument counts under OpenStudio 3.11: `BuildResidentialHPXML` 126 (matches the plan), `BuildResidentialModel` 135, `ResStockArguments` 244, `ResStockArgumentsPostHPXML` 245, `BuildResidentialScheduleFile` 8, `HPXMLtoOpenStudio` 10. | Phase 2 |
| 2 | `geometry_building_num_units` is no longer a `BuildResidentialHPXML` argument. It is now an argument of `BuildResidentialModel` itself, as is `simulation_control_run_period_calendar_year`. `BuildResidentialModel` now has 137 arguments. | Phase 3 (Baseline.rb sets both) |
| 2 | OpenStudio-HPXML 1.11 rejects `WholeSFAorMFBuildingSimulation=true` for single-family detached homes. `BuildResidentialModel` used to set it for every building; it now sets it only for SFA and multifamily. | — |
| 2 | `apply_defaults=true` breaks multi-unit files. The default timestep option (`60`) leaves the timestep empty, `apply_defaults` writes 60 into the header after the first unit, and the second unit then fails with "'Simulation Control: Timestep' cannot vary across dwelling units". `BuildResidentialModel` now leaves `apply_defaults` off, as ResStock does. As a result, `feature.xml` no longer contains defaulted values. `HPXMLtoOpenStudio` still applies them and writes them to `in.xml` in the run folder. | Before/after comparison: compare the reference `feature.xml` (which has defaults) with the new run's `in.xml` |
| 2 | `ResStockArgumentsPostHPXML` sets `SoftwareProgramUsed` to `ResStock`, so `BuildResidentialModel` writes its URBANopt header items again after that measure. | — |
| 2 | With the new default duct option (`15% Leakage, Uninsulated`), stacked multifamily units fail in `HPXMLtoOpenStudio` with "Duct leakage to outside is too high". Their ducts are entirely in conditioned space, where the limit is 12.5%. The old default of 10% only gives a warning. | Phase 3 (the mapper must set ducts, as the plan already says) |

## Fix-later additions

New rows for the plan's fix-later list.

| Item | Where | Why it can wait | Status |
|---|---|---|---|
| Report the `apply_defaults` / multi-unit timestep conflict to OpenStudio-HPXML. Decide whether `feature.xml` should contain defaulted values again once it is fixed. | Upstream; `BuildResidentialModel` | `HPXMLtoOpenStudio` applies the defaults anyway, and `in.xml` has them | Not started |
| Restore `oga` for `bundle exec`, so `rake residential:measure_tests` can load the residential tests again. Commit `3891686a` (2024-01) added `gem 'oga'` to the root Gemfile for that rake task, and `a1b20c6b` (2025-10-07, "more dependency updates") commented it out. Since then the tests fail to load under bundle, with both the old and the new vendored ResStock. Ask the author of `a1b20c6b` why it was removed before restoring it. | Root `Gemfile`, `Gemfile.lock`; CI | Predates the migration. Meanwhile the tests run through the OpenStudio CLI: `C:/openstudio-3.11.0/bin/openstudio.exe <test file>` | Not started |
| Get the real URBANopt version for `SoftwareProgramVersion`. It reads the CLI's `lib/uo_cli/version.rb`, which isn't in the example project, so it falls back to a hard-coded `'0.11.0'`. Before Phase 2 a typo meant the version file was never read, even in the CLI. | `BuildResidentialModel` (`get_urbanopt_version`) | Only informational in the HPXML header | Not started |

## Plan corrections

Places where the repository does not match the plan document.

| Plan section | Plan says | Repository shows |
|---|---|---|
| Summary; Phase 1 | PR 1530 "brings OpenStudio-HPXML v1.11.0". Phase 1 is done when `version.rb` reports OpenStudio-HPXML 1.11.0. | The vendored v3.4.0-331b7ab already reported OpenStudio-HPXML 1.11.0 (with OpenStudio 3.10.0 and HPXML 4.2). Only OpenStudio 3.11.0 and HPXML 5.0 show that the new version is in. |
| Phase 1; fix-later list | Pin ResStock at commit 26c992d. | PR 1530's head has moved to 69044d3, which we pinned instead. |
| Phase 1 | Move CI to `nrel/openstudio:3.11.x`. | Pinned to `nrel/openstudio:3.11.0` (confirmed on Docker Hub). |
| MVP done criteria; test matrix | `rake residential:measure_tests` passes. | That rake task can't load the residential tests while `oga` is missing from the Gemfile (see the fix-later list). Until that's fixed, the MVP criterion is that the measure tests pass when run through the OpenStudio 3.11 CLI. |
| Phase 2 | Done when the existing measure tests pass after updating them for the new names. | The existing tests build their arguments through the mappers (Phases 3–5) or the feature 17 fixture (Phase 6), so Phase 2 can't make them pass. Phase 2 added tests that set the new arguments directly. The existing tests are skipped with `skip 'Phase N: ...'` and come back in their phase. |
