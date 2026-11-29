import AppKit

extension AppDelegate {
    @objc private func showNewEntry() {
        desktopState.isAddingEntry = true
        desktop.show()
    }

    @objc private func findInDesktop() {
        desktop.focusSearch()
    }

    @objc private func closeWindow() {
        NSApp.keyWindow?.performClose(nil)
    }

    @objc private func openHelp() {
        guard let url = URL(string: "https://github.com/mxttbennett/scythe#use") else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func zoomIn() { uiScale.zoomIn() }
    @objc private func zoomOut() { uiScale.zoomOut() }
    @objc private func resetZoom() { uiScale.reset() }

    @objc private func toggleSidebar() {
        desktopState.isSidebarVisible.toggle()
        showDesktop()
    }

    @objc private func selectDesktopSection(_ sender: NSMenuItem) {
        guard let section = sender.representedObject as? DesktopSection else { return }
        desktopState.section = section
        showDesktop()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        for item in menu.items {
            if let section = item.representedObject as? DesktopSection {
                item.state = desktopState.section == section ? .on : .off
            } else if item.identifier == NSUserInterfaceItemIdentifier("Scythe.ToggleSidebar") {
                item.title = desktopState.isSidebarVisible ? "Hide Sidebar" : "Show Sidebar"
            } else if item.identifier == NSUserInterfaceItemIdentifier("Scythe.ToggleFullScreen") {
                let window = NSApp.keyWindow
                let isFullScreen = window?.styleMask.contains(.fullScreen) == true
                item.title = isFullScreen ? "Exit Full Screen" : "Enter Full Screen"
                item.isEnabled = window?.styleMask.contains(.titled) == true
                    && window?.styleMask.contains(.resizable) == true
            } else if item.identifier == NSUserInterfaceItemIdentifier("Scythe.CloseWindow") {
                item.isEnabled = NSApp.keyWindow != nil
            }
        }
    }

    /// Installs a main menu, which an accessory app never displays but still routes shortcuts through.
    ///
    /// AppKit routes ⌘X/⌘C/⌘V/⌘A/⌘Z to text fields as *menu key equivalents* —
    /// NSTextField does not implement them itself. A SwiftUI `App` builds this menu
    /// for you; a hand-rolled AppKit entry point does not, and without it pasting a
    /// Harvest token into Settings silently does nothing, which is the very first
    /// thing anyone has to do.
    func installMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: "About Scythe",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        appMenu.addItem(.separator())
        let servicesItem = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
        let servicesMenu = NSMenu(title: "Services")
        servicesItem.submenu = servicesMenu
        appMenu.addItem(servicesItem)
        NSApp.servicesMenu = servicesMenu
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Scythe", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = NSMenuItem(
            title: "Hide Others",
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        )
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(
            withTitle: "Show All",
            action: #selector(NSApplication.unhideAllApplications(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "Quit Scythe",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        let newEntryItem = NSMenuItem(
            title: "New Time Entry",
            action: #selector(showNewEntry),
            keyEquivalent: "n"
        )
        newEntryItem.target = self
        fileMenu.addItem(newEntryItem)
        fileMenu.addItem(.separator())
        let closeWindowItem = NSMenuItem(
            title: "Close Window",
            action: #selector(closeWindow),
            keyEquivalent: "w"
        )
        closeWindowItem.target = self
        closeWindowItem.identifier = NSUserInterfaceItemIdentifier("Scythe.CloseWindow")
        fileMenu.addItem(closeWindowItem)
        fileMenu.delegate = self
        fileItem.submenu = fileMenu
        mainMenu.addItem(fileItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(
            withTitle: "Select All",
            action: #selector(NSText.selectAll(_:)),
            keyEquivalent: "a"
        )
        editMenu.addItem(.separator())
        let findItem = NSMenuItem(title: "Find", action: #selector(findInDesktop), keyEquivalent: "f")
        findItem.target = self
        editMenu.addItem(findItem)
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        let viewItem = NSMenuItem()
        let viewMenu = NSMenu(title: "View")
        for (title, shortcut, section) in [
            ("Explorer", "1", DesktopSection.explorer),
            ("Analytics", "2", DesktopSection.analytics),
            ("Timesheet", "3", DesktopSection.timesheet)
        ] {
            let item = NSMenuItem(title: title, action: #selector(selectDesktopSection(_:)), keyEquivalent: shortcut)
            item.keyEquivalentModifierMask = [.command]
            item.target = self
            item.representedObject = section
            viewMenu.addItem(item)
        }
        viewMenu.addItem(.separator())
        let sidebarItem = NSMenuItem(title: "Hide Sidebar", action: #selector(toggleSidebar), keyEquivalent: "s")
        sidebarItem.keyEquivalentModifierMask = [.command, .option]
        sidebarItem.target = self
        sidebarItem.identifier = NSUserInterfaceItemIdentifier("Scythe.ToggleSidebar")
        viewMenu.addItem(sidebarItem)
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "Zoom In", action: #selector(zoomIn), keyEquivalent: "=")
        viewMenu.addItem(withTitle: "Zoom Out", action: #selector(zoomOut), keyEquivalent: "-")
        viewMenu.addItem(withTitle: "Actual Size", action: #selector(resetZoom), keyEquivalent: "0")
        viewMenu.addItem(.separator())
        let fullScreenItem = NSMenuItem(
            title: "Enter Full Screen",
            action: #selector(NSWindow.toggleFullScreen(_:)),
            keyEquivalent: "f"
        )
        fullScreenItem.keyEquivalentModifierMask = [.control, .command]
        fullScreenItem.identifier = NSUserInterfaceItemIdentifier("Scythe.ToggleFullScreen")
        viewMenu.addItem(fullScreenItem)
        viewMenu.delegate = self
        viewItem.submenu = viewMenu
        mainMenu.addItem(viewItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(
            withTitle: "Minimize",
            action: #selector(NSWindow.performMiniaturize(_:)),
            keyEquivalent: "m"
        )
        windowMenu.addItem(
            withTitle: "Zoom",
            action: #selector(NSWindow.performZoom(_:)),
            keyEquivalent: ""
        )
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "Open Scythe Window", action: #selector(showDesktop), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(
            withTitle: "Bring All to Front",
            action: #selector(NSApplication.arrangeInFront(_:)),
            keyEquivalent: ""
        )
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)
        NSApp.windowsMenu = windowMenu

        let helpItem = NSMenuItem()
        let helpMenu = NSMenu(title: "Help")
        helpMenu.addItem(withTitle: "Scythe Help", action: #selector(openHelp), keyEquivalent: "")
        helpItem.submenu = helpMenu
        mainMenu.addItem(helpItem)
        NSApp.helpMenu = helpMenu

        NSApp.mainMenu = mainMenu
    }
}
