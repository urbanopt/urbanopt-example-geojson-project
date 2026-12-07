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
| 1 | `oga` can't be loaded under `bundle exec ruby` with either the OpenStudio 3.10 or the 3.11 bindings, because it is commented out of the Gemfile. The measures load fine through the OpenStudio CLI, which embeds it. `rake residential:measure_tests` runs under bundle, so it may not run locally. Check this in Phase 2, since the MVP needs these tests to pass. | MVP done criteria; Gemfile |

## Fix-later additions

New rows for the plan's fix-later list.

| Item | Where | Why it can wait | Status |
|---|---|---|---|

## Plan corrections

Places where the repository does not match the plan document.

| Plan section | Plan says | Repository shows |
|---|---|---|
| Summary; Phase 1 | PR 1530 "brings OpenStudio-HPXML v1.11.0". Phase 1 is done when `version.rb` reports OpenStudio-HPXML 1.11.0. | The vendored v3.4.0-331b7ab already reported OpenStudio-HPXML 1.11.0 (with OpenStudio 3.10.0 and HPXML 4.2). Only OpenStudio 3.11.0 and HPXML 5.0 show that the new version is in. |
| Phase 1; fix-later list | Pin ResStock at commit 26c992d. | PR 1530's head has moved to 69044d3, which we pinned instead. |
| Phase 1 | Move CI to `nrel/openstudio:3.11.x`. | Pinned to `nrel/openstudio:3.11.0` (confirmed on Docker Hub). |
