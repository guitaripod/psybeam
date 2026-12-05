import Foundation
import PsybeamCore
import AICreditsCore
import MidgarCore

/// `TranslationProviding` backed by mako behind the gateway. Each direction runs its own WebRTC leg with its own
/// session and `ek_`; each settle reports the seconds that leg's microphone was live, which mako bills by the second
/// (Midgar D56), and the seconds its connection stayed open, which mako counts as Midgar's cost. An actor because the
/// two legs report concurrently.
///
/// Every session mako opened is remembered until it settles, so a session the app could not settle (killed, or
/// suspended in the background before the settle went out) is settled on the next launch and its reservation comes
/// back. A settle mako accepted changes the balance, so `onSettled` runs after each one and the app reads it again.
actor CreditsTranslationProvider: TranslationProviding {
    private let apiKeyProvider: @Sendable () async throws -> String
    private let gateway: MakoGateway
    private let onSettled: @Sendable () async -> Void
    private var openSessions: Set<String> = []

    /// - Parameters:
    ///   - client: The AICredits client whose account's api key authorizes the calls.
    ///   - gateway: mako behind the gateway.
    ///   - onSettled: Runs after mako accepted a settle.
    init(
        client: AICreditsClient,
        gateway: MakoGateway = PsybeamMidgar.shared.mako,
        onSettled: @escaping @Sendable () async -> Void = {}
    ) {
        self.init(apiKey: { try await client.bootstrap().apiKey }, gateway: gateway, onSettled: onSettled)
    }

    init(
        apiKey: @escaping @Sendable () async throws -> String,
        gateway: MakoGateway,
        onSettled: @escaping @Sendable () async -> Void = {}
    ) {
        self.apiKeyProvider = apiKey
        self.gateway = gateway
        self.onSettled = onSettled
    }

    func requestSession(pair: LanguagePair, direction: Side) async throws -> SessionToken {
        let apiKey = try await apiKey()
        let language = pair.outputLanguage(for: direction)
        let reply = try await post(
            "v1/run/realtime.translate/start", apiKey: apiKey,
            body: ["language": language])

        switch reply.status {
        case 200:
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            let r = try decoder.decode(StartResponse.self, from: reply.data)
            openSessions.insert(r.sessionId)
            AppSettings.rememberPendingSession(r.sessionId)
            if let carry = r.carrySeconds { AppSettings.talkCarrySeconds = carry }
            return SessionToken(
                provider: "openai",
                ephemeralToken: r.clientSecret,
                expiresAt: r.expiresAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
                    ?? Date().addingTimeInterval(60),
                sdpUrl: r.sdpUrl,
                model: r.model,
                targetLanguage: language,
                maxSessionSeconds: max(60, r.reservedMinutes * 60),
                sessionId: r.sessionId,
                minutesRemaining: r.balance / max(1, r.rateCredits))
        case 401:
            throw CallError.server("unauthorized")
        case 402:
            throw CallError.quota
        case 422:
            throw CallError.unsupportedLanguage
        case MidgarModelRegion.refusalStatus:
            throw CallError.unavailableInRegion
        default:
            throw CallError.server("http_\(reply.status)")
        }
    }

    func reportUsage(sessionId: String, secondsUsed: Int, connectedSeconds: Int) async {
        openSessions.remove(sessionId)
        await settle(sessionId: sessionId, seconds: secondsUsed, connected: connectedSeconds)
    }

    /// Settles every session a previous run opened and never settled, as talked for nothing: what was said before the
    /// app died is unknown, so it is not charged, and the reservation comes back. Where Midgar refuses model calls it
    /// waits for a launch that can reach them.
    func settlePendingIfNeeded() async {
        guard MidgarModelRegion.shared.modelsAvailable else { return }
        for sessionId in AppSettings.pendingSessions where !openSessions.contains(sessionId) {
            await settle(sessionId: sessionId, seconds: 0, connected: 0)
        }
    }

    private func settle(sessionId: String, seconds: Int, connected: Int) async {
        guard let apiKey = try? await apiKey() else { return }
        let result = try? await post(
            "v1/run/realtime.translate/settle", apiKey: apiKey,
            body: [
                "session_id": .string(sessionId),
                "seconds_used": .int(max(0, seconds)),
                "connected_seconds": .int(max(0, connected)),
            ])
        guard let result, result.status == 200 || result.status == 404 else { return }
        AppSettings.forgetPendingSession(sessionId)
        guard result.status == 200 else { return }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        if let carry = (try? decoder.decode(SettleResponse.self, from: result.data))?.carrySeconds {
            AppSettings.talkCarrySeconds = carry
        }
        await onSettled()
    }

    private func apiKey() async throws -> String {
        do {
            return try await apiKeyProvider()
        } catch {
            throw CallError.network
        }
    }

    /// One gateway answer: the body and the HTTP status, which the callers read the way the old direct calls did.
    private struct Reply {
        let data: Data
        let status: Int
    }

    /// Sends one call through the gateway. A status outside 2xx comes back as a reply for the caller to judge, as it
    /// always did; a call that never got an answer throws the matching `CallError`.
    private func post(_ path: String, apiKey: String, body: [String: JSONValue]) async throws -> Reply {
        do throws(MidgarHTTPError) {
            let (data, response) = try await gateway.send(.post, path: path, apiKey: apiKey, body: body)
            return Reply(data: data, status: response.statusCode)
        } catch {
            if case .cancelled = error { throw CallError.cancelled }
            guard error.statusCode > 0 else { throw CallError.network }
            MidgarModelRegion.shared.note(error)
            return Reply(data: Data(), status: error.statusCode)
        }
    }

    private func post(_ path: String, apiKey: String, body: [String: String]) async throws -> Reply {
        try await post(path, apiKey: apiKey, body: body.mapValues { JSONValue.string($0) })
    }

    private struct StartResponse: Decodable {
        let sessionId: String
        let clientSecret: String
        let expiresAt: Int?
        let sdpUrl: String
        let model: String
        let reservedMinutes: Int
        let rateCredits: Int
        let balance: Int
        let carrySeconds: Int?
    }

    private struct SettleResponse: Decodable {
        let carrySeconds: Int?
    }
}
