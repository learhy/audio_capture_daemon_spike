import Foundation
import AppKit
import AVFoundation

_ = NSApplication.shared
NSApp.setActivationPolicy(.regular)
NSApp.activate(ignoringOtherApps: true)

var seconds: Double = 5.0
var frequency: Double = 440.0
var amplitude: Double = 0.2

var i = 1
let args = CommandLine.arguments
while i < args.count {
    switch args[i] {
    case "--run-for-seconds":
        if i + 1 < args.count, let v = Double(args[i + 1]), v > 0 {
            seconds = v
        }
        i += 2
    case "--frequency":
        if i + 1 < args.count, let v = Double(args[i + 1]), v > 0 {
            frequency = v
        }
        i += 2
    case "--amplitude":
        if i + 1 < args.count, let v = Double(args[i + 1]), v >= 0 {
            amplitude = v
        }
        i += 2
    default:
        i += 1
    }
}

let engine = AVAudioEngine()
let player = AVAudioPlayerNode()
engine.attach(player)

let sr: Double = 48_000
guard let fmt = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2) else {
    fputs("Failed to create AVAudioFormat\n", stderr)
    Foundation.exit(1)
}

engine.connect(player, to: engine.mainMixerNode, format: fmt)

let totalFrames = AVAudioFrameCount(sr * seconds)
guard let buffer = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: totalFrames) else {
    fputs("Failed to create AVAudioPCMBuffer\n", stderr)
    Foundation.exit(1)
}
buffer.frameLength = totalFrames

// Fill with a stereo sine wave.
let twoPi = 2.0 * Double.pi
let step = twoPi * frequency / sr

guard let ch0 = buffer.floatChannelData?[0], let ch1 = buffer.floatChannelData?[1] else {
    fputs("Missing floatChannelData\n", stderr)
    Foundation.exit(1)
}

for n in 0..<Int(totalFrames) {
    let sample = Float(amplitude * sin(Double(n) * step))
    ch0[n] = sample
    ch1[n] = sample
}

do {
    try engine.start()
} catch {
    fputs("Audio engine start failed: \(error.localizedDescription)\n", stderr)
    Foundation.exit(1)
}

player.play()
player.scheduleBuffer(buffer, at: nil, options: [])

// Keep the runloop alive until playback should be complete, then exit.
let runUntil = Date().addingTimeInterval(seconds + 0.25)
while Date() < runUntil {
    RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.1))
}

player.stop()
engine.stop()
Foundation.exit(0)
