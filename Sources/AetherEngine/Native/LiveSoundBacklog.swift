// Modified for VoxaTV on 2026-12-27. See UPSTREAM.md and LICENSE.
import Foundation
import AetherLibavcodec

/// The recent past of every audio track of a direct live or forward-only movie session, kept for an in-place switch.
///
/// AE#1100 switches a ring-fed live session's audio in place because the ring stores every track.
/// A live session without a ring (no `dvrWindowSeconds`, no `liveEdgeCushionSeconds`) reads through
/// `DirectLiveAudioReadAhead`: the read loop already receives every track of the source and decodes
/// one, but it has read seconds of audio past the clock, up to `starvedVideoAudioCeilingSeconds`. Without
/// the recent past of the other tracks, a new track could only start that far ahead of the playhead.
/// So the loop keeps the last few seconds of each track here, and a switch starts the new track just
/// past the clock. The playing track is kept too: a switch flushes what was queued of it, and a viewer
/// who switches straight back needs it again. Demux thread only.
final class LiveSoundBacklog {
    /// Longer than the longest audio lead the read loop builds over the clock: after a source stall it reads on
    /// for starved video until the audio is 12 s ahead (AE#1145).
    static let windowSeconds = max(AudioLookaheadPolicy.targetLeadSeconds,
                                   SoftwarePlaybackHost.starvedVideoAudioCeilingSeconds) + 4
    /// How far past the clock the new track starts. Its first buffer has to reach the renderer before
    /// its time, or the renderer drops it as late.
    static let switchLeadSeconds = 0.25

    /// A longer step between two packets of a track is a seam in its timestamps. What was kept before it is
    /// on another timeline, and one packet stamped far ahead would hold every later one, so it goes.
    static let largestStepSeconds = 2.0

    // PTS alone cannot limit memory on a stalled clock or many audio tracks.
    // The global FIFO and each track share one node per retained packet.
    // Unlinking a track head from either end or the middle of the global
    // queue takes constant time, even during pressure or timestamp resets.
    private static let byteLimit = 8 * 1024 * 1024
    private static let packetLimit = 8192
    private final class Entry {
        let stream: Int32
        let seconds: Double
        let packet: UnsafeMutablePointer<AVPacket>
        let bytes: Int
        weak var previous: Entry?
        var next: Entry?
        var nextOnTrack: Entry?

        init(stream: Int32, seconds: Double, packet: UnsafeMutablePointer<AVPacket>, bytes: Int) {
            self.stream = stream
            self.seconds = seconds
            self.packet = packet
            self.bytes = bytes
        }

        deinit {
            var owned: UnsafeMutablePointer<AVPacket>? = packet
            av_packet_free(&owned)
        }
    }

    private var tracks: [Int32: (first: Entry, last: Entry)] = [:]
    private var oldest: Entry?
    private var newest: Entry?
    private var bytes = 0
    private(set) var count = 0

    deinit { clear() }

    /// Keeps a reference to `packet` (the caller still owns `packet`) and lets go of what has fallen
    /// out of the window on that track. `seconds` is the packet's time on the session's timeline and
    /// `offsetTicks` the fold between that timeline and the source's (`LiveTimelineFold`): the kept packet
    /// is moved by it, since a switch decodes it as it is.
    func keep(_ packet: UnsafeMutablePointer<AVPacket>, stream: Int32, seconds: Double, offsetTicks: Int64? = 0) {
        guard seconds.isFinite else { return }
        let reset = tracks[stream].map { abs(seconds - $0.last.seconds) > Self.largestStepSeconds } ?? false
        let floor = seconds - Self.windowSeconds
        while let first = tracks[stream]?.first, reset || first.seconds < floor { removeTrackHead(first) }

        // Account for backing storage, headers and side data before cloning.
        let cost = DirectLiveAudioReadAhead.packetBytes(packet)
        guard cost > 0, cost <= Self.byteLimit else { return }
        while let first = oldest, count >= Self.packetLimit || bytes > Self.byteLimit - cost {
            removeTrackHead(first)
        }
        guard let copy = av_packet_clone(packet) else { return }
        if offsetTicks != 0 {
            copy.pointee.pts = SourceTimestampBounds.shifted(copy.pointee.pts, back: offsetTicks)
            copy.pointee.dts = SourceTimestampBounds.shifted(copy.pointee.dts, back: offsetTicks)
        }
        let entry = Entry(stream: stream, seconds: seconds, packet: copy, bytes: cost)
        entry.previous = newest
        newest?.next = entry
        newest = entry
        if oldest == nil { oldest = entry }
        if let track = tracks[stream] {
            track.last.nextOnTrack = entry
            tracks[stream] = (track.first, entry)
        } else {
            tracks[stream] = (entry, entry)
        }
        bytes += cost
        count += 1
    }

    /// References to the packets of `stream` from `seconds` on, oldest first. The caller frees them.
    func packets(of stream: Int32, from seconds: Double) -> [UnsafeMutablePointer<AVPacket>] {
        var result = [UnsafeMutablePointer<AVPacket>]()
        var next = tracks[stream]?.first
        while let entry = next {
            if entry.seconds >= seconds, let copy = av_packet_clone(entry.packet) { result.append(copy) }
            next = entry.nextOnTrack
        }
        return result
    }

    func clear() {
        while let first = oldest { removeTrackHead(first) }
    }

    // The oldest entry overall is also the first entry of its track.
    private func removeTrackHead(_ entry: Entry) {
        if let following = entry.nextOnTrack {
            tracks[entry.stream]?.first = following
        } else {
            tracks.removeValue(forKey: entry.stream)
        }
        if let previous = entry.previous { previous.next = entry.next } else { oldest = entry.next }
        if let next = entry.next { next.previous = entry.previous } else { newest = entry.previous }
        entry.next = nil
        entry.nextOnTrack = nil
        bytes -= entry.bytes
        count -= 1
    }
}
