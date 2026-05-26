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

        // Motion blur: sample the zoom state one "exposure window" earlier and use the
        // focus displacement to drive directional blur in the shader. When the camera
        // is stationary the displacement is zero so the shader collapses to no blur.
        let exposureSec: Double = 0.012
        let pastTime = CMTimeSubtract(time, CMTime(seconds: exposureSec, preferredTimescale: 600))
        let pastState = ZoomInterpolator.state(at: pastTime, blocks: project.zoomBlocks)
        let dx = zoomState.focusPoint.x - pastState.focusPoint.x
        let dy = zoomState.focusPoint.y - pastState.focusPoint.y
        // Displacement in sampling (`local`) space is Δfocus × (1 - 1/zoom). Use the
        // current zoom; when zoom is 1.0 the factor is 0 so there's nothing to blur.
        let zoom = max(zoomState.zoom, 1.0)
        let blurFactor = 1.0 - 1.0 / zoom
        let motionBlurVec = CGPoint(x: dx * blurFactor, y: dy * blurFactor)

        let video = VideoNode(
            frame: videoFrame,
            padding: project.padding,
            cornerRadius: project.cornerRadius,
            shadow: project.shadow,
            sourceAspectRatio: recording.sourceAspectRatio,
            zoom: zoomState.zoom,
            focusPoint: zoomState.focusPoint,
            motionBlurVec: motionBlurVec
        )
        return Canvas(nodes: [bg, video])
    }
}
