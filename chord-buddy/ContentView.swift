//
//  ContentView.swift
//  chord-buddy
//
//  Created by 梁伯豪 on 2025/8/1.
//

import SwiftUI
import CoreMIDI

// A class to hold the state of the MIDI notes being played.
class MIDIState: ObservableObject {
    @Published var pressedNotes: Set<UInt8> = [] {
        didSet {
            updateChordName()
        }
    }
    @Published var chordName: String = "---"
    @Published var backgroundOpacity: Double = UserDefaults.standard.double(forKey: "backgroundOpacity") {
        didSet {
            UserDefaults.standard.set(backgroundOpacity, forKey: "backgroundOpacity")
        }
    }

    init() {
        if UserDefaults.standard.object(forKey: "backgroundOpacity") == nil {
            backgroundOpacity = 0.2
        }
    }

    private func updateChordName() {
        self.chordName = ChordIdentifier.identifyChord(notes: self.pressedNotes)
    }
}

// The main class to manage MIDI interactions.
class MIDIManager {
    private var midiClient = MIDIClientRef()
    private var inputPort = MIDIPortRef()
    private var midiState: MIDIState
    var midiSources: [MIDIEndpointRef] = []
    @Published var connectedSource: MIDIEndpointRef? {
        didSet {
            if let source = connectedSource {
                let sourceID = getUniqueID(for: source)
                UserDefaults.standard.set(sourceID, forKey: "connectedSourceID")
            }
        }
    }

    init(midiState: MIDIState) {
        self.midiState = midiState
        setupMIDI()
    }

    deinit {
        MIDIClientDispose(midiClient)
    }

    // The callback function that receives MIDI messages.
    private let midiReadProc: MIDIReadProc = { (packetList, readProcRefCon, srcConnRefCon) in
        guard let refCon = readProcRefCon else { return }
        let manager = Unmanaged<MIDIManager>.fromOpaque(refCon).takeUnretainedValue()

        var packet = packetList.pointee.packet
        for _ in 0..<packetList.pointee.numPackets {
            let bytes = withUnsafeBytes(of: &packet.data) { Array($0) }
            if bytes.count >= 3 {
                let status = bytes[0]
                let note = bytes[1]
                let velocity = bytes[2]

                // Note On event
                if status & 0xF0 == 0x90 && velocity > 0 {
                    DispatchQueue.main.async {
                        manager.midiState.pressedNotes.insert(note)
                    }
                }
                // Note Off event
                else if status & 0xF0 == 0x80 || (status & 0xF0 == 0x90 && velocity == 0) {
                    DispatchQueue.main.async {
                        manager.midiState.pressedNotes.remove(note)
                    }
                }
            }
            packet = MIDIPacketNext(&packet).pointee
        }
    }

    func setupMIDI() {
        guard MIDIClientCreate("ChordBuddyMIDIClient" as CFString, nil, nil, &midiClient) == noErr else {
            print("Error creating MIDI client.")
            return
        }

        guard MIDIInputPortCreate(midiClient, "ChordBuddyInputPort" as CFString, midiReadProc, Unmanaged.passUnretained(self).toOpaque(), &inputPort) == noErr else {
            print("Error creating MIDI input port.")
            return
        }

        let sourceCount = MIDIGetNumberOfSources()
        print("Found \(sourceCount) MIDI sources.")
        for i in 0..<sourceCount {
            let source = MIDIGetSource(i)
            midiSources.append(source)
        }
        
        let savedSourceID = UserDefaults.standard.integer(forKey: "connectedSourceID")
        if let sourceToConnect = midiSources.first(where: { getUniqueID(for: $0) == savedSourceID }) {
            connect(to: sourceToConnect)
        } else if let firstSource = midiSources.first {
            connect(to: firstSource)
        }
    }
    
    func connect(to source: MIDIEndpointRef) {
        if let connected = connectedSource {
            MIDIPortDisconnectSource(inputPort, connected)
        }
        
        if MIDIPortConnectSource(inputPort, source, nil) == noErr {
            connectedSource = source
            print("Successfully connected to MIDI source.")
        } else {
            print("Error connecting to MIDI source.")
        }
    }
    
    private func getUniqueID(for endpoint: MIDIEndpointRef) -> Int32 {
        var property: Int32 = 0
        let result = MIDIObjectGetIntegerProperty(endpoint, kMIDIPropertyUniqueID, &property)
        if result == noErr {
            return property
        } else {
            return 0
        }
    }
}

// A class to identify chords from a set of MIDI notes.
class ChordIdentifier {
    static let noteNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    // Chord formulas: Intervals from the root note (in semitones)
    static let chordFormulas: [String: [Int]] = [
        "Major": [0, 4, 7],
        "Minor": [0, 3, 7],
        "Diminished": [0, 3, 6],
        "Augmented": [0, 4, 8],
        "Major 7th": [0, 4, 7, 11],
        "Minor 7th": [0, 3, 7, 10],
        "Dominant 7th": [0, 4, 7, 10],
        "Diminished 7th": [0, 3, 6, 9],
        "Half-Diminished 7th": [0, 3, 6, 10],
        "Major 6th": [0, 4, 7, 9],
        "Minor 6th": [0, 3, 7, 9],
        "Sus2": [0, 2, 7],
        "Sus4": [0, 5, 7],
        "Dominant 7th Sus4": [0, 5, 7, 10],
        "Major 9th": [0, 4, 7, 11, 14],
        "Minor 9th": [0, 3, 7, 10, 14],
        "Dominant 9th": [0, 4, 7, 10, 14],
    ]

    static func identifyChord(notes: Set<UInt8>) -> String {
        if notes.isEmpty {
            return "---"
        }

        if notes.count == 1 {
            return "\(noteNames[Int(notes.first! % 12)])"
        }
        
        if notes.count == 2 {
             let sortedNotes = notes.sorted()
             let note1 = noteNames[Int(sortedNotes[0] % 12)]
             let note2 = noteNames[Int(sortedNotes[1] % 12)]
             return "\(note1), \(note2)"
        }

        let uniqueNotes = Array(Set(notes.map { Int($0 % 12) })).sorted()

        // Iterate through each note as a potential root
        for i in 0..<uniqueNotes.count {
            let rootNote = uniqueNotes[i]
            
            // Create intervals relative to the potential root
            let intervals = uniqueNotes.map { ($0 - rootNote + 12) % 12 }.sorted()
            
            // Check against chord formulas
            for (chordName, formula) in chordFormulas {
                if Set(intervals) == Set(formula) {
                    let rootNoteName = noteNames[rootNote]
                    let bassNoteVal = notes.sorted().first!
                    let bassNoteName = noteNames[Int(bassNoteVal % 12)]
                    
                    if rootNoteName == bassNoteName {
                        return "\(rootNoteName) \(chordName)"
                    } else {
                        // Handle inversions
                        return "\(rootNoteName) \(chordName) / \(bassNoteName)"
                    }
                }
            }
        }
        
        // If no chord is identified, return the root note
        let bassNoteVal = notes.sorted().first!
        let bassNoteName = noteNames[Int(bassNoteVal % 12)]
        return "\(bassNoteName)..."
    }
}


struct ContentView: View {
    @EnvironmentObject var midiState: MIDIState

    var body: some View {
        Text(midiState.chordName)
            .font(.system(size: 50, weight: .bold, design: .rounded))
            .foregroundColor(.white)
            .frame(width: 300, height: 80, alignment: .center)
            .background(Color.black.opacity(midiState.backgroundOpacity))
            .cornerRadius(15)
            .shadow(radius: 10)
    }
}

struct SettingsView: View {
    @EnvironmentObject var midiState: MIDIState
    @State private var selectedDeviceID: Int32 = 0
    
    private var midiManager: MIDIManager? = (NSApplication.shared.delegate as? AppDelegate)?.midiManager

    var body: some View {
        Form {
            Section(header: Text("Display")) {
                Slider(value: $midiState.backgroundOpacity, in: 0...1, step: 0.1) {
                    Text("Opacity")
                }
            }
            
            Section(header: Text("MIDI Input")) {
                Picker("Device", selection: $selectedDeviceID) {
                    if let sources = midiManager?.midiSources {
                        ForEach(sources, id: \.self) { source in
                            Text(getDisplayName(for: source)).tag(getUniqueID(for: source))
                        }
                    } else {
                        Text("No MIDI devices found").tag(0)
                    }
                }
                .onChange(of: selectedDeviceID) { newDeviceID in
                    if let device = midiManager?.midiSources.first(where: { getUniqueID(for: $0) == newDeviceID }) {
                        midiManager?.connect(to: device)
                    }
                }
            }
            
            Section {
                Button("Quit App") {
                    (NSApplication.shared.delegate as? AppDelegate)?.quitApp()
                }
            }
        }
        .padding()
        .frame(width: 350)
        .onAppear {
            self.selectedDeviceID = getUniqueID(for: midiManager?.connectedSource)
        }
    }
    
    private func getDisplayName(for endpoint: MIDIEndpointRef?) -> String {
        guard let endpoint = endpoint else { return "Unknown Device" }
        var property: Unmanaged<CFString>?
        let result = MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &property)
        if result == noErr, let displayName = property?.takeRetainedValue() {
            return displayName as String
        } else {
            return "Unknown Device"
        }
    }
    
    private func getUniqueID(for endpoint: MIDIEndpointRef?) -> Int32 {
        guard let endpoint = endpoint else { return 0 }
        var property: Int32 = 0
        let result = MIDIObjectGetIntegerProperty(endpoint, kMIDIPropertyUniqueID, &property)
        if result == noErr {
            return property
        } else {
            return 0
        }
    }
}



#Preview {
    ContentView().environmentObject(MIDIState())
}