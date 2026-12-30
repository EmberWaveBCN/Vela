//
//  WallsFlowAmbientAudio.swift
//  Vela
//
//  Zero-bloat procedural ambient soundscape mixer powered by AVAudioEngine.
//  Synthesizes rain, ocean waves, white noise, pink noise, and brown noise
//  locally with independent per-channel volumes and zero external audio files.
//

import AudioToolbox
import AVFoundation
import CoreAudio
import Foundation
import Observation

public enum WallsFlowSoundChannel: String, CaseIterable, Identifiable, Sendable {
    case rain
    case ocean
    case whiteNoise
    case pinkNoise
    case brownNoise

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .rain: return "雨声"
        case .ocean: return "海浪"
        case .whiteNoise: return "白噪音"
        case .pinkNoise: return "粉红噪音"
        case .brownNoise: return "褐噪音"
        }
    }

    public var symbolName: String {
        switch self {
        case .rain: return "cloud.rain.fill"
        case .ocean: return "water.waves"
        case .whiteNoise: return "waveform"
        case .pinkNoise: return "wind"
        case .brownNoise: return "flame.fill"
        }
    }
}

/// Thread-safe parameter snapshot read by the real-time audio render callback.
private final class AmbientAudioParams: @unchecked Sendable {
    private let lock = NSLock()
    private var gains: [Float] = [0.45, 0.0, 0.0, 0.0, 0.0]

    func setGain(_ value: Float, at index: Int) {
        lock.lock()
        gains[index] = max(0, min(1, value))
        lock.unlock()
    }

    func snapshot() -> (Float, Float, Float, Float, Float) {
        lock.lock()
        let result = (gains[0], gains[1], gains[2], gains[3], gains[4])
        lock.unlock()
        return result
    }
}

/// Real-time audio-thread DSP state isolated inside a reference box so the
/// `@Sendable` AVAudioSourceNode render block captures no mutable locals.
private final class AmbientNoiseDSP: @unchecked Sendable {
    var rngState: UInt64 = 0x9E3779B97F4A7C15
    var b0: Float = 0
    var b1: Float = 0
    var b2: Float = 0
    var b3: Float = 0
    var b4: Float = 0
    var b5: Float = 0
    var b6: Float = 0
    var brownState: Float = 0
    var oceanLP: Float = 0
    var rainHP: Float = 0
    var rainPrev: Float = 0
    var sampleCounter: UInt64 = 0

    func renderSample(
        gains: (Float, Float, Float, Float, Float),
        invSampleRate: Double
    ) -> Float {
        let (gRain, gOcean, gWhite, gPink, gBrown) = gains

        // Fast xorshift64* PRNG
        rngState ^= rngState >> 12
        rngState ^= rngState << 25
        rngState ^= rngState >> 27
        let raw = rngState &* 2685821657736338717
        let white = (Float(Int32(truncatingIfNeeded: raw >> 32)) / Float(Int32.max)) * 0.28

        // Pink noise (Paul Kellet filter)
        b0 = 0.99886 * b0 + white * 0.0555179
        b1 = 0.99332 * b1 + white * 0.0750759
        b2 = 0.96900 * b2 + white * 0.1538520
        b3 = 0.86650 * b3 + white * 0.3104856
        b4 = 0.55000 * b4 + white * 0.5329522
        b5 = -0.7616 * b5 - white * 0.0168980
        let pink = (b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362) * 0.14
        b6 = white * 0.115926

        // Brown noise
        brownState = max(-1.0, min(1.0, (brownState + white * 0.08) * 0.996))
        let brown = brownState * 0.55

        // Rain: gentle high-shelf hiss + occasional soft droplets
        rainHP = 0.82 * (rainHP + pink - rainPrev)
        rainPrev = pink
        let drop = ((raw & 0x3FF) == 0) ? (white * 0.85) : 0
        let rain = (pink * 0.65 + rainHP * 0.55 + drop) * 0.95

        // Ocean: slow breathing swell modulating warm low-pass surf
        let sec = Double(sampleCounter) * invSampleRate
        let swell = Float(0.32 + 0.68 * pow(0.5 + 0.5 * sin(sec * 0.62), 1.8))
        oceanLP = oceanLP * 0.94 + (pink + brown * 0.45) * 0.06
        let ocean = oceanLP * swell * 1.8

        sampleCounter &+= 1
        return max(
            -0.85,
            min(
                0.85,
                rain * gRain
                    + ocean * gOcean
                    + white * gWhite * 0.55
                    + pink * gPink * 0.9
                    + brown * gBrown * 0.95
            )
        )
    }
}

@MainActor
@Observable
public final class WallsFlowAmbientAudio {
    public static let shared = WallsFlowAmbientAudio()

    public private(set) var isPlaying = false
    public var rainVolume: Double = 0.45 { didSet { syncParams() } }
    public var oceanVolume: Double = 0.0 { didSet { syncParams() } }
    public var whiteVolume: Double = 0.0 { didSet { syncParams() } }
    public var pinkVolume: Double = 0.0 { didSet { syncParams() } }
    public var brownVolume: Double = 0.0 { didSet { syncParams() } }

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var sourceNode: AVAudioSourceNode?
    @ObservationIgnored private let params = AmbientAudioParams()

    public init() {
        syncParams()
    }

    public func volume(for channel: WallsFlowSoundChannel) -> Double {
        switch channel {
        case .rain: return rainVolume
        case .ocean: return oceanVolume
        case .whiteNoise: return whiteVolume
        case .pinkNoise: return pinkVolume
        case .brownNoise: return brownVolume
        }
    }

    public func setVolume(_ value: Double, for channel: WallsFlowSoundChannel) {
        let clamped = max(0, min(1, value))
        switch channel {
        case .rain: rainVolume = clamped
        case .ocean: oceanVolume = clamped
        case .whiteNoise: whiteVolume = clamped
        case .pinkNoise: pinkVolume = clamped
        case .brownNoise: brownVolume = clamped
        }
    }

    public var hasActiveVolume: Bool {
        rainVolume > 0.01 || oceanVolume > 0.01 || whiteVolume > 0.01 || pinkVolume > 0.01 || brownVolume > 0.01
    }

    public func togglePlay() {
        if isPlaying {
            stop()
        } else {
            if !hasActiveVolume {
                rainVolume = 0.45
            }
            start()
        }
    }

    public func start() {
        guard !isPlaying else { return }
        syncParams()

        #if !targetEnvironment(macCatalyst)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        #endif

        let audioEngine = AVAudioEngine()
        let outputFormat = audioEngine.outputNode.outputFormat(forBus: 0)
        let sampleRate = outputFormat.sampleRate > 0 ? outputFormat.sampleRate : 44_100
        let renderFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!

        let sharedParams = self.params
        let dsp = AmbientNoiseDSP()
        let invSampleRate = 1.0 / sampleRate

        let node = AVAudioSourceNode(format: renderFormat) { _, _, frameCount, audioBufferList -> OSStatus in
            let gains = sharedParams.snapshot()
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)

            for frame in 0..<Int(frameCount) {
                let mix = dsp.renderSample(gains: gains, invSampleRate: invSampleRate)
                for buffer in abl {
                    guard let ptr = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                    ptr[frame] = mix
                }
            }
            return noErr
        }

        audioEngine.attach(node)
        audioEngine.connect(node, to: audioEngine.mainMixerNode, format: renderFormat)
        do {
            try audioEngine.start()
            self.engine = audioEngine
            self.sourceNode = node
            self.isPlaying = true
        } catch {
            audioEngine.stop()
            self.isPlaying = false
        }
    }

    public func stop() {
        engine?.stop()
        if let node = sourceNode {
            engine?.detach(node)
        }
        sourceNode = nil
        engine = nil
        isPlaying = false
    }

    private func syncParams() {
        params.setGain(Float(rainVolume), at: 0)
        params.setGain(Float(oceanVolume), at: 1)
        params.setGain(Float(whiteVolume), at: 2)
        params.setGain(Float(pinkVolume), at: 3)
        params.setGain(Float(brownVolume), at: 4)
        if isPlaying && !hasActiveVolume {
            stop()
        }
    }
}
