# Puts Google sign-in, the Home Screen widgets, the admin app and its widgets into the Xcode project (run once).
# GEM_HOME=<dir with xcodeproj> ruby mobile/ios/add-admin.rb
require 'xcodeproj'
Dir.chdir(File.join(__dir__, 'App'))
project = Xcodeproj::Project.open('App.xcodeproj')
abort 'already there' if project.targets.any? { |t| t.name == 'Admin' }
app = project.targets.find { |t| t.name == 'App' }
widget = project.targets.find { |t| t.name == 'FocusWidget' }
main = project.main_group
root = main.find_subpath('App', false)
native = root.find_subpath('Native', false)
shared = main.find_subpath('Shared', false)
focus = main.find_subpath('FocusWidget', false)

group_file, study, sales = %w[AppGroup StudyWidget SalesNumbers].map { |n| shared.new_file("#{n}.swift") }
app.add_file_references([native.new_file('GoogleSignIn.swift'), native.new_file('WidgetBridge.swift'), group_file, study])
widget.add_file_references([focus.new_file('HomeWidgets.swift'), group_file, study])
# The verses and the Arabic letters of the Android widget: one copy for both.
android = focus.new_group('Android', '../../../android/app/src/main')
widget.add_resources([android.new_file('assets/widget/verses.json'), android.new_file('res/font/amiri_arabic.ttf')])
root.new_file('App.entitlements')

version = app.build_configurations.first.build_settings['MARKETING_VERSION']
base = {
  'SWIFT_VERSION' => '5.0', 'IPHONEOS_DEPLOYMENT_TARGET' => '18.0', 'TARGETED_DEVICE_FAMILY' => '1,2', 'GENERATE_INFOPLIST_FILE' => 'NO',
  'PRODUCT_NAME' => '$(TARGET_NAME)', 'MARKETING_VERSION' => version, 'CURRENT_PROJECT_VERSION' => '1', 'CODE_SIGN_STYLE' => 'Automatic'
}
admin = project.new_target(:application, 'Admin', :ios, '18.0', nil, :swift)
folder = main.new_group('Admin', 'Admin')
%w[Info.plist Admin.entitlements].each { |f| folder.new_file(f) }
admin.add_file_references([folder.new_file('AdminApp.swift'), folder.new_file('WebController.swift'), native.files.find { |f| f.path == 'ShellController.swift' }, group_file, sales])
launch = app.resources_build_phase.files.map(&:file_ref).find { |f| f.display_name == 'LaunchScreen.storyboard' }
admin.add_resources([folder.new_file('Assets.xcassets'), launch])

sums = project.new_target(:app_extension, 'AdminWidget', :ios, '18.0', nil, :swift)
part = main.new_group('AdminWidget', 'AdminWidget')
part.new_file('Info.plist')
sums.add_file_references([part.new_file('AdminWidget.swift'), group_file, sales])

[[admin, 'Admin', 'com.spectrelo.admin', { 'ASSETCATALOG_COMPILER_APPICON_NAME' => 'AppIcon', 'LD_RUNPATH_SEARCH_PATHS' => ['$(inherited)', '@executable_path/Frameworks'] }],
 [sums, 'AdminWidget', 'com.spectrelo.admin.widget', { 'SKIP_INSTALL' => 'YES', 'APPLICATION_EXTENSION_API_ONLY' => 'YES', 'LD_RUNPATH_SEARCH_PATHS' => ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks'] }]].each do |target, dir, id, more|
  target.build_configurations.each do |c|
    c.build_settings = base.merge(more).merge('PRODUCT_BUNDLE_IDENTIFIER' => id, 'INFOPLIST_FILE' => "#{dir}/Info.plist", 'SWIFT_OPTIMIZATION_LEVEL' => c.name == 'Debug' ? '-Onone' : '-O')
  end
end
admin.add_dependency(sums)
embed = admin.new_copy_files_build_phase('Embed Foundation Extensions')
embed.symbol_dst_subfolder_spec = :plug_ins
embed.add_file_reference(sums.product_reference).settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
project.save
puts project.targets.map { |t| "#{t.name}: #{t.source_build_phase.files_references.map(&:display_name).join(', ')} | #{t.resources_build_phase.files_references.map(&:display_name).join(', ')}" }
