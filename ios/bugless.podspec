Pod::Spec.new do |s|
  s.name             = 'bugless'
  s.version          = '0.2.0'
  s.summary          = 'Bugless feedback triggers for Flutter.'
  s.description      = 'Native events and local preferences for the Bugless Flutter SDK.'
  s.homepage         = 'https://github.com/bugless-hq/bugless-flutter'
  s.author           = 'Bugless'
  s.license          = { :type => 'MIT', :file => '../LICENSE' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.resource_bundles = { 'bugless_privacy' => ['Resources/PrivacyInfo.xcprivacy'] }
  s.dependency 'Flutter'
  s.frameworks = 'CoreMotion'
  s.platform = :ios, '12.0'
  s.swift_version = '5.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
