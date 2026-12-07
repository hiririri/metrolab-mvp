platform :ios, '17.0'
project 'MetroLab.xcodeproj'
target 'MetroLab' do
  use_frameworks!
  pod 'LocoKit', :git => 'https://github.com/sobri909/LocoKit.git', :commit => '1c3c5f9cb696ce993d26ae180b2eba53f00bae9b'
end

# Swift 5.2+ rejects open constants in Upsurge 0.10.2.
post_install do |installer|
  Dir.glob(installer.sandbox.root.join('Upsurge/Sources/Upsurge/*.swift')).each do |path|
    source = File.read(path)
    fixed = source.gsub(/^(\s*)open let /, '\1public let ')
    next if fixed == source
    File.chmod(0644, path)
    File.write(path, fixed)
  end
end
