# Residential reference results (Phase 0)

Reference ("run A") results for the residential workflow migration to OpenStudio 3.11 and
option-based BuildResidentialHPXML. They were captured before any migration code changed.
They are the "before" side of the before/after comparison.

## Software

| Item | Version |
|---|---|
| Repository commit | `6aaf4cad` (develop) |
| OpenStudio (Ruby bindings) | 3.10.0+86d7e215a1 |
| EnergyPlus | 25.1.0-1c11a3d85f |
| Vendored ResStock | v3.4.0-331b7ab (OpenStudio-HPXML 1.11.0 pre-HPXML 5.0, HPXML schema 4.2) |
| urbanopt-core / -geojson / -scenario / -reporting | 1.1.0 |
| openstudio-extension | 0.9.7 |
| Ruby | 3.2.2 (x64-mingw-ucrt) |
| Captured | 2026-12-07 |

## How the runs were made

The scenario CSVs were cut down to the five residential features (14–18).
Then each pass ran `clear_*`, `run_*` and `post_process_*` through `bundle exec rake`:

| Folder | GeoJSON | Rake task |
|---|---|---|
| `combined/baseline` | `example_project_combined.json` | `run_baseline` |
| `combined/high_efficiency` | `example_project_combined.json` | `run_high_efficiency` |
| `alternate/baseline` | `example_project_combined_alternate.json` | `run_baseline` |
| `alternate/high_efficiency` | `example_project_combined_alternate.json` | `run_high_efficiency` |

What each pair covers:

- **combined**: 14 and 16 use the IECC template (Sep 2020, natural gas). 15 and 18 use ResStock samples.
  17 uses a user-supplied HPXML directory.
- **alternate**: all five use the IECC template (Apr 2022) with electric resistance heating and no cooling.
  The heating fuels are 14 natural gas, 15 propane, 16 electricity, 17 fuel oil and 18 wood.

## Files per feature (`<geojson>/<scenario>/<feature id>/`)

| File | Contents |
|---|---|
| `status.txt` | `success` or `failed` |
| `feature.xml` | HPXML input built by BuildResidentialModel |
| `default_feature_reports.json` | Annual energy by fuel and end use |
| `results_annual.csv` | OpenStudio-HPXML annual results, including HVAC capacities and design loads |
| `eplusout_err_summary.json` | EnergyPlus warning and severe counts, and counts by message type |

## Observations at capture

- All 20 feature runs succeeded, with 0 severe errors.
- Warning counts are about 210–225 per feature. Two are higher: combined 15 (824) and combined 18 (1,624).
- As expected, high efficiency doesn't change the ResStock-path features (combined 15 and 18) or the
  HPXML-directory feature (combined 17). On the ResStock path, the sampled buildstock row replaces the
  `BuildResidentialModel` arguments that `HighEfficiencyMapper` sets. Their `feature.xml` matches baseline
  except for `CreatedDateAndTime`.

Hourly results (`default_feature_reports.csv`) are not kept, to keep the reference set small.
To compare peaks or monthly totals, rerun the passes above at the commit listed under Software.
