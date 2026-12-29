import AppKit

private final class AccessibleButton: NSAccessibilityElement {
    weak var owner: IslandView?
    let action: Action
    init(_ owner: IslandView, _ zone: HotSpot) {
        self.owner = owner
        action = zone.action
        super.init()
        setAccessibilityParent(owner)
        setAccessibilityRole(.button)
        setAccessibilityFrameInParentSpace(
            CGRect(
                x: zone.rect.minX, y: owner.bounds.height - zone.rect.maxY,
                width: zone.rect.width, height: zone.rect.height))
    }
    override func accessibilityLabel() -> String? { owner?.state.accessibility(action) }
    override func accessibilityPerformPress() -> Bool {
        guard let owner, owner.zones.contains(where: { $0.action == action }) else { return false }
        owner.invoke?(action)
        return true
    }
}

extension IslandView {
    func updateAccessibility() {
        setAccessibilityRole(state.stage == .mini ? .button : .group)
        setAccessibilityLabel(state.accessLabel)
    }
    override func accessibilityChildren() -> [Any]? {
        if state.stage == .mini { return [] }
        return zones.map { AccessibleButton(self, $0) }
    }
}
