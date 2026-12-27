# AetherEngine 7.87.0 with VoxaTV changes

This package contains the base library from [Vincent Herbst's AetherEngine](https://github.com/superuser404notfound/AetherEngine/tree/5e6a6ca964baa62ad8131952d6800f842d9d5b8d), tag 7.87.0, modified on 27 December 2026. It retains the [LGPL v3 and App Store / DRM exception](LICENSE) and includes the incorporated [GPL v3 text](COPYING). The [upstream licensing guide](https://github.com/superuser404notfound/AetherEngine/blob/7.87.0/docs/licensing.md) covers the dependencies separately.

## Building

Open Package.swift in Xcode 27 and build the AetherEngine library for macOS 14.4+, iOS/iPadOS 17.4+ or tvOS 17.4+. The manifest includes both resource files and pins [FFmpegBuild 4.4.0](https://github.com/superuser404notfound/FFmpegBuild/tree/4.4.0) and [LibDovi 2.3.0](https://github.com/superuser404notfound/LibDovi/tree/2.3.0). The optional SMB, TrueHD object audio and CLI products, examples and upstream tests are outside this build. The library requires no VoxaTV or KSPlayer source.

## Changes to the base target

All paths below are relative to Sources/AetherEngine. Modified Swift files carry a dated notice.

- PlayerState.swift and AetherEngine+ReloadWithOptions.swift expose and classify opt-in host settings.
- AetherEngine.swift and AetherEngine+Loading.swift allow a host to select a newly detected live master, prefer a saved soundtrack during probe, handle multi-track forward-only movies, request decoder recovery, set an archive preroll and read the current picture size. Forced software recovery refuses a native HLS bypass. A host may supply timed caption windows to the PiP compositor and seek inside confirmed sequential packet coverage.
- Native/SoftwarePlaybackHost.swift bypasses direct hardware decoding on a software retry. Adaptive HEVC can use the libavcodec path with VideoToolbox. A sequential archive can decode up to the requested picture without seeking its byte stream. Forward-only movies can use the alternate audio packet backlog.
- Native/LiveSoundBacklog.swift caps retained packet count and bytes across tracks. Native/SoftwarePlaybackHost.swift accounts for manual sync when switching soundtracks, honors packet memory budgets and can reuse retained sequential archive data.
- Native/SoftwarePacketReadAhead.swift and Native/SoftwareStoredPacket.swift normalize archive timestamps before indexing, carry decoder reset markers and restore delayed audio when reusing retained packets.
- Native/DirectLiveAudioReadAhead.swift and Native/SoftwarePlaybackHost.swift use a small positive direct live origin for the initial clock. Native/SoftwarePacketReadAhead.swift tracks the first continuous audio and video overlap until play. AetherEngine+Diagnostics.swift exposes that startup lead to the host.
- IO/HLSIngest/HLSVODIngestReader.swift can repeat one missing later segment once per finite playlist reader before a player restart. Metered requests, authorization refusals and incomplete bodies retain their existing handling.
- Decoder/SoftwareVideoDecoder.swift limits software decoder workers using frame size. Video/PacketRingBuffer.swift retains short live cushions in bounded memory, spills larger bursts to disk and returns to memory as playback catches up. Only disk chunks count against the shared disk space reservation.
- Audio/AudioOutput.swift can reschedule a bounded window of queued audio on the original playback clock.
- AetherEngine+Diagnostics.swift exposes accepted and presented sample-buffer picture counters. Native/SoftwarePiPSource.swift and AetherEngine.swift use the software clock origin for paused seeks and the renderer timeline for PiP.
- AetherEngine+AudioDelay.swift supports timestamp changes without a seek. Audio/Tap/LoopbackPCM.swift adds a bounded decoder for clear audio from the existing loopback cache.
- Renderer/SampleBufferRenderer.swift tracks accepted picture dimensions and counts new timed pictures independently after every flush.

- AetherEngine+Loading.swift, AetherEngine+Live.swift, Native/DirectLiveAudioReadAhead.swift, Native/SoftwarePacketReadAhead.swift and Native/SoftwarePlaybackHost.swift pace direct live audio and account for the intended reserve at the live edge. On an eligible fresh tune the host can skip part of a buffered MPEG-TS burst at a verified independent picture with continuous audio and video. The producer keeps user-initiated priority while the opening worker waits for that burst.
- Native/SoftwarePacketMemoryFIFO.swift counts the unread region without scanning every resident chunk. Native/SoftwarePlaybackHost.swift and Renderer/SampleBufferRenderer.swift avoid unnecessary clock and renderer queries. Decoder/AsyncPoolCopy.swift preserves the asynchronous VideoToolbox copy and makes timing optional.
- Demuxer/AVIOReader.swift adapts subsequent movie ranges to available window space on fast connections, yields partial data at a slow read boundary and separates first-byte timing from body transfer. AetherEngine.swift declares multichannel support during initial audio setup.
- Demuxer/AVIOReader.swift and Demuxer/SourcePrewarmPlan.swift combine an opening metadata read and a nearby seek index on resumed Matroska movies when the origin allows one request at a time. The header must identify both positions within the existing 2 MiB history window. Speculative fetch limits stay unchanged.
- Diagnostics/EngineLog.swift and Diagnostics/FFmpegLogBridge.swift gate diagnostic output in Debug. Diagnostics/LogRedaction.swift indexes secret prefixes. Diagnostics/LiveTelemetrySampler.swift, AetherEngine+Diagnostics.swift and AetherEngine+Subtitles.swift reduce diagnostic work and distinguish disk and CPU measurements.

- IO/HLSIngest/HLSLiveIngestReader.swift and HLSPlaylistTracker.swift allow shorter automatic joins for sample-buffer live playback when two complete segments cover the cadence and request reserve. AetherEngine.swift and the load options limit this to eligible fresh tunes.
- Demuxer/Demuxer.swift can shorten the frame-rate estimate during direct live H.264/AAC discovery when the parser has already shown four regular progressive intervals. Native/SoftwarePlaybackHost.swift and AetherEngine+Diagnostics.swift expose the measurement in Debug.
- Audio/AudioRouteDescription.swift coalesces repeated rendering capability diagnostics. AetherEngine+Diagnostics.swift moves process sampling off the main actor. AetherEngine+Live.swift and Diagnostics/LiveTelemetrySampler.swift avoid redundant publication and buffer reads.
- AetherEngine+Loading.swift, AetherEngine.swift, Video/HLSVideoEngine.swift and Demuxer/Demuxer.swift transfer the open reader and its seek index across eligible audio switches on seekable Matroska and MP4 movies. The previous producer must drain before transfer. An unsafe handoff keeps the regular reopen path. The replacement still prepares its selected audio format, video timeline and subtitle routes. Demuxer/AVIOReader.swift retains a bounded range of already consumed bytes on eligible multi-track movies and releases the extra history under memory pressure. Native/NativeAVPlayerHost.swift initializes a cleared movie clock from the incoming seek target so a paused language change keeps the playback position.

## Corresponding source

For each distributed library version, provide this exact package, including the manifest, Sources, UPSTREAM.md, LICENSE and COPYING. Keep source downloads versioned and accessible to recipients. A link to the unmodified upstream tag alone omits these changes.
