# *********************************************************************************
# URBANopt (tm), Copyright (c) Alliance for Energy Innovation, LLC.
# See also https://github.com/urbanopt/urbanopt-example-geojson-project/blob/develop/LICENSE.md
# *********************************************************************************

require 'urbanopt/reporting'
require 'openstudio/common_measures'
require 'openstudio/model_articulation'
require 'openstudio/ee_measures'
require 'openstudio/calibration'

require_relative 'Baseline'
require_relative 'residential/util'

require 'json'

module URBANopt
  module Scenario
    class HighEfficiencyMapper < BaselineMapper
      def create_osw(scenario, features, feature_names)
        osw = super(scenario, features, feature_names)

        feature = features[0]
        building_type = feature.building_type

        if residential_building_types.include? building_type
          args = {}
          osw[:steps].each do |step|
            next if step[:measure_dir_name] != 'BuildResidentialModel'

            step[:arguments].each do |arg_name, arg_val|
              args[arg_name] = arg_val
            end
          end

          # On the ResStock samples path, ResStock's options override these arguments in BuildResidentialModel,
          # and the HPXML directory path doesn't use them, so the upgrades apply only to the default and template paths.
          if args.key?(:hpxml_dir) || args.key?(:resstock_building_id)
            @@logger.info("Feature ID = #{feature.id}: the High Efficiency residential upgrades don't apply to features " \
                          'that use an HPXML directory or ResStock samples; the feature runs as in the baseline.')
            return osw
          end

          residential_high_efficiency(args, feature.id).each do |arg_name, arg_val|
            OpenStudio::Extension.set_measure_argument(osw, 'BuildResidentialModel', arg_name, arg_val)
          end
        elsif commercial_building_types.include? building_type
          OpenStudio::Extension.set_measure_argument(osw, 'IncreaseInsulationRValueForExteriorWalls', '__SKIP__', false)
          OpenStudio::Extension.set_measure_argument(osw, 'IncreaseInsulationRValueForExteriorWalls', 'r_value', 20)

          OpenStudio::Extension.set_measure_argument(osw, 'ReduceElectricEquipmentLoadsByPercentage', '__SKIP__', false)
          OpenStudio::Extension.set_measure_argument(osw, 'ReduceElectricEquipmentLoadsByPercentage', 'elecequip_power_reduction_percent', 20)

          OpenStudio::Extension.set_measure_argument(osw, 'ReduceLightingLoadsByPercentage', '__SKIP__', false)
          OpenStudio::Extension.set_measure_argument(osw, 'ReduceLightingLoadsByPercentage', 'lighting_power_reduction_percent', 10)
        end

        return osw
      end

      # Returns the BuildResidentialModel arguments the High Efficiency scenario changes: the wall and the usage
      # categories the scenario covered before the move to option-based BuildResidentialHPXML (see
      # RESIDENTIAL_HIGH_EFFICIENCY in residential/util.rb for how each upgrade is picked)
      def residential_high_efficiency(args, feature_id)
        RESIDENTIAL_HIGH_EFFICIENCY.keys.to_h do |arg_name|
          [arg_name, residential_high_efficiency_option(arg_name, args[arg_name].to_s, feature_id, @@logger)]
        end
      end
    end
  end
end
