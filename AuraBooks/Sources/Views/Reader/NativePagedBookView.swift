import SwiftUI
import UIKit

struct NativePageJumpCommand: Equatable {
    let id = UUID()
    let chapterIndex: Int
    let pageIndex: Int
    let animated: Bool
}

struct NativeTurnDeltaCommand: Equatable {
    let id = UUID()
    let delta: Int
}

struct NativeClearSelectionCommand: Equatable {
    let id = UUID()
}

// MARK: - Single Page ViewController (CoreText-Paginated UITextView / Image)

final class ReaderPageViewController: UIViewController, UITextViewDelegate, UIGestureRecognizerDelegate {
    var page: PaginatedPage
    var chapterTitle: String
    var config: ReaderLayoutConfig
    var annotations: [ReaderAnnotation]
    var ttsSentence: String
    var flashKeyword: String?

    var onTapZone: ((Int) -> Void)? // -1 prev, 0 center, +1 next
    var onSelectionChanged: ((String) -> Void)?
    var onTapAnnotation: ((ReaderAnnotation) -> Void)?

    private let textView = UITextView()
    private let imageView = UIImageView()
    private let headerLabel = UILabel()
    private let footerLeftLabel = UILabel()
    private let footerRightLabel = UILabel()

    private var appliedAnnotationRanges: [(range: NSRange, annotation: ReaderAnnotation)] = []

    init(
        page: PaginatedPage,
        chapterTitle: String,
        config: ReaderLayoutConfig,
        annotations: [ReaderAnnotation],
        ttsSentence: String,
        flashKeyword: String?
    ) {
        self.page = page
        self.chapterTitle = chapterTitle
        self.config = config
        self.annotations = annotations
        self.ttsSentence = ttsSentence
        self.flashKeyword = flashKeyword
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        textView.isEditable = false
        textView.isSelectable = true
        textView.isScrollEnabled = false
        textView.backgroundColor = .clear
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.delegate = self
        view.addSubview(textView)

        imageView.contentMode = .scaleAspectFit
        imageView.clipsToBounds = true
        imageView.layer.cornerRadius = 8
        view.addSubview(imageView)

        headerLabel.font = UIFont.systemFont(ofSize: 10.5, weight: .medium)
        headerLabel.lineBreakMode = .byTruncatingTail
        view.addSubview(headerLabel)

        footerLeftLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
        view.addSubview(footerLeftLabel)

        footerRightLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
        footerRightLabel.textAlignment = .right
        view.addSubview(footerRightLabel)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        view.addGestureRecognizer(tap)

        applyContentAndTheme()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let rect = config.textRect
        textView.frame = rect
        imageView.frame = rect

        let m = config.clampedMargins
        let sidePad = max(16, m.left)
        let rightPad = max(16, m.right)
        let contentW = max(40, view.bounds.width - sidePad - rightPad)

        if config.showStatusFooter && m.top >= 28 {
            headerLabel.isHidden = false
            headerLabel.frame = CGRect(x: sidePad, y: max(8, m.top - 22), width: contentW, height: 14)
        } else {
            headerLabel.isHidden = true
        }

        if config.showStatusFooter && m.bottom >= 26 {
            footerLeftLabel.isHidden = false
            footerRightLabel.isHidden = false
            let footerY = view.bounds.height - max(18, m.bottom - 6)
            footerLeftLabel.frame = CGRect(x: sidePad, y: footerY, width: contentW * 0.6, height: 14)
            footerRightLabel.frame = CGRect(x: sidePad + contentW * 0.6, y: footerY, width: contentW * 0.4, height: 14)
        } else {
            footerLeftLabel.isHidden = true
            footerRightLabel.isHidden = true
        }
    }

    func update(
        page: PaginatedPage,
        chapterTitle: String,
        config: ReaderLayoutConfig,
        annotations: [ReaderAnnotation],
        ttsSentence: String,
        flashKeyword: String?
    ) {
        self.page = page
        self.chapterTitle = chapterTitle
        self.config = config
        self.annotations = annotations
        self.ttsSentence = ttsSentence
        self.flashKeyword = flashKeyword
        if isViewLoaded {
            applyContentAndTheme()
            view.setNeedsLayout()
        }
    }

    func clearSelection() {
        if textView.selectedRange.length > 0 {
            textView.selectedRange = NSRange(location: 0, length: 0)
            onSelectionChanged?("")
        }
    }

    private func applyContentAndTheme() {
        view.backgroundColor = config.backgroundColor
        let muted = config.textColor.withAlphaComponent(0.38)
        headerLabel.textColor = muted
        headerLabel.text = chapterTitle
        footerLeftLabel.textColor = muted
        footerLeftLabel.text = "\(page.pageIndex + 1) / \(max(page.totalPagesInChapter, 1))"
        footerRightLabel.textColor = muted
        let pct = Int((Double(page.pageIndex + 1) / Double(max(page.totalPagesInChapter, 1)) * 100.0).rounded())
        footerRightLabel.text = "\(pct)%"

        if let imgURL = page.imageURL {
            textView.isHidden = true
            imageView.isHidden = false
            imageView.image = UIImage(contentsOfFile: imgURL.path)
            return
        }

        imageView.isHidden = true
        imageView.image = nil
        textView.isHidden = false

        let mutable = NSMutableAttributedString(attributedString: page.attributedText)
        let nsText = mutable.string as NSString
        appliedAnnotationRanges = []

        // 1. Apply saved highlights / underlines
        for ann in annotations {
            let cleanQuote = ann.quote.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanQuote.isEmpty else { continue }
            let range = nsText.range(of: cleanQuote, options: [.caseInsensitive])
            if range.location != NSNotFound {
                let uiColor = UIColor(Color(hexString: ann.colorHex) ?? .yellow)
                if ann.style == "underline" {
                    mutable.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
                    mutable.addAttribute(.underlineColor, value: uiColor, range: range)
                } else {
                    mutable.addAttribute(.backgroundColor, value: uiColor.withAlphaComponent(0.34), range: range)
                }
                appliedAnnotationRanges.append((range, ann))
            }
        }

        // 2. Apply active TTS sentence highlight
        if !ttsSentence.isEmpty {
            let probe = String(ttsSentence.prefix(24))
            let hit = nsText.range(of: probe, options: [.caseInsensitive])
            if hit.location != NSNotFound {
                let len = min(ttsSentence.count, nsText.length - hit.location)
                let range = NSRange(location: hit.location, length: max(hit.length, len))
                mutable.addAttribute(.backgroundColor, value: config.accentColor.withAlphaComponent(0.24), range: range)
                mutable.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
                mutable.addAttribute(.underlineColor, value: config.accentColor, range: range)
            }
        }

        // 3. Apply search keyword highlight
        if let kw = flashKeyword, !kw.isEmpty {
            let hit = nsText.range(of: kw, options: [.caseInsensitive])
            if hit.location != NSNotFound {
                mutable.addAttribute(.backgroundColor, value: UIColor.systemYellow.withAlphaComponent(0.45), range: hit)
            }
        }

        textView.attributedText = mutable
        textView.tintColor = config.accentColor
    }

    // MARK: - Selection & Tap Handling

    func textViewDidChangeSelection(_ textView: UITextView) {
        let range = textView.selectedRange
        if range.length > 0, let str = textView.text as NSString?, range.location + range.length <= str.length {
            let selected = str.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
            onSelectionChanged?(selected)
        } else {
            onSelectionChanged?("")
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if textView.selectedRange.length > 0 {
            return false
        }
        return true
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        if textView.selectedRange.length > 0 {
            clearSelection()
            return
        }

        // Check if user tapped an existing highlight annotation
        if !textView.isHidden && !appliedAnnotationRanges.isEmpty {
            let pt = gesture.location(in: textView)
            if textView.bounds.contains(pt) {
                let charIdx = textView.layoutManager.characterIndex(
                    for: pt,
                    in: textView.textContainer,
                    fractionOfDistanceBetweenInsertionPoints: nil
                )
                if let hit = appliedAnnotationRanges.first(where: { NSLocationInRange(charIdx, $0.range) }) {
                    onTapAnnotation?(hit.annotation)
                    return
                }
            }
        }

        let xRatio = gesture.location(in: view).x / max(view.bounds.width, 1)
        if xRatio < 0.25 {
            onTapZone?(-1)
        } else if xRatio > 0.75 {
            onTapZone?(1)
        } else {
            onTapZone?(0)
        }
    }
}

// MARK: - UIPageViewController Wrapper (120fps Finger-Tracking Curl & Slide)

struct NativePagedBookView: UIViewControllerRepresentable {
    let style: ReaderPageTurnStyle
    let currentPage: PaginatedPage
    let chapterTitle: String
    let config: ReaderLayoutConfig
    let annotationsForChapter: (_ chapterIndex: Int) -> [ReaderAnnotation]
    let titleForChapter: (_ chapterIndex: Int) -> String
    let ttsSentence: String
    let flashKeyword: String?

    let jumpCommand: NativePageJumpCommand?
    let turnCommand: NativeTurnDeltaCommand?
    let clearSelectionCommand: NativeClearSelectionCommand?

    let requestAdjacentPage: (_ page: PaginatedPage, _ delta: Int) -> PaginatedPage?
    let requestSpecificPage: (_ chapterIndex: Int, _ pageIndex: Int) -> PaginatedPage?

    let onPageDidBecomeActive: (_ page: PaginatedPage) -> Void
    let onTapCenterChrome: () -> Void
    let onSelectionChanged: (_ text: String) -> Void
    let onTapExistingAnnotation: (_ annotation: ReaderAnnotation) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let transition: UIPageViewController.TransitionStyle = (style == .curl) ? .pageCurl : .scroll
        let pvc = UIPageViewController(
            transitionStyle: transition,
            navigationOrientation: .horizontal,
            options: [.spineLocation: UIPageViewController.SpineLocation.min.rawValue]
        )
        pvc.isDoubleSided = false
        pvc.dataSource = context.coordinator
        pvc.delegate = context.coordinator
        pvc.view.backgroundColor = config.backgroundColor

        let initialVC = context.coordinator.makePageVC(for: currentPage)
        pvc.setViewControllers([initialVC], direction: .forward, animated: false)
        context.coordinator.displayedPage = currentPage
        context.coordinator.lastConfig = config
        context.coordinator.lastAnnotationCount = annotationsForChapter(currentPage.chapterIndex).count
        context.coordinator.lastTTS = ttsSentence
        context.coordinator.lastKeyword = flashKeyword
        return pvc
    }

    func updateUIViewController(_ pvc: UIPageViewController, context: Context) {
        context.coordinator.parent = self
        pvc.view.backgroundColor = config.backgroundColor

        // 1. Explicit chapter/page jump (TOC, Search, Scrubber, Book Load)
        if let jump = jumpCommand, context.coordinator.lastJumpId != jump.id {
            context.coordinator.lastJumpId = jump.id
            if let targetPage = requestSpecificPage(jump.chapterIndex, jump.pageIndex) {
                let dir: UIPageViewController.NavigationDirection
                if let cur = context.coordinator.displayedPage {
                    let goingBack = (targetPage.chapterIndex < cur.chapterIndex)
                        || (targetPage.chapterIndex == cur.chapterIndex && targetPage.pageIndex < cur.pageIndex)
                    dir = goingBack ? .reverse : .forward
                } else {
                    dir = .forward
                }
                let vc = context.coordinator.makePageVC(for: targetPage)
                let animate = jump.animated && (style != .none)
                context.coordinator.displayedPage = targetPage
                pvc.setViewControllers([vc], direction: dir, animated: animate)
                return
            }
        }

        // 2. Explicit tap turn (+1 / -1)
        if let turn = turnCommand, context.coordinator.lastTurnId != turn.id {
            context.coordinator.lastTurnId = turn.id
            context.coordinator.performTapTurn(delta: turn.delta, on: pvc)
            return
        }

        // 3. Clear selection request
        if let clr = clearSelectionCommand, context.coordinator.lastClearId != clr.id {
            context.coordinator.lastClearId = clr.id
            if let vc = pvc.viewControllers?.first as? ReaderPageViewController {
                vc.clearSelection()
            }
        }

        // 4. Live-update currently visible page when margins, font, theme, highlights, or TTS change
        let curAnns = annotationsForChapter(currentPage.chapterIndex)
        let needsRefresh = context.coordinator.displayedPage != currentPage
            || context.coordinator.lastConfig != config
            || context.coordinator.lastAnnotationCount != curAnns.count
            || context.coordinator.lastTTS != ttsSentence
            || context.coordinator.lastKeyword != flashKeyword

        if needsRefresh {
            context.coordinator.lastConfig = config
            context.coordinator.lastAnnotationCount = curAnns.count
            context.coordinator.lastTTS = ttsSentence
            context.coordinator.lastKeyword = flashKeyword
            context.coordinator.displayedPage = currentPage

            if let activeVC = pvc.viewControllers?.first as? ReaderPageViewController {
                activeVC.update(
                    page: currentPage,
                    chapterTitle: titleForChapter(currentPage.chapterIndex),
                    config: config,
                    annotations: curAnns,
                    ttsSentence: ttsSentence,
                    flashKeyword: flashKeyword
                )
            }
        }
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: NativePagedBookView
        var displayedPage: PaginatedPage?
        var lastConfig: ReaderLayoutConfig?
        var lastAnnotationCount: Int = 0
        var lastTTS: String = ""
        var lastKeyword: String?
        var lastJumpId: UUID?
        var lastTurnId: UUID?
        var lastClearId: UUID?
        private var isProgrammaticAnimating = false

        init(parent: NativePagedBookView) {
            self.parent = parent
        }

        func makePageVC(for page: PaginatedPage) -> ReaderPageViewController {
            let vc = ReaderPageViewController(
                page: page,
                chapterTitle: parent.titleForChapter(page.chapterIndex),
                config: parent.config,
                annotations: parent.annotationsForChapter(page.chapterIndex),
                ttsSentence: parent.ttsSentence,
                flashKeyword: parent.flashKeyword
            )
            vc.onTapZone = { [weak self, weak vc] zone in
                guard let self else { return }
                if zone == 0 {
                    self.parent.onTapCenterChrome()
                } else if let pvc = vc?.parent as? UIPageViewController {
                    self.performTapTurn(delta: zone, on: pvc)
                }
            }
            vc.onSelectionChanged = { [weak self] text in
                self?.parent.onSelectionChanged(text)
            }
            vc.onTapAnnotation = { [weak self] ann in
                self?.parent.onTapExistingAnnotation(ann)
            }
            return vc
        }

        func performTapTurn(delta: Int, on pvc: UIPageViewController) {
            guard !isProgrammaticAnimating,
                  let curVC = pvc.viewControllers?.first as? ReaderPageViewController,
                  let nextPage = parent.requestAdjacentPage(curVC.page, delta) else {
                HapticEngine.shared.play(.softTick)
                return
            }

            let nextVC = makePageVC(for: nextPage)
            let dir: UIPageViewController.NavigationDirection = delta > 0 ? .forward : .reverse
            let animated = parent.style != .none
            isProgrammaticAnimating = true
            displayedPage = nextPage
            HapticEngine.shared.play(.softTick)

            pvc.setViewControllers([nextVC], direction: dir, animated: animated) { [weak self] _ in
                self?.isProgrammaticAnimating = false
                self?.parent.onPageDidBecomeActive(nextPage)
            }
        }

        // MARK: - UIPageViewControllerDataSource

        func pageViewController(
            _ pageViewController: UIPageViewController,
            viewControllerBefore viewController: UIViewController
        ) -> UIViewController? {
            guard let cur = viewController as? ReaderPageViewController,
                  let prev = parent.requestAdjacentPage(cur.page, -1) else {
                return nil
            }
            return makePageVC(for: prev)
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            viewControllerAfter viewController: UIViewController
        ) -> UIViewController? {
            guard let cur = viewController as? ReaderPageViewController,
                  let next = parent.requestAdjacentPage(cur.page, 1) else {
                return nil
            }
            return makePageVC(for: next)
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            didFinishAnimating finished: Bool,
            previousViewControllers: [UIViewController],
            transitionCompleted completed: Bool
        ) {
            if completed, let cur = pageViewController.viewControllers?.first as? ReaderPageViewController {
                displayedPage = cur.page
                HapticEngine.shared.play(.softTick)
                parent.onPageDidBecomeActive(cur.page)
            }
        }
    }
}
