# frozen_string_literal: true

# Compares residential baseline and high-efficiency results before and after the migration to OpenStudio 3.11 and
# option-based BuildResidentialHPXML. Writes, next to this script:
#   report.md        summary, and every row that isn't Pass
#   report.csv       every row
#   inputs_diff.csv  every HPXML input field that differs between A and C (informational)
#
# Three runs per feature (see README.md):
#   A  the Phase 0 reference (test_results/residential_reference), OpenStudio 3.10
#   B  A's feature.xml converted to HPXML 5.0 and run through hpxml_directory on OpenStudio 3.11
#   C  the migrated workflow on OpenStudio 3.11
# A -> B isolates the simulation engine; B -> C isolates the workflow change.
# It also checks high efficiency against baseline in C: a feature A's high-efficiency scenario
# upgraded must use less energy, and one A left unchanged must stay unchanged.
#
# usage: openstudio compare_residential_results.rb [RUN_DIR]
#   RUN_DIR defaults to example_project/run; it must hold cmp_b_<geojson>, cmp_c_<geojson>,
#   cmp_b_<geojson>_he and cmp_c_<geojson>_he.
# Exits with status 1 if any row fails.

require 'csv'
require 'json'
require 'rexml/document'
require 'yaml'

HERE = File.dirname(File.expand_path(__FILE__))
EXAMPLE_DIR = File.expand_path('../..', HERE)
RUN_DIR = ARGV[0] || File.join(EXAMPLE_DIR, 'run')
REFERENCE_DIR = File.join(EXAMPLE_DIR, 'test_results', 'residential_reference')
GEOJSONS = ['combined', 'alternate'].freeze
FEATURES = ['14', '15', '16', '17', '18'].freeze
SCENARIOS = { 'baseline' => '', 'high_efficiency' => '_he' }.freeze # scenario => run folder suffix
FUELS = ['electricity', 'natural_gas', 'propane', 'fuel_oil', 'other_fuels'].freeze
CAPACITIES = ['HVAC Capacity: Heating (Btu/h)', 'HVAC Capacity: Cooling (Btu/h)', 'HVAC Capacity: Heat Pump Backup (Btu/h)'].freeze

# Plan tolerances (fraction of the "before" value); units must match exactly
TOLERANCE = { total: 0.05, fuel: 0.10, end_use: 0.15, capacity: 0.10, floor_area: 0.01, units: 0.0 }.freeze
END_USE_MIN_SHARE = 0.01 # end uses below 1% of total site energy (both runs) aren't checked
UNCHANGED = 0.001 # high efficiency within 0.1% of baseline counts as unchanged

# HPXML input diff: elements that are identifiers, references, file paths, timestamps or sizing outputs
IGNORE_TAGS = ['SystemIdentifier', 'AttachedToSpace', 'AttachedToZone', 'AttachedToWall', 'AttachedToFloor', 'AttachedToRoof',
               'AttachedToFrameFloor', 'AttachedToSlab', 'AttachedToFoundationWall', 'AttachedToRimJoist',
               'AttachedToHVACDistributionSystem', 'DistributionSystem', 'RelatedHVACSystem', 'ConnectedTo',
               'AttachedToCoolingSystem', 'AttachedToHeatingSystem', 'AttachedToWaterHeatingSystem', 'SchedulesFilePath',
               'EPWFilePath', 'CreatedDateAndTime', 'Transaction', 'XMLType', 'XMLGeneratedBy', 'BuildingID', 'ProjectStatus',
               'EventType', 'Address', 'DesignLoads'].freeze
INPUT_NUMBER_TOLERANCE = 0.005 # numbers within 0.5% count as equal (rounding differences such as 38.462 and 38.46)

def run_dir(run, geo, feature, scenario)
  return File.join(REFERENCE_DIR, geo, scenario, feature) if run == 'A'

  File.join(RUN_DIR, "cmp_#{run.downcase}_#{geo}#{SCENARIOS[scenario]}", feature)
end

def reports_path(run, geo, feature, scenario)
  return File.join(run_dir(run, geo, feature, scenario), 'default_feature_reports.json') if run == 'A'

  File.join(run_dir(run, geo, feature, scenario), '025_default_feature_reports', 'default_feature_reports.json')
end

# A's feature.xml was written with OpenStudio-HPXML defaults applied; B and C write theirs to in.xml
def hpxml_path(run, geo, feature, scenario)
  File.join(run_dir(run, geo, feature, scenario), run == 'A' ? 'feature.xml' : 'in.xml')
end

def severe_count(run, geo, feature, scenario)
  return JSON.parse(File.read(File.join(run_dir(run, geo, feature, scenario), 'eplusout_err_summary.json')))['severe'] if run == 'A'

  err = File.join(run_dir(run, geo, feature, scenario), 'eplusout.err')
  return nil unless File.exist?(err)

  File.readlines(err).count { |l| l.include?('** Severe  **') }
end

# { element path => [leaf values] } per Building, ignoring element order, IDs and references
def flatten(element, path, out)
  return if IGNORE_TAGS.include?(element.name)

  p = path.empty? ? element.name : "#{path}/#{element.name}"
  children = element.elements.to_a
  if children.empty?
    (out[p] ||= []) << element.text.to_s.strip
  else
    children.each { |child| flatten(child, p, out) }
  end
end

def load_hpxml(path)
  root = REXML::Document.new(File.read(path)).root
  root.get_elements('Building').map do |building|
    fields = {}
    building.elements.each { |child| flatten(child, '', fields) }
    fields
  end
end

def same_values?(a, b)
  return false unless a.size == b.size

  a.zip(b).all? do |x, y|
    fx = Float(x, exception: false)
    fy = Float(y, exception: false)
    if fx && fy
      (fx - fy).abs <= INPUT_NUMBER_TOLERANCE * [fx.abs, fy.abs].max
    else
      x.downcase == y.downcase
    end
  end
end

def sort_values(values)
  values.sort_by { |v| [Float(v, exception: false) ? 0 : 1, Float(v, exception: false) || 0, v] }
end

# Returns [[unit, field, A values, C values]] for every field that differs
def input_diff(a_units, c_units)
  rows = []
  a_units.zip(c_units).each_with_index do |(a, c), i|
    a ||= {}
    c ||= {}
    (a.keys | c.keys).sort.each do |field|
      va = sort_values(a[field] || [])
      vc = sort_values(c[field] || [])
      rows << [i + 1, field, va.join('; '), vc.join('; ')] unless same_values?(va, vc)
    end
  end
  rows
end

# Returns { metric name => [kind, value] }; energy in kWh, capacities in Btu/h, floor areas in ft2
def load_metrics(run, geo, feature, scenario)
  path = reports_path(run, geo, feature, scenario)
  return nil unless File.exist?(path)

  period = JSON.parse(File.read(path))['reporting_periods'][0]
  metrics = { 'Total site energy (kWh)' => [:total, period['total_site_energy_kwh'].to_f] }
  FUELS.each do |fuel|
    metrics["#{fuel} (kWh)"] = [:fuel, period["#{fuel}_kwh"].to_f]
    (period['end_uses']["#{fuel}_kwh"] || {}).each do |use, value|
      metrics["#{fuel}: #{use} (kWh)"] = [:end_use, value.to_f]
    end
  end
  annual = CSV.read(File.join(run_dir(run, geo, feature, scenario), 'results_annual.csv')).to_h { |row| [row[0], row[1]] }
  CAPACITIES.each { |name| metrics[name] = [:capacity, annual[name].to_f] }
  units = load_hpxml(hpxml_path(run, geo, feature, scenario))
  metrics['Dwelling units'] = [:units, units.sum { |u| (u['BuildingDetails/BuildingSummary/BuildingConstruction/NumberofUnits'] || ['1'])[0].to_f }]
  units.each_with_index do |u, i|
    cfa = u['BuildingDetails/BuildingSummary/BuildingConstruction/ConditionedFloorArea']
    metrics["Conditioned floor area, unit #{i + 1} (ft2)"] = [:floor_area, cfa[0].to_f] if cfa
  end
  metrics
end

def load_register
  YAML.safe_load(File.read(File.join(HERE, 'expected_changes.yml'))) || []
end

# An entry explains a row when scenario, geojson, feature, comparison and metric all match.
# 'scenarios' defaults to baseline; 'metrics' holds substrings of metric names; '*' matches every metric.
def explanation(register, scenario, geo, feature, comparison, metric)
  register.find do |e|
    [e['scenarios'] || 'baseline'].flatten.include?(scenario) &&
      [e['geojson']].flatten.include?(geo) &&
      [e['features']].flatten.map(&:to_s).include?(feature) &&
      [e['comparison']].flatten.include?(comparison) &&
      [e['metrics']].flatten.any? { |m| m == '*' || metric.include?(m) }
  end
end

def fmt(value)
  value.round.to_s.reverse.scan(/\d{1,3}/).join(',').reverse.then { |s| value.negative? ? "-#{s}" : s }
end

def change(before, after)
  return '0%' if before.zero? && after.zero?
  return 'new' if before.zero?

  format('%+.1f%%', (after - before) / before * 100.0)
end

# Status: Pass (within tolerance), Warning (zero to non-zero), Explained (in the register) or Fail.
# A non-zero value that becomes zero is never within tolerance.
def compare(register, scenario, geo, feature, comparison, before, after)
  total = [before['Total site energy (kWh)'][1], after['Total site energy (kWh)'][1]].max
  rows = []
  (before.keys | after.keys).each do |metric|
    kind = (before[metric] || after[metric])[0]
    b = before.key?(metric) ? before[metric][1] : 0.0
    a = after.key?(metric) ? after[metric][1] : 0.0
    next if b.zero? && a.zero?
    next if kind == :end_use && [b, a].max < END_USE_MIN_SHARE * total

    entry = nil
    if !b.zero? && !a.zero? && ((a - b) / b).abs <= TOLERANCE[kind]
      status = 'Pass'
    elsif (entry = explanation(register, scenario, geo, feature, comparison, metric))
      status = 'Explained'
    else
      status = b.zero? ? 'Warning' : 'Fail'
    end
    rows << { metric: metric, before: b, after: a, status: status, note: entry ? entry['id'] : '' }
  end
  rows
end

register = load_register
summary = Hash.new(0)
details = []
csv_rows = [['scenario', 'geojson', 'feature', 'comparison', 'metric', 'before', 'after', 'change', 'status', 'register']]
status_table = ['| Scenario | GeoJSON | Feature | Severe errors A / B / C | A → B | B → C |', '|---|---|---|---|---|---|']
inputs_rows = [['scenario', 'geojson', 'feature', 'unit', 'field', 'A', 'C']]
inputs_table = ['| Scenario | GeoJSON | Feature | Units A / C | Fields that differ |', '|---|---|---|---|---|']
totals = {} # [run, scenario, geo, feature] => total site energy (kWh)
SCENARIOS.each_key do |scenario|
  GEOJSONS.each do |geo|
    FEATURES.each do |feature|
      metrics = ['A', 'B', 'C'].to_h { |run| [run, load_metrics(run, geo, feature, scenario)] }
      severe = ['A', 'B', 'C'].to_h { |run| [run, severe_count(run, geo, feature, scenario)] }
      ['A', 'C'].each { |run| totals[[run, scenario, geo, feature]] = metrics[run]['Total site energy (kWh)'][1] if metrics[run] }
      cells = []
      [['A', 'B'], ['B', 'C']].each do |from, to|
        comparison = "#{from}-#{to}"
        if metrics[from].nil? || metrics[to].nil?
          cells << 'missing run'
          summary['Fail'] += 1
          next
        end
        rows = compare(register, scenario, geo, feature, comparison, metrics[from], metrics[to])
        if severe[to].nil? || severe[to] > severe[from].to_i # no new EnergyPlus severe errors
          rows << { metric: 'EnergyPlus severe errors', before: severe[from].to_f, after: severe[to].to_f, status: 'Fail', note: '' }
        end
        counts = rows.group_by { |r| r[:status] }.transform_values(&:size)
        counts.each { |k, v| summary[k] += v }
        cells << ['Pass', 'Warning', 'Explained', 'Fail'].filter_map { |s| "#{counts[s]} #{s.downcase}" if counts[s] }.join(', ')
        rows.each do |r|
          csv_rows << [scenario, geo, feature, comparison, r[:metric], r[:before].round(1), r[:after].round(1), change(r[:before], r[:after]), r[:status], r[:note]]
        end
        flagged = rows.reject { |r| r[:status] == 'Pass' }
        next if flagged.empty?

        details << "### #{scenario} #{geo} #{feature}, #{from} → #{to}"
        details << ''
        details << "| Metric | #{from} | #{to} | Change | Status | Register |"
        details << '|---|---|---|---|---|---|'
        flagged.each do |r|
          details << "| #{r[:metric]} | #{fmt(r[:before])} | #{fmt(r[:after])} | #{change(r[:before], r[:after])} | #{r[:status]} | #{r[:note]} |"
        end
        details << ''
      end
      status_table << "| #{scenario} | #{geo} | #{feature} | #{['A', 'B', 'C'].map { |r| severe[r].nil? ? '—' : severe[r] }.join(' / ')} | #{cells.join(' | ')} |"

      a_units = load_hpxml(hpxml_path('A', geo, feature, scenario))
      c_path = hpxml_path('C', geo, feature, scenario)
      next unless File.exist?(c_path)

      c_units = load_hpxml(c_path)
      diff = input_diff(a_units, c_units)
      diff.each { |unit, field, va, vc| inputs_rows << [scenario, geo, feature, unit, field, va, vc] }
      inputs_table << "| #{scenario} | #{geo} | #{feature} | #{a_units.size} / #{c_units.size} | #{diff.map { |r| r[1] }.uniq.size} |"
    end
  end
end

# High efficiency against baseline, total site energy: C must save where A saved, and stay unchanged where A did
savings_table = ['| GeoJSON | Feature | A: baseline → high efficiency | C: baseline → high efficiency | Status |', '|---|---|---|---|---|']
GEOJSONS.each do |geo|
  FEATURES.each do |feature|
    a_base, a_he, c_base, c_he = [['A', 'baseline'], ['A', 'high_efficiency'], ['C', 'baseline'], ['C', 'high_efficiency']].map { |run, sc| totals[[run, sc, geo, feature]] }
    if [a_base, a_he, c_base, c_he].any?(&:nil?)
      status = 'Fail'
      a_cell = c_cell = 'missing run'
    else
      a_unchanged = ((a_he - a_base) / a_base).abs <= UNCHANGED
      c_unchanged = ((c_he - c_base) / c_base).abs <= UNCHANGED
      status = (a_unchanged ? c_unchanged : (c_he < c_base && !c_unchanged)) ? 'Pass' : 'Fail'
      a_cell = "#{fmt(a_base)} → #{fmt(a_he)} (#{change(a_base, a_he)})"
      c_cell = "#{fmt(c_base)} → #{fmt(c_he)} (#{change(c_base, c_he)})"
      csv_rows << ['high_efficiency', geo, feature, 'C baseline-C high efficiency', 'Total site energy (kWh)', c_base.round(1), c_he.round(1), change(c_base, c_he), status, '']
    end
    summary[status] += 1
    savings_table << "| #{geo} | #{feature} | #{a_cell} | #{c_cell} | #{status} |"
  end
end

out = []
out << '# Residential before/after comparison (baseline and high efficiency)'
out << ''
out << 'Generated by `compare_residential_results.rb`; see `README.md` for the runs and `expected_changes.yml` for the register.'
out << "Tolerances: total site energy ±#{(TOLERANCE[:total] * 100).round}%, fuel ±#{(TOLERANCE[:fuel] * 100).round}%, " \
       "end use ±#{(TOLERANCE[:end_use] * 100).round}% (end uses under #{(END_USE_MIN_SHARE * 100).round}% of the total aren't checked), " \
       "HVAC capacity ±#{(TOLERANCE[:capacity] * 100).round}%, unit conditioned floor area ±#{(TOLERANCE[:floor_area] * 100).round}%, " \
       'dwelling units exact. A non-zero value that becomes zero fails; zero to non-zero is a warning. ' \
       'A new EnergyPlus severe error fails.'
out << ''
out << "Rows: #{summary['Pass']} pass, #{summary['Warning']} warning, #{summary['Explained']} explained, #{summary['Fail']} fail. " \
       'Every row is in `report.csv`.'
out << ''
out << '## Summary'
out << ''
out.concat(status_table)
out << ''
out << '## High efficiency against baseline'
out << ''
out << "Total site energy. Where A's high-efficiency scenario saved energy, C's must too; where A's was unchanged " \
       "(within #{(UNCHANGED * 100).round(1)}%), C's must be unchanged."
out << ''
out.concat(savings_table)
out << ''
out << '## Rows not passing'
out << ''
out.concat(details.empty? ? ['None.', ''] : details)
out << '## HPXML inputs, A → C'
out << ''
out << "Fields that differ between A's `feature.xml` and C's `in.xml` (both with OpenStudio-HPXML defaults applied), " \
       "ignoring IDs, references, file paths and sizing outputs; numbers within #{(INPUT_NUMBER_TOLERANCE * 100).round(1)}% count as equal. " \
       'Informational: the energy rows above carry the pass/fail. Every field is in `inputs_diff.csv`.'
out << ''
out.concat(inputs_table)
File.write(File.join(HERE, 'report.md'), out.join("\n") + "\n")
File.write(File.join(HERE, 'report.csv'), csv_rows.map(&:to_csv).join)
File.write(File.join(HERE, 'inputs_diff.csv'), inputs_rows.map(&:to_csv).join)
puts "Rows: #{summary['Pass']} pass, #{summary['Warning']} warning, #{summary['Explained']} explained, #{summary['Fail']} fail."
exit(1) unless summary['Fail'].zero?
