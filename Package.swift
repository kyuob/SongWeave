// swift-tools-version: 6.0
import PackageDescription
let package = Package(name:"AceStudio",platforms:[.macOS(.v15)],
 dependencies:[.package(path:"Packages/kyuob-audio")],
 targets:[.executableTarget(name:"AceStudio",dependencies:[.product(name:"KyuobAudio",package:"kyuob-audio")]),
 .testTarget(name:"StudioTests", dependencies:["AceStudio"])])
