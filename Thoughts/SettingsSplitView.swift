import AppKit
import SwiftUI

/// Боковая панель Settings на NSSplitViewController, как в Finder и Mail.
/// NavigationSplitView на macOS не соблюдает пределы ширины колонки, даёт
/// свернуть панель и добавляет кнопку сворачивания в тулбар; здесь запрет
/// сворачивания и пределы — свойства самой колонки, а кнопки просто нет.
struct SettingsSplitView<Sidebar: View, Detail: View>: NSViewControllerRepresentable {
    let sidebarWidth: ClosedRange<CGFloat>
    @ViewBuilder let sidebar: () -> Sidebar
    @ViewBuilder let detail: () -> Detail

    func makeNSViewController(context: Context) -> NSSplitViewController {
        let split = FullHeightSplitController()
        let side = NSSplitViewItem(sidebarWithViewController: NSHostingController(rootView: sidebar()))
        side.canCollapse = false
        side.minimumThickness = sidebarWidth.lowerBound
        side.maximumThickness = sidebarWidth.upperBound
        side.allowsFullHeightLayout = true
        split.addSplitViewItem(side)
        let main = NSSplitViewItem(viewController: NSHostingController(rootView: detail()))
        if #available(macOS 26.0, *) {
            // Содержимое не уходит под полосу заголовка. API есть только с macOS 26.
            main.automaticallyAdjustsSafeAreaInsets = true
        }
        main.titlebarSeparatorStyle = .line
        split.addSplitViewItem(main)
        return split
    }

    func updateNSViewController(_ split: NSSplitViewController, context: Context) {
        // Без этого содержимое колонок не обновится при смене раздела.
        (split.splitViewItems.first?.viewController as? NSHostingController<Sidebar>)?.rootView = sidebar()
        (split.splitViewItems.last?.viewController as? NSHostingController<Detail>)?.rootView = detail()
    }

    /// Панель на всю высоту требует у окна fullSizeContentView и тулбара: тогда
    /// AppKit сам делит полосу заголовка, а название раздела стоит слева над содержимым.
    final class FullHeightSplitController: NSSplitViewController {
        override func viewWillAppear() {
            super.viewWillAppear()
            guard let window = view.window else { return }
            window.styleMask.insert(.fullSizeContentView)
            if window.toolbar == nil { window.toolbar = NSToolbar(identifier: "settings") }
            window.toolbar?.displayMode = .iconOnly
            window.toolbarStyle = .unified
            window.titleVisibility = .visible
        }
    }
}
