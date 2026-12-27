// Modified for VoxaTV on 2026-12-27. See UPSTREAM.md and LICENSE.
// VoxaTV addition to AetherEngine 7.87.0. The regular speech tap downmixes to
// mono and may drop data. Manual sync needs the actual multichannel soundtrack.
import Foundation
import CoreMedia
import AetherLibavcodec

extension AetherEngine {
    /// Only the engine's own clear multiplexed fragments are eligible. Never
    /// start a second connection, change the producer's target or request a seek.
    @MainActor
    public func makeLoopbackPCM() -> LoopbackPCM? {
        guard videoRoute == .loopback, let session = nativeVideoSession,
              session.audioPipelineDescription != nil,
              let cache = session.cache, let provider = session.provider else { return nil }
        return LoopbackPCM(anchor: { [weak provider] seconds in
            provider?.sequentialSegmentIndex(forPlaylistTime: seconds)
                ?? provider?.segmentIndex(forPlaylistTime: seconds)
        }, fragment: { [weak cache] index in
            guard let cache else { return .pending }
            guard let data = cache.peek(index: index) else {
                return index < cache.highestStoredIndex ? .evicted : .pending
            }
            guard let header = cache.initData(versionID: cache.initVersionID(forSegment: index)) else {
                return .pending
            }
            return .ready(header, data)
        })
    }
}

/// One optional, pull-driven decoder per mounted AVPlayerItem. Only a
/// capability probe at default sync. The queue owns the demuxer and cursor. The
/// lock only protects the hand-off FIFO and seek generation, never a decode.
public final class LoopbackPCM: @unchecked Sendable {
    fileprivate enum Fragment { case pending, evicted, ready(Data, Data) }
    private let anchor: @Sendable (Double) -> Int?
    private let fragment: @Sendable (Int) -> Fragment
    private let worker = DispatchQueue(label: "app.voxatv.loopback-pcm", qos: .userInitiated)
    private let lock = NSLock()
    private var buffers = [CMSampleBuffer]()
    private var queuedBytes = 0
    private var running = false
    private var generation: UInt64 = 0
    private var index: Int?
    private var cursor: Cursor?

    fileprivate init(anchor: @escaping @Sendable (Double) -> Int?,
                     fragment: @escaping @Sendable (Int) -> Fragment) {
        self.anchor = anchor
        self.fragment = fragment
    }

    public func reset() {
        lock.withLock {
            generation &+= 1
            buffers.removeAll(keepingCapacity: true)
            queuedBytes = 0
            // Keep the reader alive through cleanup so closing a retained
            // FFmpeg cursor never falls back to the player thread at stop.
            worker.async { [self] in
                cursor = nil
                index = nil
            }
        }
    }

    /// Nonblocking. Return nil when the worker or the existing HLS producer
    /// has not reached the next block. The caller retains AVPlayer audio then.
    public func next(at playhead: Double, history: Double, probing: Bool = false) -> CMSampleBuffer? {
        guard playhead.isFinite, history.isFinite else { return nil }
        return lock.withLock {
            if !running, buffers.count < (probing ? 1 : 16), queuedBytes < 2 * 1024 * 1024 {
                running = true
                let token = generation
                let earliest = max(0, playhead - min(4.2, max(0, history)))
                worker.async { [weak self] in self?.fill(from: earliest, token: token, probing: probing) }
            }
            guard !buffers.isEmpty else { return nil }
            let sample = buffers.removeFirst()
            queuedBytes -= sample.totalSampleSize
            return sample
        }
    }

    private func fill(from earliest: Double, token: UInt64, probing: Bool) {
        defer { lock.withLock { running = false } }
        if index == nil { index = anchor(earliest) }
        // Cap even malformed/empty inputs and short fragments. No parked
        // decoding threads or whole-segment PCM allocations during pause.
        for _ in 0..<256 {
            guard lock.withLock({ generation == token && buffers.count < 48 && queuedBytes < 4 * 1024 * 1024 }),
                  let position = index else { return }
            if cursor == nil {
                switch fragment(position) {
                case .pending: return
                case .evicted:
                    index = position + 1
                    continue
                case .ready(let header, let bytes):
                    cursor = try? Cursor(header: header, bytes: bytes)
                    if cursor == nil { index = position + 1; return }
                }
            }
            guard let samples = cursor?.read() else {
                cursor = nil
                index = position + 1
                continue
            }
            for sample in samples {
                let time = sample.presentationTimeStamp.seconds
                guard time.isFinite, time + sample.duration.seconds >= earliest,
                      sample.numSamples > 0, sample.numSamples <= 48_000,
                      sample.totalSampleSize <= 1_536_000 else { continue }
                lock.withLock {
                    if generation == token, buffers.count < 64, queuedBytes + sample.totalSampleSize <= 6 * 1024 * 1024 {
                        buffers.append(sample)
                        queuedBytes += sample.totalSampleSize
                    }
                }
                if probing { return }
            }
        }
    }

    private final class Cursor {
        private let demux = Demuxer()
        private let decoder = AudioDecoder()
        private var drained = false

        init(header: Data, bytes: Data) throws {
            try demux.open(reader: DataIOReader(parts: [header, bytes]))
            let index = demux.audioStreamIndex
            guard index >= 0, let stream = demux.stream(at: index) else {
                demux.close()
                throw CocoaError(.fileReadCorruptFile)
            }
            demux.discardAllStreamsExcept([index])
            try decoder.open(stream: stream)
        }

        deinit {
            decoder.close()
            demux.close()
        }

        func read() -> [CMSampleBuffer]? {
            guard !drained else { return nil }
            guard let packet = try? demux.readPacket() else {
                drained = true
                return decoder.drain()
            }
            var storage: UnsafeMutablePointer<AVPacket>? = packet
            defer { trackedPacketFree(&storage) }
            guard packet.pointee.stream_index == demux.audioStreamIndex else { return [] }
            return decoder.decode(packet: packet)
        }
    }
}
