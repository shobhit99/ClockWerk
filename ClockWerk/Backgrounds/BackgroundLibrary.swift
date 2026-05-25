import Foundation
import SwiftUI

// MARK: - Wallpaper

struct Wallpaper: Equatable, Sendable, Identifiable {
    let id: String
    let displayName: String
    let assetCatalogName: String
}

// MARK: - Gradient

struct GradientPreset: Equatable, Sendable, Identifiable {
    let id: String
    let displayName: String
    let stops: [Stop]
    let angleDegrees: Double

    struct Stop: Equatable, Sendable {
        let color: ColorSpec
        let position: Double
    }

    struct ColorSpec: Equatable, Sendable {
        let r: Double
        let g: Double
        let b: Double
        let a: Double

        var asSwiftUIColor: Color { Color(red: r, green: g, blue: b, opacity: a) }
    }
}

// MARK: - Library

enum BackgroundLibrary {

    static let wallpapers: [Wallpaper] = [
        Wallpaper(id: "wallpaper.cosmic",     displayName: "Cosmic",     assetCatalogName: "wallpaper-cosmic"),
        Wallpaper(id: "wallpaper.ocean",      displayName: "Ocean",      assetCatalogName: "wallpaper-ocean"),
        Wallpaper(id: "wallpaper.sunset",     displayName: "Sunset",     assetCatalogName: "wallpaper-sunset"),
        Wallpaper(id: "wallpaper.forest",     displayName: "Forest",     assetCatalogName: "wallpaper-forest"),
        Wallpaper(id: "wallpaper.aurora",     displayName: "Aurora",     assetCatalogName: "wallpaper-aurora"),
        Wallpaper(id: "wallpaper.midnight",   displayName: "Midnight",   assetCatalogName: "wallpaper-midnight"),
        Wallpaper(id: "wallpaper.peach",      displayName: "Peach",      assetCatalogName: "wallpaper-peach"),
        Wallpaper(id: "wallpaper.mono",       displayName: "Mono",       assetCatalogName: "wallpaper-mono"),
        Wallpaper(id: "wallpaper.terracotta", displayName: "Terracotta", assetCatalogName: "wallpaper-terracotta"),
        Wallpaper(id: "wallpaper.lilac",      displayName: "Lilac",      assetCatalogName: "wallpaper-lilac")
    ]

    static let gradients: [GradientPreset] = [
        GradientPreset(
            id: "gradient.default",
            displayName: "Cool Indigo",
            stops: [
                .init(color: .init(r: 0.15, g: 0.18, b: 0.36, a: 1), position: 0),
                .init(color: .init(r: 0.40, g: 0.20, b: 0.55, a: 1), position: 1)
            ],
            angleDegrees: 135
        ),
        GradientPreset(
            id: "gradient.sunset",
            displayName: "Sunset",
            stops: [
                .init(color: .init(r: 0.99, g: 0.42, b: 0.21, a: 1), position: 0),
                .init(color: .init(r: 0.81, g: 0.18, b: 0.50, a: 1), position: 1)
            ],
            angleDegrees: 135
        ),
        GradientPreset(
            id: "gradient.ocean",
            displayName: "Ocean",
            stops: [
                .init(color: .init(r: 0.10, g: 0.45, b: 0.75, a: 1), position: 0),
                .init(color: .init(r: 0.10, g: 0.78, b: 0.84, a: 1), position: 1)
            ],
            angleDegrees: 135
        ),
        GradientPreset(
            id: "gradient.forest",
            displayName: "Forest",
            stops: [
                .init(color: .init(r: 0.18, g: 0.50, b: 0.36, a: 1), position: 0),
                .init(color: .init(r: 0.38, g: 0.72, b: 0.50, a: 1), position: 1)
            ],
            angleDegrees: 135
        ),
        GradientPreset(
            id: "gradient.peach",
            displayName: "Peach",
            stops: [
                .init(color: .init(r: 1.00, g: 0.78, b: 0.62, a: 1), position: 0),
                .init(color: .init(r: 1.00, g: 0.55, b: 0.46, a: 1), position: 1)
            ],
            angleDegrees: 135
        ),
        GradientPreset(
            id: "gradient.aurora",
            displayName: "Aurora",
            stops: [
                .init(color: .init(r: 0.21, g: 0.78, b: 0.58, a: 1), position: 0),
                .init(color: .init(r: 0.28, g: 0.40, b: 0.80, a: 1), position: 1)
            ],
            angleDegrees: 135
        ),
        GradientPreset(
            id: "gradient.midnight",
            displayName: "Midnight",
            stops: [
                .init(color: .init(r: 0.05, g: 0.05, b: 0.15, a: 1), position: 0),
                .init(color: .init(r: 0.15, g: 0.12, b: 0.30, a: 1), position: 1)
            ],
            angleDegrees: 135
        ),
        GradientPreset(
            id: "gradient.lilac",
            displayName: "Lilac",
            stops: [
                .init(color: .init(r: 0.85, g: 0.72, b: 0.95, a: 1), position: 0),
                .init(color: .init(r: 0.65, g: 0.55, b: 0.95, a: 1), position: 1)
            ],
            angleDegrees: 135
        ),
        GradientPreset(
            id: "gradient.terracotta",
            displayName: "Terracotta",
            stops: [
                .init(color: .init(r: 0.78, g: 0.41, b: 0.30, a: 1), position: 0),
                .init(color: .init(r: 0.55, g: 0.25, b: 0.25, a: 1), position: 1)
            ],
            angleDegrees: 135
        ),
        GradientPreset(
            id: "gradient.mono",
            displayName: "Mono",
            stops: [
                .init(color: .init(r: 0.16, g: 0.16, b: 0.18, a: 1), position: 0),
                .init(color: .init(r: 0.32, g: 0.32, b: 0.36, a: 1), position: 1)
            ],
            angleDegrees: 135
        )
    ]

    static func wallpaper(by id: String) -> Wallpaper? {
        wallpapers.first(where: { $0.id == id })
    }

    static func gradient(by id: String) -> GradientPreset? {
        gradients.first(where: { $0.id == id })
    }
}
