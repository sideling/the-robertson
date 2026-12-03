import Foundation
import AuthenticationServices
import UIKit

/// Oura OAuth2 (authorization-code flow) for a single personal user.
///
/// Register this exact redirect URI on your Oura developer app:
///     robertson://oauth/callback
@MainActor
final class OuraAuth: NSObject {
    static let shared = OuraAuth()

    static let redirectURI = "robertson://oauth/callback"
    static let callbackScheme = "robertson"
    static let scopes = "personal daily heartrate workout session spo2 tag"

    private let authorizeURL = URL(string: "https://cloud.ouraring.com/oauth/authorize")!
    private let tokenURL = URL(string: "https://api.ouraring.com/oauth/token")!
    private var session: ASWebAuthenticationSession?

    var isConnected: Bool { Keychain.get(SecretKey.ouraRefreshToken) != nil }

    // MARK: - Sign in

    func signIn() async throws {
        guard let clientID = Keychain.get(SecretKey.ouraClientID) else { throw OuraError.missingClientCredentials }
        let state = UUID().uuidString

        var components = URLComponents(url: authorizeURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            .init(name: "response_type", value: "code"),
            .init(name: "client_id", value: clientID),
            .init(name: "redirect_uri", value: Self.redirectURI),
            .init(name: "scope", value: Self.scopes),
            .init(name: "state", value: state),
        ]

        let callback: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: components.url!, callbackURLScheme: Self.callbackScheme) { url, error in
                if let url { continuation.resume(returning: url) }
                else { continuation.resume(throwing: error ?? OuraError.signInCancelled) }
            }
            session.presentationContextProvider = self
            self.session = session
            session.start()
        }

        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard items.first(where: { $0.name == "state" })?.value == state else { throw OuraError.stateMismatch }
        guard let code = items.first(where: { $0.name == "code" })?.value else { throw OuraError.signInCancelled }

        try await requestToken(params: [
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": Self.redirectURI,
        ])
    }

    func signOut() {
        [SecretKey.ouraAccessToken, SecretKey.ouraRefreshToken, SecretKey.ouraTokenExpiry].forEach { Keychain.set(nil, for: $0) }
    }

    // MARK: - Tokens

    /// Returns a usable access token, refreshing it first if it expires within a day.
    func validAccessToken() async throws -> String {
        let expiry = Double(Keychain.get(SecretKey.ouraTokenExpiry) ?? "") ?? 0
        if let token = Keychain.get(SecretKey.ouraAccessToken), Date().timeIntervalSince1970 < expiry - 86_400 {
            return token
        }
        guard let refresh = Keychain.get(SecretKey.ouraRefreshToken) else { throw OuraError.notConnected }
        // Oura refresh tokens are single-use: the response carries a new one, which we save.
        try await requestToken(params: ["grant_type": "refresh_token", "refresh_token": refresh])
        guard let token = Keychain.get(SecretKey.ouraAccessToken) else { throw OuraError.notConnected }
        return token
    }

    private func requestToken(params: [String: String]) async throws {
        guard let clientID = Keychain.get(SecretKey.ouraClientID),
              let clientSecret = Keychain.get(SecretKey.ouraClientSecret) else { throw OuraError.missingClientCredentials }

        var all = params
        all["client_id"] = clientID
        all["client_secret"] = clientSecret

        var request = URLRequest(url: tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.formEncode(all).data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw OuraError.http((response as? HTTPURLResponse)?.statusCode ?? -1, String(data: data, encoding: .utf8) ?? "")
        }
        struct TokenResponse: Decodable { let access_token: String; let refresh_token: String?; let expires_in: Double }
        let token = try JSONDecoder().decode(TokenResponse.self, from: data)

        Keychain.set(token.access_token, for: SecretKey.ouraAccessToken)
        if let refresh = token.refresh_token { Keychain.set(refresh, for: SecretKey.ouraRefreshToken) }
        Keychain.set(String(Date().timeIntervalSince1970 + token.expires_in), for: SecretKey.ouraTokenExpiry)
    }

    private static func formEncode(_ params: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return params.map { key, value in
            "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)"
        }.joined(separator: "&")
    }
}

extension OuraAuth: ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first(where: \.isKeyWindow) ?? ASPresentationAnchor()
        }
    }
}

enum OuraError: LocalizedError {
    case missingClientCredentials, notConnected, signInCancelled, stateMismatch
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .missingClientCredentials: "Add your Oura client ID and secret in Settings first."
        case .notConnected: "Connect your Oura account in Settings."
        case .signInCancelled: "Oura sign-in was cancelled."
        case .stateMismatch: "Sign-in response didn't match the request. Try again."
        case .http(let code, let body): "Oura returned HTTP \(code): \(body.prefix(200))"
        }
    }
}
