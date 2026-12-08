# Residential before/after comparison (Phase 6)

Compares the residential baseline results before and after the migration to OpenStudio 3.11 and
option-based BuildResidentialHPXML. Every row is within tolerance (Pass) or matches an entry in
`expected_changes.yml` (Explained).

| File | Contents |
|---|---|
| `report.md` | Summary per feature, every row that doesn't pass, and a count of changed HPXML inputs |
| `report.csv` | Every row: GeoJSON, feature, comparison, metric, before, after, change, status, register entry |
| `inputs_diff.csv` | Every HPXML input field that differs between A and C, per dwelling unit |
| `expected_changes.yml` | The register of expected differences, with the reason for each |
| `prepare_comparison_runs.rb` | Writes the temporary inputs for runs B and C |
| `compare_residential_results.rb` | Writes the three reports |

## Runs

| Run | What it is | Where |
|---|---|---|
| A | Phase 0 reference: the old workflow on OpenStudio 3.10 | `../residential_reference` |
| B | A's `feature.xml`, converted to HPXML 5.0 and run through `hpxml_directory` on OpenStudio 3.11 | `run/cmp_b_<geojson>` |
| C | The migrated workflow on OpenStudio 3.11 | `run/cmp_c_<geojson>` |

A → B isolates the simulation engine: the same inputs on the new OpenStudio-HPXML.
B → C isolates the workflow: the mappers and BuildResidentialModel on the new BuildResidentialHPXML.

Both GeoJSONs (`example_project_combined.json` and `example_project_combined_alternate.json`) are
compared, baseline scenario only, features 14–18.

## Tolerances

Taken from the migration plan:

- total site energy ±5%;
- each fuel ±10%;
- each end use ±15% (end uses under 1% of total site energy in both runs aren't checked);
- HVAC heating, cooling and heat pump backup capacity ±10%;
- sanity checks: the same number of dwelling units, each unit's conditioned floor area within ±1%,
  and no new EnergyPlus severe errors.

A row outside tolerance is Explained when an entry in `expected_changes.yml` matches its GeoJSON,
feature, comparison and metric. Otherwise it fails, and the script exits with status 1. A non-zero
value that becomes zero always counts as outside tolerance. A value that goes from zero to non-zero,
such as a new end use, is a Warning unless the register explains it.

## HPXML inputs

`inputs_diff.csv` compares A's `feature.xml` with C's `in.xml`. Both have OpenStudio-HPXML's defaults
applied: the old workflow wrote them into `feature.xml`, and the new one leaves them to
`HPXMLtoOpenStudio`, which writes `in.xml`. Each dwelling unit is flattened into element paths with
their values, ignoring element order, IDs, references, file paths and sizing outputs. Numbers within
0.5% count as equal. The diff is informational: the energy rows carry the pass/fail. Combined 15 and
18 are different houses, so most of their fields differ.

## Converting A's HPXML for B

`prepare_comparison_runs.rb` changes only what HPXML 5.0 and OpenStudio-HPXML 1.11 require:

- the namespace (`2023/09` to `2025/12`) and `schemaVersion` (4.2 to 5.0);
- `none` to `not present` for interior finish, exterior shading and siding types;
- `WholeSFAorMFBuildingSimulation` set to `false` for single-family detached houses, which 5.0
  requires;
- duct leakage to outside capped at 12.5% in total when every duct is in conditioned space, which
  OpenStudio-HPXML 1.11 now rejects as too high. Only combined 16 is affected: 10% + 10% becomes
  6.25% + 6.25%.

In the GeoJSON copy, features 14–18 drop `template` and the ResStock properties, because the mapper
applies those even when `hpxml_directory` is set, and get `number_of_residential_units` from the
HPXML file.

## Reproducing

From the repository root, with OpenStudio 3.11:

```bash
openstudio example_project/test_results/residential_comparison/prepare_comparison_runs.rb
bundle exec rake "run_baseline[cmp_b_combined.json,cmp_b_combined.csv]"
bundle exec rake "run_baseline[cmp_b_alternate.json,cmp_b_alternate.csv]"
bundle exec rake "run_baseline[example_project_combined.json,cmp_c_combined.csv]"
bundle exec rake "run_baseline[example_project_combined_alternate.json,cmp_c_alternate.csv]"
openstudio example_project/test_results/residential_comparison/compare_residential_results.rb
```

`run_baseline` skips features that already have `finished.job`, so delete a scenario's run folder
before running it again.

Afterwards, delete the temporary files: `example_project/cmp_*.json`, `example_project/cmp_*.csv`,
`example_project/xml_building/cmpB_*` and `example_project/run/cmp_*`.

## Limitations

- Baseline only. The high-efficiency scenario is compared in Phase 7.
- Annual results only. Phase 0 didn't keep hourly results, so peaks and monthly totals aren't compared.
- `default_feature_reports.json` doesn't break fuel oil down by end use, so fuel-oil heating is
  checked only through the fuel-oil total.
- Combined 15 and 18 take their houses from ResStock's buildstock, which PR 1530 replaced, so B and C
  are different houses. Only sanity checks apply to them (the runs succeed with 0 severe errors).
- Where `expected_changes.yml` cites swap runs, C's defaulted `in.xml` was re-run with
  OpenStudio-HPXML's `workflow/run_simulation.rb`, with the named inputs set back to B's values.
  Those runs aren't part of this folder.
