# *********************************************************************************
# URBANopt (tm), Copyright (c) Alliance for Energy Innovation, LLC.
# See also https://github.com/urbanopt/urbanopt-example-geojson-project/blob/develop/LICENSE.md
# *********************************************************************************

require 'csv'
require 'logger'

# Applies an IECC template on top of the default residential mapper (residential/util.rb).
# The template tables in iecc/*.tsv hold BuildResidentialHPXML option names, one column per argument; to customize a
# template, pick other option names from
# resources/residential-measures/resources/hpxml-measures/BuildResidentialHPXML/resources/options/<argument>.tsv.
def residential_template(args, template, climate_zone, logger = Logger.new($stdout, progname: 'URBANopt::BaselineMapper'))
  '''Assign arguments from tsv files.'''

  # IECC / EnergyStar / Other
  if template.include?('Residential IECC')

    captures = template.match(/Residential IECC (?<iecc_year>\d+) - Customizable Template (?<t_month>\w+) (?<t_year>\d+)/)
    template_vals = Hash[captures.names.zip(captures.captures)]
    template_vals = template_vals.transform_keys(&:to_sym)
    template_vals[:climate_zone] = climate_zone

    # Values the 'Dependency=' columns are matched against, derived from the options the default mapper set
    dependencies = residential_template_dependencies(args)

    # ENCLOSURE

    enclosure_filepath = File.join(File.dirname(__FILE__), 'iecc/enclosure.tsv')
    enclosure = get_lookup_tsv(args, enclosure_filepath)
    row = get_lookup_row(dependencies, enclosure, template_vals, enclosure_filepath, logger)

    unless row.nil?
      # Determine which surfaces to place insulation on
      foundation_wall_basement = row.delete(:enclosure_foundation_wall_basement)
      foundation_wall_crawlspace = row.delete(:enclosure_foundation_wall_crawlspace)
      if args[:geometry_foundation_type].start_with?('Basement')
        row[:enclosure_foundation_wall] = foundation_wall_basement
        row[:enclosure_floor_over_foundation] = 'Wood Frame, Uninsulated'
        row[:enclosure_floor_over_garage] = 'Wood Frame, Uninsulated'
      elsif args[:geometry_foundation_type].start_with?('Crawlspace')
        row[:enclosure_foundation_wall] = foundation_wall_crawlspace
        row[:enclosure_floor_over_foundation] = 'Wood Frame, Uninsulated'
        row[:enclosure_floor_over_garage] = 'Wood Frame, Uninsulated'
      end
      if args[:geometry_attic_type].start_with?('Attic, Conditioned') || args[:geometry_attic_type] == 'Flat Roof'
        # Insulate the roof instead of the ceiling (a flat roof has no attic floor); the enclosure_roof table has the
        # same 'IECC U-x' option names
        row[:enclosure_roof] = row[:enclosure_ceiling]
        row[:enclosure_ceiling] = 'Uninsulated'
      end
      args.update(row)
    end

    # HVAC

    { dependencies[:'Heating System Type'] => 'iecc/heating_system.tsv',
      dependencies[:'Cooling System Type'] => 'iecc/cooling_system.tsv',
      dependencies[:'Heat Pump Type'] => 'iecc/heat_pump.tsv' }.each do |type, path|
      next if type.nil?

      filepath = File.join(File.dirname(__FILE__), path)
      lookup_tsv = get_lookup_tsv(args, filepath)
      row = get_lookup_row(dependencies, lookup_tsv, template_vals, filepath, logger)
      args.update(row) unless row.nil?
    end

    # APPLIANCES / MECHANICAL VENTILATION / WATER HEATER

    ['refrigerator', 'clothes_washer', 'dishwasher', 'clothes_dryer', 'mechanical_ventilation', 'water_heater'].each do |appliance|
      filepath = File.join(File.dirname(__FILE__), "iecc/#{appliance}.tsv")
      lookup_tsv = get_lookup_tsv(args, filepath)
      row = get_lookup_row(dependencies, lookup_tsv, template_vals, filepath, logger)
      args.update(row) unless row.nil?
    end
  end
end

# The system kinds and fuel that select rows in the template tables (their 'Dependency=' columns), from the option
# names the default mapper set. A kind is nil when the building has no such system.
def residential_template_dependencies(args)
  heating_system = args[:hvac_heating_system].to_s
  heating_system_type = if heating_system.start_with?('Central Furnace') then 'Furnace'
                        elsif heating_system.start_with?('Boiler') then 'Boiler'
                        elsif heating_system == 'Electric Resistance' then 'ElectricResistance'
                        end

  cooling_system = args[:hvac_cooling_system].to_s
  cooling_system_type = if cooling_system.start_with?('Central AC') then 'central air conditioner'
                        elsif cooling_system.start_with?('Room AC') then 'room air conditioner'
                        elsif cooling_system == 'Evaporative Cooler' then 'evaporative cooler'
                        end

  heat_pump = args[:hvac_heat_pump].to_s
  heat_pump_type = if heat_pump.start_with?('Central HP') then 'air-to-air'
                   elsif heat_pump.start_with?('Ductless Mini-Split HP') then 'mini-split'
                   elsif heat_pump.start_with?('Geothermal HP') then 'ground-to-air'
                   end

  # The heating system, water heater and clothes dryer tables all match on the heating fuel; the default mapper also
  # uses it for the water heater and clothes dryer
  fuel = { 'Electricity' => 'electricity', 'Natural Gas' => 'natural gas', 'Fuel Oil' => 'fuel oil',
           'Propane' => 'propane', 'Wood Cord' => 'wood' }[args[:hvac_heating_system_fuel]]

  return { 'Heating System Type': heating_system_type,
           'Cooling System Type': cooling_system_type,
           'Heat Pump Type': heat_pump_type,
           Fuel: fuel }
end

def get_lookup_tsv(args, filepath)
  rows = []
  headers = []
  units = []
  CSV.foreach(filepath, col_sep: "\t") do |row|
    if headers.empty?
      row.each do |header|
        next if header == 'Source'

        # Keep 'Dependency=' columns as strings so they are only used for matching;
        # all other columns are symbols to be assigned to args.
        unless header.start_with?('Dependency=')
          header = header.to_sym
        end
        headers << header
      end
      next
    elsif units.empty?
      row.each do |unit|
        units << unit
      end
      next
    end
    if headers.length != row.length
      row = row[0..-2] # leave out Source column
    end
    rows << headers.zip(row).to_h
  end
  return rows
end

def get_lookup_row(args, rows, template_vals, filepath = nil, logger = Logger.new($stdout, progname: 'URBANopt::BaselineMapper'))
  dependency_args = rows.empty? ? [] : rows.first.keys.select { |k| k.is_a?(String) && k.start_with?('Dependency=') }

  rows.each do |row|
    if row.key?('Dependency=Climate Zone') && (row['Dependency=Climate Zone'] != template_vals[:climate_zone])
      next
    end
    if row.key?('Dependency=IECC Year') && (row['Dependency=IECC Year'] != template_vals[:iecc_year])
      next
    end
    if row.key?('Dependency=Template Month') && (row['Dependency=Template Month'] != template_vals[:t_month])
      next
    end
    if row.key?('Dependency=Template Year') && (row['Dependency=Template Year'] != template_vals[:t_year])
      next
    end

    row.delete('Dependency=Climate Zone')
    row.delete('Dependency=IECC Year')
    row.delete('Dependency=Template Month')
    row.delete('Dependency=Template Year')

    row.each do |k, v|
      next unless v.nil?

      row.delete(k)
    end

    # Only 'Dependency=' columns are matched against args; other columns are assigned.
    dependencies = row.keys.select { |k| k.is_a?(String) && k.start_with?('Dependency=') }
    skip = dependencies.any? do |k|
      arg = k.sub('Dependency=', '').to_sym
      args.key?(arg) && (args[arg] != row[k])
    end
    next if skip

    dependencies.each { |k| row.delete(k) }
    return row
  end

  template_keys = { 'Dependency=Climate Zone' => :climate_zone, 'Dependency=IECC Year' => :iecc_year,
                    'Dependency=Template Month' => :t_month, 'Dependency=Template Year' => :t_year }
  criteria = dependency_args.map do |k|
    value = template_keys.key?(k) ? template_vals[template_keys[k]] : args[k.sub('Dependency=', '').to_sym]
    "#{k.sub('Dependency=', '')}='#{value}'"
  end
  logger.warn("No matching row found in '#{File.basename(filepath.to_s)}' for #{criteria.join(', ')}; arguments from this lookup were not applied.")
  return nil
end
