Pod::Spec.new do |spec|
  spec.name = 'device_root_signals'
  spec.version = '0.1.0-dev.1'
  spec.summary = 'Local indicators of iOS jailbreak.'
  spec.homepage = 'https://github.com/HowardTangOvO/device_root_signals'
  spec.license = { :type => 'MIT', :file => '../LICENSE' }
  spec.author = 'HowardTangOvO'
  spec.source = { :path => '.' }
  spec.source_files = 'device_root_signals/Sources/device_root_signals/*.swift'
  spec.dependency 'Flutter'
  spec.ios.deployment_target = '15.0'
  spec.swift_version = '5.0'
end
