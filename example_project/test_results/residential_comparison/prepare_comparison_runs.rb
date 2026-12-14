# frozen_string_literal: true

# Prepares the B and C runs for compare_residential_results.rb (see README.md). All files it writes
# are temporary; delete them after the comparison.
#
# B: each Phase 0 reference feature.xml, converted to HPXML 5.0, run through hpxml_directory.
# C: the migrated workflow.
#
# Writes, under example_project, for each GeoJSON and scenario (<s> is '' for baseline, '_he' for high efficiency):
#   xml_building/cmpB_<geojson><s>_<id>/feature.xml
#   cmp_b_<geojson><s>.json            copy of the GeoJSON whose features 14-18 use hpxml_directory
#   cmp_b_<geojson><s>.csv, cmp_c_<geojson><s>.csv   scenario CSVs with features 14-18
# B always uses the Baseline mapper: A's high-efficiency feature.xml already holds the upgrades.
#
# usage: openstudio prepare_comparison_runs.rb

require 'fileutils'
require 'json'

EXAMPLE_DIR = File.expand_path('../..', File.dirname(File.expand_path(__FILE__)))
GEOJSONS = { 'combined' => 'example_project_combined.json', 'alternate' => 'example_project_combined_alternate.json' }.freeze
FEATURES = ['14', '15', '16', '17', '18'].freeze
# scenario => [run-name suffix, mapper class for run C]
SCENARIOS = { 'baseline' => ['', 'BaselineMapper'], 'high_efficiency' => ['_he', 'HighEfficiencyMapper'] }.freeze
DROP = ['template', 'characterize_residential_buildings_from_buildstock_csv', 'resstock_buildstock_csv_path',
        'uo_buildstock_mapping_csv_path', 'hpxml_directory'].freeze
CONDITIONED = ['conditioned space', 'basement - conditioned', 'crawlspace - conditioned', 'attic - conditioned'].freeze
MAX_LEAKAGE_CONDITIONED = 0.125 # OpenStudio-HPXML 1.11 rejects more leakage to outside when every duct is in conditioned space

# HPXML 4.2 (2023/09) -> 5.0 (2025/12): only the changes the reference files need.
# Returns the converted text, its number of dwelling units and notes on what was changed.
def convert(xml)
  notes = []
  xml = xml.gsub('http://hpxmlonline.com/2023/09', 'http://hpxmlonline.com/2025/12')
  xml = xml.gsub(/schemaVersion=(['"])4\.2\1/, 'schemaVersion=\15.0\1')
  xml = xml.gsub('<Type>none</Type>', '<Type>not present</Type>') # interior finish, exterior shading
  xml = xml.gsub('<Siding>none</Siding>', '<Siding>not present</Siding>')
  if xml =~ /<ResidentialFacilityType>(single-family detached|manufactured home)</ # 5.0 requires false here
    xml = xml.gsub('<WholeSFAorMFBuildingSimulation>true</WholeSFAorMFBuildingSimulation>',
                   '<WholeSFAorMFBuildingSimulation>false</WholeSFAorMFBuildingSimulation>')
  end
  leakage = %r{(<Units>Percent</Units>\s*<Value>)([\d.]+)(</Value>\s*<TotalOrToOutside>to outside<)}
  xml.scan(%r{<AirDistribution>.*?</AirDistribution>}m).each do |dist|
    locations = dist.scan(%r{<DuctLocation>(.*?)</DuctLocation>}).flatten.uniq
    values = dist.scan(leakage).map { |m| m[1].to_f }
    next if locations.empty? || !(locations - CONDITIONED).empty? || values.sum <= MAX_LEAKAGE_CONDITIONED

    capped = MAX_LEAKAGE_CONDITIONED / values.size
    xml = xml.sub(dist, dist.gsub(leakage) { "#{Regexp.last_match(1)}#{capped}#{Regexp.last_match(3)}" })
    notes << "duct leakage to outside #{values.join(' + ')} capped at #{values.map { capped }.join(' + ')}"
  end
  units = xml.scan(%r{<Building>.*?</Building>}m).sum { |b| b[%r{<NumberofUnits>(\d+)</NumberofUnits>}, 1]&.to_i || 1 }
  [xml, units, notes]
end

feature_names = File.readlines(File.join(EXAMPLE_DIR, 'baseline_scenario.csv'), chomp: true)
                    .map { |l| l.split(',') }.select { |r| FEATURES.include?(r[0]) }.to_h { |r| [r[0], r[1]] }

GEOJSONS.each do |geo, geojson|
  SCENARIOS.each do |scenario, (suffix, c_mapper)|
    data = JSON.parse(File.read(File.join(EXAMPLE_DIR, geojson)))
    data['features'].each do |feature|
      props = feature['properties']
      id = props['id']
      next unless FEATURES.include?(id)

      reference = File.join(EXAMPLE_DIR, 'test_results', 'residential_reference', geo, scenario, id, 'feature.xml')
      xml, units, notes = convert(File.binread(reference).force_encoding('UTF-8'))
      folder = "cmpB_#{geo}#{suffix}_#{id}"
      FileUtils.mkdir_p(File.join(EXAMPLE_DIR, 'xml_building', folder))
      File.binwrite(File.join(EXAMPLE_DIR, 'xml_building', folder, 'feature.xml'), xml)
      DROP.each { |k| props.delete(k) }
      props['hpxml_directory'] = folder
      props['number_of_residential_units'] = units
      puts "#{geo} #{scenario} #{id}: #{units} unit(s)#{notes.empty? ? '' : "; #{notes.join('; ')}"}"
    end
    File.write(File.join(EXAMPLE_DIR, "cmp_b_#{geo}#{suffix}.json"), JSON.pretty_generate(data))
    { 'b' => 'BaselineMapper', 'c' => c_mapper }.each do |run, mapper|
      rows = ['Feature Id,Feature Name,Mapper Class'] + FEATURES.map { |id| "#{id},#{feature_names[id]},URBANopt::Scenario::#{mapper}" }
      File.binwrite(File.join(EXAMPLE_DIR, "cmp_#{run}_#{geo}#{suffix}.csv"), rows.join("\r\n") + "\r\n")
    end
  end
end
