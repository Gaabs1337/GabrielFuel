#!/usr/bin/env ruby
# frozen_string_literal: true
# Adds a GabrielFuelUITests UI-testing bundle target + a shared "GabrielFuel"
# scheme that runs both test bundles. Idempotent.
require 'xcodeproj'
Encoding.default_external = Encoding::UTF_8
Encoding.default_internal = Encoding::UTF_8

proj_path = File.expand_path(File.join(__dir__, '..', 'GabrielFuel', 'GabrielFuel.xcodeproj'))
proj = Xcodeproj::Project.open(proj_path)
app  = proj.targets.find { |t| t.name == 'GabrielFuel' }
unit = proj.targets.find { |t| t.name == 'GabrielFuelTests' }
abort 'app/unit target missing' unless app && unit

uitest = proj.targets.find { |t| t.name == 'GabrielFuelUITests' }
if uitest.nil?
  uitest = proj.new_target(:ui_test_bundle, 'GabrielFuelUITests', :ios, '17.0', proj.products_group, :swift)
  puts 'created UI test target'
end

uitest.build_configurations.each do |c|
  s = c.build_settings
  s['TEST_TARGET_NAME']            = 'GabrielFuel'
  s['PRODUCT_NAME']                = '$(TARGET_NAME)'
  s['PRODUCT_MODULE_NAME']         = 'GabrielFuelUITests'
  s['PRODUCT_BUNDLE_IDENTIFIER']   = 'com.gabrielfuel.app.uitests'
  s['GENERATE_INFOPLIST_FILE']     = 'YES'
  s['SWIFT_VERSION']               = '5.0'
  s['IPHONEOS_DEPLOYMENT_TARGET']  = '17.0'
  s['DEVELOPMENT_TEAM']            = 'AM9JY22ZK6'
  s['CODE_SIGN_STYLE']             = 'Automatic'
  s['TARGETED_DEVICE_FAMILY']      = '1,2'
  s['CURRENT_PROJECT_VERSION']     = '9'
  s['MARKETING_VERSION']           = '1.0'
  s['CODE_SIGNING_ALLOWED']        = 'NO' # simulator UI tests don't need signing
end
uitest.add_dependency(app) unless uitest.dependencies.any? { |d| d.target == app }

# Group + file (mirrors GabrielFuelTests, which lives at repo root = ../ from SOURCE_ROOT)
grp = proj.objects.select { |o| o.isa == 'PBXGroup' }
        .find { |g| (g.real_path.to_s rescue '') == File.expand_path(File.join(__dir__, '..', 'GabrielFuelUITests')) }
grp ||= proj.main_group.new_group('GabrielFuelUITests', '../GabrielFuelUITests')
swift_abs = File.expand_path(File.join(__dir__, '..', 'GabrielFuelUITests', 'GabrielFuelUITests.swift'))
ref = grp.files.find { |f| (f.real_path.to_s rescue '') == swift_abs } || grp.new_reference(swift_abs)
uitest.source_build_phase.add_file_reference(ref, true) unless uitest.source_build_phase.files_references.include?(ref)

proj.save
puts "target settings + file wired"

# Shared scheme "GabrielFuel": build app, test both bundles, launch app.
scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(app)
scheme.add_test_target(unit)
scheme.add_test_target(uitest)
scheme.set_launch_target(app)
scheme.save_as(proj_path, 'GabrielFuel', true)
puts 'wrote shared scheme GabrielFuel'
