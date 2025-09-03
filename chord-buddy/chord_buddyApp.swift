//
//  chord_buddyApp.swift
//  chord-buddy
//
//  Created by 梁伯豪 on 2025/8/1.
//

import SwiftUI

@main
struct chord_buddyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            SettingsView().environmentObject(appDelegate.midiState)
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var midiManager: MIDIManager?
    let midiState = MIDIState()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Create the main window.
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 120),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        // Configure the window to be always on top and transparent.
        window.isOpaque = false
        window.backgroundColor = NSColor.clear
        window.level = .floating
        window.collectionBehavior = .canJoinAllSpaces
        window.isMovableByWindowBackground = true

        // Set the content view.
        let contentView = ContentView().environmentObject(midiState)
        window.contentView = NSHostingView(rootView: contentView)

        // Show the window.
        window.makeKeyAndOrderFront(nil)

        // Start MIDI manager
        midiManager = MIDIManager(midiState: midiState)
    }
    
    @objc func quitApp() {
        NSApplication.shared.terminate(self)
    }
}