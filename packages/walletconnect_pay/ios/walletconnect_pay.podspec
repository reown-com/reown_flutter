#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint walletconnect_pay.podspec` to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'walletconnect_pay'
  s.version          = '0.0.1'
  s.summary          = 'A new Flutter plugin project.'
  s.description      = <<-DESC
A new Flutter plugin project.
                       DESC
  s.homepage         = 'http://example.com'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Your Company' => 'email@example.com' }
  s.source           = { :path => '.' }
  s.source_files = 'walletconnect_pay/Sources/walletconnect_pay/**/*.swift'
  s.dependency 'Flutter'
  # Frozen at 0.10.59, the last YttriumWrapper published to CocoaPods trunk. Newer Yttrium
  # versions ship only through Swift Package Manager (walletconnect_pay/Package.swift), so the
  # two versions differ on purpose. scripts/update-yttrium.sh doesn't touch this pin.
  s.dependency 'YttriumWrapper', '0.10.59'
  s.platform = :ios, '13.0'

  # Flutter.framework does not contain a i386 slice.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'

  # The same privacy manifest Swift Package Manager bundles. For more information,
  # see https://developer.apple.com/documentation/bundleresources/privacy_manifest_files
  s.resource_bundles = {'walletconnect_pay_privacy' => ['walletconnect_pay/Sources/walletconnect_pay/PrivacyInfo.xcprivacy']}
end
