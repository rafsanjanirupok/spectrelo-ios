# Puts our own files and the Focus widget into the Xcode project (run once; safe to run again).
# GEM_HOME=<dir with xcodeproj> ruby mobile/ios/add-files.rb
require 'xcodeproj'
Dir.chdir(File.join(__dir__, 'App'))
project = Xcodeproj::Project.open('App.xcodeproj')
app = project.targets.find { |t| t.name == 'App' }
abort 'already there' if project.targets.any? { |t| t.name == 'FocusWidget' }
group = project.main_group.find_subpath('App', false)
native = group.new_group('Native', 'Native')
Dir['App/Native/*.swift'].sort.each { |f| app.add_file_references([native.new_file(File.basename(f))]) }
app.add_resources([group.new_file('PrivacyInfo.xcprivacy')])
shared = project.main_group.new_group('Shared', 'Shared').new_file('FocusActivity.swift')
widget = project.new_target(:app_extension, 'FocusWidget', :ios, '18.0', nil, :swift)
folder = project.main_group.new_group('FocusWidget', 'FocusWidget')
folder.new_file('Info.plist')
app.add_file_references([shared])
widget.add_file_references([folder.new_file('FocusWidget.swift'), shared])
widget.build_configurations.each do |c|
  c.build_settings = {
    'PRODUCT_NAME' => '$(TARGET_NAME)', 'PRODUCT_BUNDLE_IDENTIFIER' => 'com.spectrelo.app.FocusWidget', 'INFOPLIST_FILE' => 'FocusWidget/Info.plist',
    'GENERATE_INFOPLIST_FILE' => 'NO', 'SWIFT_VERSION' => '5.0', 'IPHONEOS_DEPLOYMENT_TARGET' => '18.0', 'TARGETED_DEVICE_FAMILY' => '1,2',
    'MARKETING_VERSION' => '1.18.0', 'CURRENT_PROJECT_VERSION' => '1', 'SKIP_INSTALL' => 'YES', 'CODE_SIGN_STYLE' => 'Automatic',
    'SWIFT_ACTIVE_COMPILATION_CONDITIONS' => 'FOCUS_WIDGET', 'APPLICATION_EXTENSION_API_ONLY' => 'YES',
    'SWIFT_OPTIMIZATION_LEVEL' => c.name == 'Debug' ? '-Onone' : '-O', 'LD_RUNPATH_SEARCH_PATHS' => ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks']
  }
end
app.add_dependency(widget)
embed = app.new_copy_files_build_phase('Embed Foundation Extensions')
embed.symbol_dst_subfolder_spec = :plug_ins
embed.add_file_reference(widget.product_reference).settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
project.save
puts project.targets.map { |t| "#{t.name}: #{t.source_build_phase.files_references.map(&:display_name).join(', ')}" }
