import Foundation
import Metal
import CoreMedia

/// One layer in the scene graph. Implementations encode draw calls into the supplied encoder.
@MainActor
protocol RenderNode: AnyObject {
    func encode(
        into encoder: any MTLRenderCommandEncoder,
        time: CMTime,
        viewportSize: CGSize,
        resources: RenderResources
    )
}
