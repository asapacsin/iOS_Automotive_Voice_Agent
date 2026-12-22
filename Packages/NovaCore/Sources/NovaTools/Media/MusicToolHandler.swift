import NovaKit
import NovaPorts

/// F-13 music (T-032, `A/tools/MediaServer.kt`): `control_music` plays or stops the bundled track on the
/// media lane; `play_music` hands a description to Apple Music only when a `NamedMusicPort` exists
/// (OQ-IOS-7). Every result is read back from the player, never assumed: play is ok only when the
/// lane reports playing, stop only when it reports stopped (I-1, I-14).
public struct MusicToolHandler: ToolExecutor {
    public static let tools: Set<String> = ["control_music", "play_music"]
    /// F-13 §14 item 9.
    /// The 「不是这首」 title, compared lower-cased and full-width folded like the iTunes pick (F-13 §14 item 3).
    static func same(_ a: String, _ b: String?) -> Bool {
        guard let b else { return false }
        func fold(_ s: String) -> String {
            String(String.UnicodeScalarView(s.unicodeScalars.map { u in
                (0xFF01...0xFF5E).contains(u.value) ? Unicode.Scalar(u.value - 0xFEE0)! : u
            })).lowercased()
        }
        return fold(a) == fold(b)
    }
    // A preview's `next` is the call's pack's `result.musicPreviewNext` (F-27 §4 item 2, T-096i).

    public struct Tuning: Sendable, Hashable {
        /// Now-playing poll (F-13 §9).
        public var poll = NovaDuration.milliseconds(250)
        public var timeout = NovaDuration.seconds(6)
        public init() {}
    }

    private let music: any MusicPort
    private let named: (any NamedMusicPort)?
    private let clock: any NovaClock
    private let tuning: Tuning

    public init(music: any MusicPort, named: (any NamedMusicPort)? = nil, clock: any NovaClock,
                tuning: Tuning = Tuning()) {
        self.music = music
        self.named = named
        self.clock = clock
        self.tuning = tuning
    }

    public func execute(_ call: ToolCall) async -> ToolResult {
        switch call.name {
        case "control_music":
            switch call.arguments["action"]?.stringValue {
            case "play": return await playBundled()
            case "stop": return await stop(pack: .of(call.language))
            default: return ToolDispatcher.failure(.missingAction)
            }
        case "play_music":
            return await playNamed(call.arguments, pack: .of(call.language))
        default:
            return .failure(.unknownTool)
        }
    }

    private func playBundled() async -> ToolResult {
        guard await music.playBundled(), await music.isPlaying else {
            // F-09b §13 item 4 (T-031m): not done; facts and rules, no sentence.
            return ToolReply.notDone(.notPlaying, facts: ["source": "bundled", "playing": false],
                                     may: [.tryLater]).result
        }
        // F-09b §16 item 6 (T-031z): no fixed 「音乐放起来了」; done only once `ScreenConfirmedExecutor` hears it.
        return .success(["status": "playing", "source": "bundled"])
    }

    private func stop(pack: LanguagePack) async -> ToolResult {
        await music.stop()
        guard await !music.isPlaying else { return ToolDispatcher.failure(.musicStillPlaying) }
        return .success(["status": "stopped", "next": .string(pack.result.musicStoppedNext)])
    }

    private func playNamed(_ args: JSONValue, pack: LanguagePack) async -> ToolResult {
        // iOS cannot drive other apps' players; named music is iTunes previews (F-13 §14).
        guard let named else { return ToolDispatcher.failure(.musicHandoffUnavailable) }
        let request = NamedMusicRequest(title: args["title"]?.stringValue, artist: args["artist"]?.stringValue,
                                        albumOrWork: args["album_or_work"]?.stringValue, query: args["query"]?.stringValue,
                                        mood: args["mood"]?.stringValue, excludeTitle: args["exclude_title"]?.stringValue)
        // F-09b §13 item 4 (T-031m): choosing; nothing is named, she may ask what to play.
        guard !request.joined.isEmpty else {
            return ToolReply.failure(.invalidFields, facts: ["what": "music", "named": false], may: [.askWhat],
                                     mustNot: [.claimStarted, .invent]).result
        }
        let exclude = request.excludeTitle
        // What played before the request is no evidence for it (music.md contract), unless it is the
        // very title asked for.
        let before = await named.nowPlaying()
        let wanted = request.title
        let started: NamedMusicStart?
        do {
            started = try await named.play(request)
        } catch NamedMusicError.searchFailed {
            return ToolDispatcher.failure(.musicSearchFailed)   // F-13 §14 item 8
        } catch NamedMusicError.notFound {
            return ToolDispatcher.failure(.musicNotFound)
        } catch {
            return ToolDispatcher.failure(.musicHandoffUnavailable)
        }
        // Poll now-playing every 250 ms for up to 6 s; only a track that is playing (and is not the one
        // the driver just rejected) is evidence.
        let deadline = clock.now + tuning.timeout
        while clock.now < deadline {
            if let playing = await named.nowPlaying(), !Self.same(playing.title, exclude),
               playing != before || playing.title == wanted {
                var nowPlaying: [String: JSONValue] = ["title": .string(playing.title)]
                if let artist = playing.artist { nowPlaying["artist"] = .string(artist) }
                guard let started else {
                    return .success(["status": "playing", "now_playing": .object(nowPlaying),
                                     "next": .string(pack.result.musicPlayingNext)])
                }
                // F-13 §14 item 5: a preview's success also says what it is.
                var data: [String: JSONValue] = ["status": "playing", "now_playing": .object(nowPlaying),
                                                 "preview_seconds": .int(Int64(started.previewSeconds)),
                                                 "source": .string(started.source), "next": .string(pack.result.musicPreviewNext)]
                if let album = started.album { data["album"] = .string(album) }
                return .success(data)
            }
            do { try await clock.sleep(until: clock.now + tuning.poll) } catch { break }
        }
        // F-13 §14 item 8: a preview port never answers requested_unverified.
        // A preview that starts after she said it did not play would contradict her: stop it first.
        // F-13 §17 item 7 (T-032e): the advice says why, from the stage the preview failed at (read before the stop).
        if started != nil {
            let failure = await named.lastFailure
            await named.stop()
            return .failure(.notPlaying, advice: PreviewAdvice.text(for: failure, pack: pack))
        }
        // F-09b §13 item 5 (T-031n): asked, not yet seen playing.
        return .success(["status": "requested_unverified"].merging(ToolReply.success(
            facts: ["requested": true, "playing": "unverified"], mustNot: [.claimPlaying]).result.data) { $1 })
    }
}
