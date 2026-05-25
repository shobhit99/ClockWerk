import Foundation
import CoreVideo

/// Scene graph: an ordered list of render nodes for a single frame of preview/export.
@MainActor
struct Canvas {
    let nodes: [any RenderNode]

    static func build(from project: Project, recording: Recording, videoFrame: CVPixelBuffer?) -> Canvas {
        let bg = BackgroundNode(style: project.background, blur: project.backgroundBlur)
        let video = VideoNode(
            frame: videoFrame,
            padding: project.padding,
            cornerRadius: project.cornerRadius,
            shadow: project.shadow,
            sourceAspectRatio: recording.sourceAspectRatio
        )
        return Canvas(nodes: [bg, video])
    }
}
