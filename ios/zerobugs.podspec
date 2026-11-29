Pod::Spec.new do |s|
  s.name             = 'zerobugs'
  s.version          = '0.1.0'
  s.summary          = 'ZeroBugs feedback triggers for Flutter.'
  s.description      = 'Native events and local preferences for the ZeroBugs Flutter SDK.'
  s.homepage         = 'https://github.com/bugless-hq/0bugs-flutter'
  s.author           = 'ZeroBugs'
  s.license          = { :type => 'MIT', :file => '../LICENSE' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.resource_bundles = { 'zerobugs_privacy' => ['Resources/PrivacyInfo.xcprivacy'] }
  s.dependency 'Flutter'
  s.frameworks = 'CoreMotion'
  s.platform = :ios, '12.0'
  s.swift_version = '5.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
