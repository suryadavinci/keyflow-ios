import Foundation
#if canImport(CoreMIDI)
import CoreMIDI
#endif

/// USB and BLE MIDI keyboard input via Core MIDI.
@MainActor
public final class MIDIInputManager: ObservableObject {
    public enum ConnectionState: String, Sendable {
        case disconnected
        case connected
        case unavailable
    }

    @Published public private(set) var state: ConnectionState = .disconnected
    @Published public private(set) var connectedDeviceName: String?
    @Published public private(set) var activeNotes: Set<Int> = []
    @Published public private(set) var sustainPedalDown = false

    public var onNoteEvent: ((NoteEvent) -> Void)?

    public var hasConnectedSource: Bool {
        #if canImport(CoreMIDI)
        return connectedSourceCount > 0
        #else
        return false
        #endif
    }

    #if canImport(CoreMIDI)
    private var client = MIDIClientRef()
    private var inputPort = MIDIPortRef()
    private var sustainPedalDownInternal = false
    private var deferredNoteOffs: Set<Int> = []
    private var connectedSourceCount = 0
    #endif

    private var noteStartTimes: [Int: TimeInterval] = [:]

    public init() {}

    public func start() {
        #if canImport(CoreMIDI)
        guard MIDIClientCreate("KeyFlow" as CFString, nil, nil, &client) == noErr else {
            state = .unavailable
            return
        }

        let refCon = Unmanaged.passUnretained(self).toOpaque()
        guard MIDIInputPortCreateWithProtocol(
            client,
            "KeyFlow Input" as CFString,
            ._1_0,
            &inputPort,
            { eventList, srcConnRefCon in
                guard let srcConnRefCon else { return }
                let manager = Unmanaged<MIDIInputManager>.fromOpaque(srcConnRefCon).takeUnretainedValue()
                Task { @MainActor in
                    manager.handleMIDIEventList(eventList)
                }
            }
        ) == noErr else {
            state = .unavailable
            return
        }

        connectAllSources(refCon: refCon)
        state = connectedSourceCount > 0 ? .connected : .disconnected
        #else
        state = .unavailable
        #endif
    }

    public func stop() {
        #if canImport(CoreMIDI)
        if inputPort != 0 {
            MIDIPortDispose(inputPort)
            inputPort = 0
        }
        if client != 0 {
            MIDIClientDispose(client)
            client = 0
        }
        deferredNoteOffs = []
        #endif
        activeNotes = []
        sustainPedalDown = false
        state = .disconnected
        connectedDeviceName = nil
    }

    #if canImport(CoreMIDI)
    private func connectAllSources(refCon: UnsafeMutableRawPointer) {
        connectedSourceCount = 0
        let sourceCount = MIDIGetNumberOfSources()
        for i in 0..<sourceCount {
            let source = MIDIGetSource(i)
            let status = MIDIPortConnectSource(inputPort, source, refCon)
            if status == noErr {
                connectedSourceCount += 1
                if let name = getDeviceName(source) {
                    connectedDeviceName = name
                }
            }
        }
    }

    private func getDeviceName(_ endpoint: MIDIEndpointRef) -> String? {
        var param: Unmanaged<CFString>?
        let status = MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &param)
        guard status == noErr, let param else { return nil }
        return param.takeRetainedValue() as String
    }

    private func handleMIDIEventList(_ eventList: UnsafePointer<MIDIEventList>) {
        let timestamp = CFAbsoluteTimeGetCurrent()
        var packet = eventList.pointee.packet

        for _ in 0..<eventList.pointee.numPackets {
            let wordCount = Int(packet.wordCount)
            withUnsafePointer(to: packet.words) { wordsPtr in
                let words = UnsafeRawPointer(wordsPtr).assumingMemoryBound(to: UInt32.self)
                for wordIndex in 0..<wordCount {
                    let word = words[wordIndex]
                    guard word != 0 else { continue }
                    // MIDI 1.0 channel voice UMP: message type 0x2 in top nibble.
                    let messageType = (word & 0xF000_0000) >> 28
                    guard messageType == 0x2 else { continue }
                    let status = UInt8((word & 0x00FF_0000) >> 16)
                    let data1 = UInt8((word & 0x0000_FF00) >> 8)
                    let data2 = UInt8(word & 0x0000_00FF)
                    parseMIDIMessage(bytes: [status, data1, data2], timestamp: timestamp)
                }
            }
            packet = MIDIEventPacketNext(&packet).pointee
        }
    }

    private func parseMIDIMessage(bytes: [UInt8], timestamp: TimeInterval) {
        guard bytes.count >= 1 else { return }
        let status = bytes[0]

        switch status & 0xF0 {
        case 0x90: // Note on
            guard bytes.count >= 3 else { return }
            let pitch = Int(bytes[1])
            let velocity = Float(bytes[2]) / 127.0
            if bytes[2] > 0 {
                noteStartTimes[pitch] = timestamp
                activeNotes.insert(pitch)
                emit(pitch: pitch, velocity: velocity, phase: .attack, timestamp: timestamp)
            } else {
                handleNoteOff(pitch: pitch, timestamp: timestamp)
            }
        case 0x80: // Note off
            guard bytes.count >= 2 else { return }
            handleNoteOff(pitch: Int(bytes[1]), timestamp: timestamp)
        case 0xB0: // Control change
            guard bytes.count >= 3 else { return }
            if bytes[1] == 64 { // Sustain pedal
                let wasDown = sustainPedalDownInternal
                sustainPedalDownInternal = bytes[2] >= 64
                sustainPedalDown = sustainPedalDownInternal
                if wasDown && !sustainPedalDownInternal {
                    flushDeferredNoteOffs(timestamp: timestamp)
                }
            }
        default:
            break
        }
    }

    private func handleNoteOff(pitch: Int, timestamp: TimeInterval) {
        if sustainPedalDownInternal {
            deferredNoteOffs.insert(pitch)
            return
        }
        activeNotes.remove(pitch)
        let startTime = noteStartTimes.removeValue(forKey: pitch) ?? timestamp
        emit(pitch: pitch, velocity: 0, phase: .release, timestamp: timestamp, startTime: startTime)
    }

    private func flushDeferredNoteOffs(timestamp: TimeInterval) {
        let pitches = deferredNoteOffs
        deferredNoteOffs.removeAll()
        for pitch in pitches {
            activeNotes.remove(pitch)
            let startTime = noteStartTimes.removeValue(forKey: pitch) ?? timestamp
            emit(pitch: pitch, velocity: 0, phase: .release, timestamp: timestamp, startTime: startTime)
        }
    }

    private func emit(pitch: Int, velocity: Float, phase: NotePhase, timestamp: TimeInterval, startTime: TimeInterval? = nil) {
        let event = NoteEvent(
            pitch: pitch,
            velocity: velocity,
            timestamp: phase == .release ? timestamp : (startTime ?? timestamp),
            phase: phase,
            source: .midi,
            confidence: 1.0
        )
        onNoteEvent?(event)
    }
    #endif
}
