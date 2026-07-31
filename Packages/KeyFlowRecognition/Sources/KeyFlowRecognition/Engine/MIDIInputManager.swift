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

    #if canImport(CoreMIDI)
    private var client = MIDIClientRef()
    private var inputPort = MIDIPortRef()
    private var sustainPedalDownInternal = false
    private var deferredNoteOffs: Set<Int> = []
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
            { packets, refCon, _ in
                guard let refCon else { return }
                let manager = Unmanaged<MIDIInputManager>.fromOpaque(refCon).takeUnretainedValue()
                Task { @MainActor in
                    manager.handleMIDIPackets(packets)
                }
            }
        ) == noErr else {
            state = .unavailable
            return
        }

        connectAllSources()
        state = .connected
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
        #endif
        activeNotes = []
        sustainPedalDown = false
        deferredNoteOffs = []
        state = .disconnected
        connectedDeviceName = nil
    }

    #if canImport(CoreMIDI)
    private func connectAllSources() {
        let sourceCount = MIDIGetNumberOfSources()
        for i in 0..<sourceCount {
            let source = MIDIGetSource(i)
            MIDIPortConnectSource(inputPort, source, nil)
            if let name = getDeviceName(source) {
                connectedDeviceName = name
            }
        }
    }

    private func getDeviceName(_ endpoint: MIDIEndpointRef) -> String? {
        var param: Unmanaged<CFString>?
        let status = MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &param)
        guard status == noErr, let param else { return nil }
        return param.takeRetainedValue() as String
    }

    private func handleMIDIPackets(_ packetList: UnsafePointer<MIDIPacketList>) {
        let timestamp = CFAbsoluteTimeGetCurrent()
        var packet = packetList.pointee.packet

        for _ in 0..<packetList.pointee.numPackets {
            let bytes = Mirror(reflecting: packet.data).children.map { $0.value as? UInt8 ?? 0 }
            parseMIDIMessage(bytes: bytes, timestamp: timestamp)
            packet = MIDIPacketNext(&packet).pointee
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
