import SwiftUI
import UIKit

@MainActor
final class NativeLeadingTitleView: UIControl {
    let titleLabel = UILabel()
    private static let navigationLayoutAllowance: CGFloat = 20
    private let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
    private var widthConstraint: NSLayoutConstraint!
    private var heightConstraint: NSLayoutConstraint!
    var maximumWidth: CGFloat = 260 { didSet { if maximumWidth != oldValue { updatePreferredSize() } } }
    var action: (() -> Void)? {
        didSet {
            let changed = (oldValue == nil) != (action == nil)
            if changed { chevron.isHidden = action == nil }
            accessibilityTraits = action == nil ? .header : .button
            if changed { updatePreferredSize() }
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = .label
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.75
        titleLabel.allowsDefaultTighteningForTruncation = true
        titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        chevron.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        chevron.tintColor = .secondaryLabel
        chevron.isHidden = true
        addSubview(titleLabel)
        addSubview(chevron)
        isAccessibilityElement = true
        setContentCompressionResistancePriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .horizontal)
        translatesAutoresizingMaskIntoConstraints = false
        widthConstraint = widthAnchor.constraint(equalToConstant: 0)
        heightConstraint = heightAnchor.constraint(equalToConstant: 32)
        NSLayoutConstraint.activate([widthConstraint, heightConstraint])
        addTarget(self, action: #selector(activate), for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func setTitle(_ title: String) {
        guard titleLabel.text != title else { return }
        titleLabel.text = title
        accessibilityLabel = title
        updatePreferredSize()
    }

    private func updatePreferredSize() {
        invalidateIntrinsicContentSize()
        let size = intrinsicContentSize
        // UINavigationBar's editor layout can otherwise retain the initial zero height.
        widthConstraint.constant = size.width
        heightConstraint.constant = size.height
        frame.size = size
        setNeedsLayout()
    }

    override var intrinsicContentSize: CGSize {
        let labelSize = titleLabel.intrinsicContentSize
        let accessoryWidth: CGFloat = action == nil ? 0 : 15
        // The shared iPad navigation row can give the custom item less than its requested width.
        let preferredWidth = ceil(labelSize.width) + accessoryWidth + Self.navigationLayoutAllowance
        return CGSize(width: min(maximumWidth, preferredWidth), height: max(32, ceil(labelSize.height)))
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        intrinsicContentSize
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let extra: CGFloat = action == nil ? 0 : 15
        titleLabel.frame = CGRect(x: 0, y: 0, width: max(0, bounds.width - extra), height: bounds.height)
        chevron.frame = CGRect(x: bounds.width - 10, y: (bounds.height - 12) / 2, width: 10, height: 12)
    }

    @objc private func activate() { action?() }
}

private struct NativeLeadingTitleBridge: UIViewRepresentable {
    let title: String
    var action: (() -> Void)?

    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) {
        view.title = title
        view.action = action
        view.apply()
    }

    final class Probe: UIView {
        var title = ""
        var action: (() -> Void)?
        override func didMoveToWindow() { super.didMoveToWindow(); apply() }
        func apply() {
            var responder: UIResponder? = next
            while let current = responder {
                if let host = current as? TiebaHostingController {
                    host.setLeadingTitle(title, action: action)
                    return
                }
                responder = current.next
            }
        }
    }
}

extension View {
    func nativeLeadingTitle(_ title: String, action: (() -> Void)? = nil) -> some View {
        background(NativeLeadingTitleBridge(title: title, action: action).frame(width: 0, height: 0))
    }
}
