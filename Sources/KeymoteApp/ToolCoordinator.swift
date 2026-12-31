import Foundation
import KeymoteCore
import KeymoteMac

/// Multiplexes `ToolRouter` calls across all registered built-in interactive tools
/// (`ToolID.gridPointer`, `ToolID.virtualKeyboard`, `ToolID.toolPalette`, `ToolID.appSwitcher`).
final class ToolCoordinator: ToolRouter, @unchecked Sendable {
    private let handlers: [ToolID: ToolRouter]

    init(handlers: [ToolID: ToolRouter]) {
        self.handlers = handlers
    }

    func openTool(id: ToolID) {
        handlers[id]?.openTool(id: id)
    }

    func closeTool(id: ToolID) {
        handlers[id]?.closeTool(id: id)
    }

    func handleToolKeyEdge(toolID: ToolID, edge: PhysicalKeyEdge) {
        handlers[toolID]?.handleToolKeyEdge(toolID: toolID, edge: edge)
    }

    func updateToolConfigs(
        gridPointer: GridPointerConfig,
        virtualKeyboard: VirtualKeyboardConfig,
        toolPalette: ToolPaletteConfig,
        appSwitcher: AppSwitcherConfig
    ) {
        for handler in handlers.values {
            handler.updateToolConfigs(
                gridPointer: gridPointer,
                virtualKeyboard: virtualKeyboard,
                toolPalette: toolPalette,
                appSwitcher: appSwitcher
            )
        }
    }
}
