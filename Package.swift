// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DesktopPet",
    platforms: [.macOS("27.0")],
    targets: [
        // Чистая логика питомца: без AppKit/SpriteKit, полностью тестируемая.
        .target(name: "PetCore"),
        // Оболочка macOS: окна, рендер, ввод, меню-бар.
        .executableTarget(
            name: "DesktopPet",
            dependencies: ["PetCore"],
            resources: [.copy("Sprites"), .copy("Sounds"), .copy("Sayings.json")]
        ),
        .testTarget(name: "PetCoreTests", dependencies: ["PetCore"]),
        .testTarget(name: "DesktopPetTests", dependencies: ["DesktopPet", "PetCore"]),
    ]
)
