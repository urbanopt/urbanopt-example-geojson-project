# How to adapt to a new ResStock version

1. Update `ref` for ResStock in the Rakefile (`residential:update_resources`): a branch, tag or full commit SHA
    - Prefer a commit SHA or tag, so the source holds still
1. Update residential resources with the Rake task
1. Choose a new ResStock building for the mapping file
    - Only feature 15 in [example_project_combined.json](https://github.com/urbanopt/urbanopt-example-geojson-project/blob/develop/example_project/example_project_combined.json) uses `uo_buildstock_mapping_csv_path`, and `test_residential_samples3` in [the residential measure test](https://github.com/urbanopt/urbanopt-example-geojson-project/blob/develop/example_project/measures/BuildResidentialModel/tests/test_build_residential_model.rb) reads the same row
    - Filter the [test buildstock.csv](https://github.com/urbanopt/urbanopt-example-geojson-project/blob/develop/example_project/resources/residential-measures/test/base_results/baseline/annual/buildstock.csv) on feature 15's characteristics, as `find_resstock_building_id` in [the samples mapper](https://github.com/urbanopt/urbanopt-example-geojson-project/blob/develop/example_project/mappers/residential/samples/util.rb) does (building type, stories above ground, floor area, bedrooms, foundation, attic, vintage)
    - If no building matches, relax the criterion that changes the building least (for example the next vintage bin) and say which one in the commit message
    - If several match, pick one at random
1. Update [this mapping file](https://github.com/urbanopt/urbanopt-example-geojson-project/blob/develop/example_project/resources/uo_buildstock_mapping.csv)
    - Replace the header with `Feature ID,` followed by the header of the new buildstock.csv
    - Replace the data row with `15,` followed by the chosen building's row, copied as is
1. Copy the new mapping file and remove the Feature ID column
    - Place the one without the Feature ID column in the example_project/measures/BuildResidentialModel/tests/samples folder
1. Test the residential measure with the Rake task
1. Run the rspec tests
