# Builds the Rust library with cargokit and links it into rust_lib_kanaru.framework.
Pod::Spec.new do |s|
  s.name             = 'rust_lib_kanaru'
  s.version          = '0.0.1'
  s.summary          = 'Rust library of Hilody.'
  s.homepage         = 'https://github.com/hilody/hilody'
  s.license          = { :file => '../../LICENSE' }
  s.author           = 'Hilody'

  s.source           = { :path => '.' }
  # Without a source file CocoaPods makes no framework.
  s.source_files     = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform         = :ios, '15.0'
  s.swift_version    = '5.0'

  s.script_phase = {
    :name => 'Build Rust library',
    # Path to the crate from this folder, then the library name.
    :script => 'sh "$PODS_TARGET_SRCROOT/../cargokit/build_pod.sh" ../../rust/crates/kanaru_bridge kanaru_bridge',
    :execution_position => :before_compile,
    :input_files => ['${BUILT_PRODUCTS_DIR}/cargokit_phony'],
    # Tells Xcode that this step makes the library named in -force_load.
    :output_files => ['${BUILT_PRODUCTS_DIR}/libkanaru_bridge.a'],
  }
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    # Flutter.framework does not contain a i386 slice.
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386',
    # Nothing refers to the bridge functions at link time: keep all of them.
    'OTHER_LDFLAGS' => '-force_load ${BUILT_PRODUCTS_DIR}/libkanaru_bridge.a',
  }
end
