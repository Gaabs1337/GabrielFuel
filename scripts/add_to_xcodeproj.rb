#!/usr/bin/env ruby
# frozen_string_literal: true
#
# Register a file in GabrielFuel.xcodeproj. The app target references every
# source file explicitly (it is NOT a filesystem-synchronized group), so new
# files added on disk are invisible to the build until registered here.
# Groups mirror folders, so we locate the group by the file's on-disk directory.
#
# Usage:
#   ruby scripts/add_to_xcodeproj.rb <TARGET> <KIND> <PATH>
#     TARGET : GabrielFuel | GabrielFuelTests
#     KIND   : source | resource
#     PATH   : absolute or repo-relative path to the (already-created) file
#
# Idempotent: re-running for an already-registered file is a no-op.
require "xcodeproj"
Encoding.default_external = Encoding::UTF_8
Encoding.default_internal = Encoding::UTF_8

target_name, kind, raw = ARGV[0], ARGV[1], ARGV[2]
abort "usage: <TARGET> <KIND:source|resource> <PATH>" unless target_name && kind && raw
abort "KIND must be source|resource" unless %w[source resource].include?(kind)

proj_path = File.expand_path(File.join(__dir__, "..", "GabrielFuel", "GabrielFuel.xcodeproj"))
file_abs  = File.expand_path(raw)
abort "file not found: #{file_abs}" unless File.exist?(file_abs)
file_dir  = File.dirname(file_abs)

project = Xcodeproj::Project.open(proj_path)
target  = project.targets.find { |t| t.name == target_name } or abort "no target #{target_name}"

groups = project.objects.select { |o| o.isa == "PBXGroup" }
real = ->(g) { begin; g.real_path.to_s; rescue StandardError; nil; end }

group = groups.find { |g| real.call(g) == file_dir }
if group.nil?
  parent = groups.find { |g| real.call(g) == File.dirname(file_dir) }
  abort "no parent group for #{file_dir} — create the group manually" unless parent
  base = File.basename(file_dir)
  group = parent.new_group(base, base)
  puts "created group #{base}"
end

ref = group.files.find { |f| (f.real_path.to_s rescue nil) == file_abs }
ref ||= group.new_reference(file_abs)

phase = kind == "resource" ? target.resources_build_phase : target.source_build_phase
if phase.files_references.include?(ref)
  puts "already registered: #{File.basename(file_abs)} -> #{target_name}/#{kind}"
else
  phase.add_file_reference(ref, true)
  project.save
  puts "registered #{File.basename(file_abs)} -> #{target_name}/#{kind} (group #{group.display_name})"
end
