import Foundation
import CoreVideo
import CoreMedia

/// Scene graph: an ordered list of render nodes for a single frame of preview/export.
@MainActor
struct Canvas {
    let nodes: [any RenderNode]

    static func build(
        from project: Project,
        recording: Recording,
        videoFrame: CVPixelBuffer?,
        atTime time: CMTime
    ) -> Canvas {
        let bg = BackgroundNode(style: project.background, blur: project.backgroundBlur)
        let zoomState = ZoomInterpolator.state(at: time, blocks: project.zoomBlocks)
        let video = VideoNode(
            frame: videoFrame,
            padding: project.padding,
            cornerRadius: project.cornerRadius,
            shadow: project.shadow,
            sourceAspectRatio: recording.sourceAspectRatio,
            zoom: zoomState.zoom,
            focusPoint: zoomState.focusPoint
        )
        return Canvas(nodes: [bg, video])
    }
}
