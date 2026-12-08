# *********************************************************************************
# URBANopt (tm), Copyright (c) Alliance for Energy Innovation, LLC.
# See also https://github.com/urbanopt/urbanopt-example-geojson-project/blob/develop/LICENSE.md
# *********************************************************************************

# Maps GeoJSON feature properties to the option-based arguments of BuildResidentialHPXML.
# Option names must match rows in
# resources/residential-measures/resources/hpxml-measures/BuildResidentialHPXML/resources/options/<argument>.tsv.
# Only what the GeoJSON describes is set here (plus duct leakage, see residential_hvac). All other arguments take the
# BuildResidentialHPXML defaults (Baseline.rb fills them in from its measure.xml).

def residential(scenario, feature, args, building_type, logger = nil)
  '''Assign arguments from geojson file.'''

  # Schedules
  feature_ids = []
  scenario.feature_file.features.each do |f|
    feature_ids << f.id
  end

  # BuildResidentialModel arguments
  args[:hpxml_path] = '../feature.xml'
  args[:output_dir] = '..'
  args[:urbanopt_feature_id] = feature.id
  args[:schedules_type] = 'stochastic' # smooth or stochastic
  args[:schedules_random_seed] = feature_ids.index(feature.id)
  args[:schedules_variation] = 'unit' # building or unit
  args[:geometry_num_floors_above_grade] = feature.number_of_stories_above_ground

  # Optionals
  number_of_residential_units = 1
  begin
    number_of_residential_units = feature.number_of_residential_units
  rescue StandardError
  end
  args[:geometry_building_num_units] = number_of_residential_units

  begin
    args[:hpxml_dir] = feature.hpxml_directory
    return
  rescue StandardError
  end

  timestep = 60
  begin
    timestep = 60 / feature.timesteps_per_hour
  rescue StandardError
  end

  run_period = 'Jan 1 - Dec 31'
  calendar_year = 2007
  begin
    abbr_monthnames = Date::ABBR_MONTHNAMES
    begin_month = abbr_monthnames[feature.begin_date[5, 2].to_i]
    begin_day_of_month = feature.begin_date[8, 2].to_i
    end_month = abbr_monthnames[feature.end_date[5, 2].to_i]
    end_day_of_month = feature.end_date[8, 2].to_i
    run_period = "#{begin_month} #{begin_day_of_month} - #{end_month} #{end_day_of_month}"
    calendar_year = feature.begin_date[0, 4].to_i
  rescue StandardError
  end

  year_built = 2000
  # OS-HPXML requires a year_built to set air leakage as of 1.9.0
  # https://openstudio-hpxml.readthedocs.io/en/latest/workflow_inputs.html#id117 (footnote 56sd)
  begin
    year_built = feature.year_built
  rescue StandardError
  end

  occupancy_calculation_type = nil
  begin
    occupancy_calculation_type = feature.occupancy_calculation_type
  rescue StandardError
  end

  number_of_occupants = nil
  begin
    number_of_occupants = feature.number_of_occupants
  rescue StandardError
  end

  maximum_roof_height = 8.0 * args[:geometry_num_floors_above_grade]
  begin
    maximum_roof_height = feature.maximum_roof_height
  rescue StandardError
  end

  roof_type = 'Gable'
  begin
    roof_type = feature.roof_type
  rescue StandardError
  end

  geometry_unit_orientation = nil
  begin
    geometry_unit_orientation = feature.geometry_unit_orientation
  rescue StandardError
  end

  geometry_unit_aspect_ratio = nil
  begin
    geometry_unit_aspect_ratio = feature.geometry_unit_aspect_ratio
  rescue StandardError
  end

  onsite_parking_fraction = false
  begin
    onsite_parking_fraction = feature.onsite_parking_fraction
  rescue StandardError
  end

  system_type = 'Residential - furnace and central air conditioner'
  begin
    system_type = feature.system_type
  rescue StandardError
  end

  heating_system_fuel_type = 'natural gas'
  begin
    heating_system_fuel_type = feature.heating_system_fuel_type
  rescue StandardError
  end

  # Apply residential
  residential_simulation(args, timestep, run_period, calendar_year, feature.weather_filename, year_built)
  residential_geometry_unit(args, building_type, feature.floor_area, feature.number_of_bedrooms, geometry_unit_orientation, geometry_unit_aspect_ratio, occupancy_calculation_type, number_of_occupants, maximum_roof_height)
  residential_geometry_foundation(args, feature.foundation_type)
  residential_geometry_attic(args, feature.attic_type, roof_type)
  residential_geometry_garage(args, onsite_parking_fraction)
  residential_hvac(args, system_type, heating_system_fuel_type)
  residential_appliances(args, logger)
end

def residential_simulation(args, timestep, run_period, calendar_year, weather_filename, year_built)
  args[:simulation_control_timestep] = timestep.to_s
  args[:simulation_control_run_period] = run_period
  args[:simulation_control_run_period_calendar_year] = calendar_year # BuildResidentialModel argument
  args[:location_epw_path] = "../../../../../weather/#{weather_filename}"
  args[:building_year_built] = year_built
end

def residential_geometry_unit(args, building_type, floor_area, number_of_bedrooms, geometry_unit_orientation, geometry_unit_aspect_ratio, occupancy_calculation_type, number_of_occupants, maximum_roof_height)
  number_of_stories_above_ground = args[:geometry_num_floors_above_grade]
  case building_type
  when 'Single-Family Detached'
    args[:geometry_building_num_units] = 1
    residential_check_range(args, 'number_of_stories_above_ground', number_of_stories_above_ground, 1, 4, 'geometry_unit_type', 'for Single-Family Detached')
    args[:geometry_unit_type] = "Single-Family Detached, #{residential_stories_label(number_of_stories_above_ground)}"
  when 'Single-Family Attached'
    residential_check_range(args, 'number_of_stories_above_ground', number_of_stories_above_ground, 1, 4, 'geometry_unit_type', 'for Single-Family Attached')
    args[:geometry_unit_type] = "Single-Family Attached, #{residential_stories_label(number_of_stories_above_ground)}"
  when 'Multifamily'
    # Each apartment unit is one story; BuildResidentialModel stacks them using geometry_num_floors_above_grade.
    args[:geometry_unit_type] = 'Apartment Unit, 1 Story'
  end

  args[:geometry_unit_conditioned_floor_area] = floor_area / args[:geometry_building_num_units]

  num_bedrooms = number_of_bedrooms / args[:geometry_building_num_units]
  residential_check_range(args, 'number_of_bedrooms per unit', num_bedrooms, 0, 12, 'geometry_unit_num_bedrooms')
  args[:geometry_unit_num_bedrooms] = num_bedrooms.to_s

  # Orientation (North=0, East=90, South=180, West=270), to the nearest of the 16 compass points
  if !geometry_unit_orientation.nil?
    compass_points = ['North', 'North-Northeast', 'Northeast', 'East-Northeast', 'East', 'East-Southeast', 'Southeast', 'South-Southeast',
                      'South', 'South-Southwest', 'Southwest', 'West-Southwest', 'West', 'West-Northwest', 'Northwest', 'North-Northwest']
    args[:geometry_unit_direction] = compass_points[(Float(geometry_unit_orientation) % 360.0 / 22.5).round % 16]
  end

  # Aspect Ratio
  # The ratio of front/back wall length to left/right wall length for the unit, excluding any protruding garage wall area.
  args[:geometry_unit_aspect_ratio] = geometry_unit_aspect_ratio if !geometry_unit_aspect_ratio.nil?

  # Occupancy Calculation Type
  if occupancy_calculation_type == 'operational'
    num_occupants = args[:geometry_unit_num_bedrooms].to_i # number_of_occupants is not defined: assume equal to number of bedrooms
    num_occupants = (number_of_occupants / args[:geometry_building_num_units]).round if !number_of_occupants.nil?
    residential_check_range(args, 'number_of_occupants per unit', num_occupants, 0, 12, 'geometry_unit_num_occupants')
    args[:geometry_unit_num_occupants] = num_occupants.to_s
  else # nil or asset
    # do not set args[:geometry_unit_num_occupants]
  end

  # Ceiling height, to the nearest 0.5 ft
  ceiling_height = (maximum_roof_height / number_of_stories_above_ground * 2.0).round / 2.0
  residential_check_range(args, 'maximum_roof_height / number_of_stories_above_ground (ft)', ceiling_height, 6.0, 15.0, 'geometry_ceiling_height')
  args[:geometry_ceiling_height] = "#{format('%.1f', ceiling_height)} ft"
end

def residential_stories_label(number_of_stories)
  return number_of_stories == 1 ? '1 Story' : "#{number_of_stories} Stories"
end

# BuildResidentialHPXML only accepts the values in its option tables. Stop with a clear message for values outside them.
def residential_check_range(args, field, value, min, max, option_table, context = nil)
  return if value >= min && value <= max

  raise "Feature ID = #{args[:urbanopt_feature_id]}: #{field} = #{value} is outside the supported range #{min}-#{max}#{" #{context}" if !context.nil?}. " \
        "To support it, add a row to BuildResidentialHPXML's option table resources/options/#{option_table}.tsv " \
        '(`rake residential:update_resources` replaces that folder, so the row must be added again after each update).'
end

def residential_geometry_foundation(args, foundation_type)
  args[:geometry_foundation_type] = 'Slab-on-Grade'
  case foundation_type
  when 'crawlspace - vented'
    args[:geometry_foundation_type] = 'Crawlspace, Vented'
  when 'crawlspace - unvented'
    args[:geometry_foundation_type] = 'Crawlspace, Unvented'
  when 'crawlspace - conditioned'
    args[:geometry_foundation_type] = 'Crawlspace, Conditioned'
  when 'basement - unconditioned'
    args[:geometry_foundation_type] = 'Basement, Unconditioned'
  when 'basement - conditioned'
    args[:geometry_foundation_type] = 'Basement, Conditioned'
  when 'ambient'
    args[:geometry_foundation_type] = 'Ambient'
  end
end

def residential_geometry_attic(args, attic_type, roof_type)
  roof = (roof_type == 'Hip' ? 'Hip' : 'Gable')

  args[:geometry_attic_type] = "Attic, Vented, #{roof}"
  case attic_type
  when 'attic - unvented'
    args[:geometry_attic_type] = "Attic, Unvented, #{roof}"
  when 'attic - conditioned'
    args[:geometry_attic_type] = "Attic, Conditioned, #{roof}"
  when 'flat roof'
    args[:geometry_attic_type] = 'Flat Roof'
  end
end

def residential_geometry_garage(args, onsite_parking_fraction)
  args[:geometry_garage_type] = 'None'
  if onsite_parking_fraction
    args[:geometry_garage_type] = '1 Car, Right, Fully Protruding'
    if args[:geometry_unit_conditioned_floor_area] > 2500.0
      args[:geometry_garage_type] = '2 Car, Right, Fully Protruding'
    end
  end
end

def residential_hvac(args, system_type, heating_system_fuel_type)
  # The GeoJSON system type gives the kind of equipment but not its efficiency, so each option below is a choice.
  heating_system_fuel = heating_system_fuel_type
  heating_system_fuel = 'electricity' if system_type.include?('electric resistance')
  electric = (heating_system_fuel == 'electricity')

  args[:hvac_heating_system] = 'None'
  if system_type.include?('electric resistance')
    args[:hvac_heating_system] = 'Electric Resistance'
  elsif system_type.include?('furnace')
    args[:hvac_heating_system] = electric ? 'Central Furnace, 100% AFUE' : 'Central Furnace, 78% AFUE' # BuildResidentialHPXML default
  elsif system_type.include?('boiler')
    args[:hvac_heating_system] = electric ? 'Boiler, 100% AFUE' : 'Boiler, 78% AFUE' # same AFUE as the default furnace
  end
  args[:hvac_heating_system_fuel] = { 'electricity' => 'Electricity',
                                      'natural gas' => 'Natural Gas',
                                      'fuel oil' => 'Fuel Oil',
                                      'propane' => 'Propane',
                                      'wood' => 'Wood Cord' }[heating_system_fuel]

  args[:hvac_cooling_system] = 'None'
  if system_type.include?('central air conditioner')
    args[:hvac_cooling_system] = 'Central AC, SEER2 13.4' # BuildResidentialHPXML default
  elsif system_type.include?('room air conditioner')
    args[:hvac_cooling_system] = 'Room AC, CEER 8.4' # lowest-efficiency room AC option
  elsif system_type.include?('evaporative cooler')
    args[:hvac_cooling_system] = 'Evaporative Cooler'
  end

  args[:hvac_heat_pump] = 'None'
  if system_type.include?('air-to-air')
    args[:hvac_heat_pump] = 'Central HP, SEER2 13.4, HSPF2 7.0' # same SEER2 as the default central AC
  elsif system_type.include?('mini-split')
    args[:hvac_heat_pump] = 'Ductless Mini-Split HP, SEER2 13.7, HSPF2 7.4' # lowest-efficiency mini-split option
  elsif system_type.include?('ground-to-air')
    args[:hvac_heat_pump] = 'Geothermal HP, EER 16.6, COP 3.6' # lowest-efficiency geothermal option
  end

  # The default (15% leakage) fails for stacked apartment units, whose ducts are entirely in conditioned space
  # ("Duct leakage to outside is too high"). 10% is the highest option that works for every building type.
  args[:hvac_ducts] = '10% Leakage, Uninsulated'
end

def residential_appliances(args, logger = nil)
  # The water heater, cooking range and clothes dryer use the heating fuel (electricity for electric resistance heating).
  # For electricity, the BuildResidentialHPXML defaults apply.
  fuel = args[:hvac_heating_system_fuel]

  water_heaters = { 'Natural Gas' => 'Natural Gas, Tank, UEF 0.67',
                    'Fuel Oil' => 'Fuel Oil, Tank, UEF 0.67',
                    'Propane' => 'Propane, Tank, UEF 0.67',
                    'Wood Cord' => 'Wood, Tank, UEF 0.60' }
  args[:dhw_water_heater] = water_heaters[fuel] if water_heaters.key?(fuel)

  cooking_ranges = { 'Natural Gas' => 'Natural Gas, Non-Convection, 100% Usage',
                     'Propane' => 'Propane, Non-Convection, 100% Usage' }
  clothes_dryers = { 'Natural Gas' => 'Natural Gas, Standard, 100% Usage',
                     'Propane' => 'Propane, Standard, 100% Usage' }
  if cooking_ranges.key?(fuel)
    args[:appliance_cooking_range_oven] = cooking_ranges[fuel]
    args[:appliance_clothes_dryer] = clothes_dryers[fuel]
  elsif ['Fuel Oil', 'Wood Cord'].include?(fuel)
    # No fuel oil or wood options: the BuildResidentialHPXML defaults (electric) apply
    msg = "Feature ID = #{args[:urbanopt_feature_id]}: BuildResidentialHPXML has no #{fuel.downcase} cooking range or clothes dryer options; "           'using its default (electric) cooking range and clothes dryer.'
    logger.nil? ? warn(msg) : logger.warn(msg)
  end
end
