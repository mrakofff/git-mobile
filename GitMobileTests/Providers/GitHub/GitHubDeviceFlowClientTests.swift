import Foundation
import Testing
@testable import GitMobile

@Suite("GitHub Device Flow client")
struct GitHubDeviceFlowClientTests {
    // MARK: - start

    @Test("Start posts the client ID with JSON accept and no scope")
    func startPostsClientID() async throws {
        let transport = GitHubStubTransport(
            outcome: .response(
                Data(
                    #"{"device_code":"DEV123","user_code":"ABCD-1234","verification_uri":"https://github.com/login/device","expires_in":900,"interval":5}"#
                        .utf8
                ),
                try makeHTTPResponse(statusCode: 200)
            )
        )
        let client = GitHubDeviceFlowClient(transport: transport)

        let session = try await client.start(
            host: .cloud,
            clientID: "Iv1.client123"
        )

        #expect(session.deviceCode == "DEV123")
        #expect(session.userCode == "ABCD-1234")
        #expect(
            session.verificationURI.absoluteString
                == "https://github.com/login/device"
        )
        #expect(session.minimumPollingInterval == 5)

        let request = await transport.lastRequest
        #expect(
            request?.url?.absoluteString
                == "https://github.com/login/device/code"
        )
        #expect(
            request?.value(forHTTPHeaderField: "Accept") == "application/json"
        )
        #expect(
            request?.value(forHTTPHeaderField: "Content-Type")
                == "application/x-www-form-urlencoded"
        )
        let body = try #require(request?.httpBody)
        let form = try #require(
            String(data: body, encoding: .utf8)
        )
        #expect(form == "client_id=Iv1.client123")
    }

    @Test("Start rejects an empty client ID")
    func startRejectsEmptyClientID() async {
        let client = GitHubDeviceFlowClient(transport: GitHubStubTransport(
            outcome: .response(Data(), try! makeHTTPResponse(statusCode: 200))
        ))

        await #expect(throws: GitHubDeviceFlowError.missingClientID) {
            try await client.start(host: .cloud, clientID: "   ")
        }
    }

    @Test("Start builds GHE endpoints on the instance site")
    func startSupportsEnterprise() async throws {
        let transport = GitHubStubTransport(
            outcome: .response(
                Data(
                    #"{"device_code":"D","user_code":"U","verification_uri":"https://ghe.example.com/login/device","expires_in":900,"interval":5}"#
                        .utf8
                ),
                try makeHTTPResponse(statusCode: 200)
            )
        )
        let client = GitHubDeviceFlowClient(transport: transport)

        let host = try GitHubHost("ghe.example.com")
        _ = try await client.start(host: host, clientID: "cid")

        let request = await transport.lastRequest
        #expect(
            request?.url?.absoluteString
                == "https://ghe.example.com/login/device/code"
        )
    }

    // MARK: - poll

    @Test("Poll posts the device grant fields")
    func pollPostsGrantFields() async throws {
        let transport = GitHubStubTransport(
            outcome: .response(
                Data(#"{"error":"authorization_pending"}"#.utf8),
                try makeHTTPResponse(statusCode: 200)
            )
        )
        let client = GitHubDeviceFlowClient(transport: transport)

        let outcome = try await client.poll(
            host: .cloud,
            clientID: "cid",
            deviceCode: "DEV123"
        )

        guard case .pending = outcome else {
            Issue.record("Expected .pending, got \(outcome)")
            return
        }

        let request = await transport.lastRequest
        #expect(
            request?.url?.absoluteString
                == "https://github.com/login/oauth/access_token"
        )
        let body = try #require(request?.httpBody)
        let form = try #require(
            String(data: body, encoding: .utf8)
        )
        #expect(form.contains("client_id=cid"))
        #expect(form.contains("device_code=DEV123"))
        // The grant URN is legal unescaped in a query; only assert
        // that it travels intact either way.
        #expect(
            form.contains("grant_type=urn:ietf:params:oauth:grant-type:device_code")
                || form.contains(
                    "grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Adevice_code"
                )
        )
    }

    @Test("Poll maps slow_down to the server interval")
    func pollMapsSlowDown() async throws {
        let client = makePollClient(
            response: #"{"error":"slow_down","interval":10}"#
        )

        let outcome = try await client.poll(
            host: .cloud,
            clientID: "cid",
            deviceCode: "DEV"
        )

        #expect(outcome == .slowDown(minimumInterval: 10))
    }

    @Test("Poll maps denial and expiry")
    func pollMapsDeniedAndExpired() async throws {
        let denied = try await makePollClient(
            response: #"{"error":"access_denied"}"#
        ).poll(host: .cloud, clientID: "cid", deviceCode: "DEV")
        #expect(denied == .denied)

        let expired = try await makePollClient(
            response: #"{"error":"expired_token"}"#
        ).poll(host: .cloud, clientID: "cid", deviceCode: "DEV")
        #expect(expired == .expired)
    }

    @Test("Poll returns an oauth credential on success")
    func pollReturnsToken() async throws {
        let client = makePollClient(
            response: #"{"access_token":"gho_token","token_type":"bearer"}"#
        )

        let outcome = try await client.poll(
            host: .cloud,
            clientID: "cid",
            deviceCode: "DEV"
        )

        #expect(
            outcome == .token(
                try GitLabCredential.oauth(
                    accessToken: "gho_token",
                    refreshToken: nil,
                    expiresAt: nil
                )
            )
        )
    }

    @Test("Poll stores a rotating refresh token when GitHub sends one")
    func pollStoresRefreshToken() async throws {
        let client = makePollClient(
            response: """
                {"access_token":"ghu_token","token_type":"bearer",\
                "expires_in":28800,"refresh_token":"ghr_secret",\
                "refresh_token_expires_in":15724800}
                """
        )

        let outcome = try await client.poll(
            host: .cloud,
            clientID: "cid",
            deviceCode: "DEV"
        )

        guard case let .token(credential) = outcome else {
            Issue.record("Expected .token, got \(outcome)")
            return
        }
        #expect(credential.oauthRefreshToken == "ghr_secret")
        #expect(credential.canRefreshOAuth)
        let expiresAt = try #require(credential.oauthExpiresAt)
        // The 8-hour user access token lifetime, +/- test jitter.
        #expect(
            abs(expiresAt.timeIntervalSinceNow - 28_800) < 5
        )
    }

    @Test("Poll keeps an eternal credential without refresh fields")
    func pollKeepsEternalCredential() async throws {
        let client = makePollClient(
            response: #"{"access_token":"gho_token","token_type":"bearer"}"#
        )

        let outcome = try await client.poll(
            host: .cloud,
            clientID: "cid",
            deviceCode: "DEV"
        )

        guard case let .token(credential) = outcome else {
            Issue.record("Expected .token, got \(outcome)")
            return
        }
        #expect(credential.oauthRefreshToken == nil)
        #expect(credential.oauthExpiresAt == nil)
        #expect(!credential.canRefreshOAuth)
    }

    @Test("Poll ignores a blank refresh token")
    func pollIgnoresBlankRefreshToken() async throws {
        let client = makePollClient(
            response: """
                {"access_token":"ghu_token","refresh_token":"   ",\
                "expires_in":28800}
                """
        )

        let outcome = try await client.poll(
            host: .cloud,
            clientID: "cid",
            deviceCode: "DEV"
        )

        guard case let .token(credential) = outcome else {
            Issue.record("Expected .token, got \(outcome)")
            return
        }
        #expect(credential.oauthRefreshToken == nil)
    }

    @Test("Poll rejects an unknown error as unreadable")
    func pollRejectsUnknownError() async {
        let client = makePollClient(response: #"{"error":"wat"}"#)

        await #expect(throws: GitHubDeviceFlowError.unsupportedResponse) {
            try _ = await client.poll(
                host: .cloud,
                clientID: "cid",
                deviceCode: "DEV"
            )
        }
    }

    // MARK: - Helpers

    private func makePollClient(
        response: String
    ) -> GitHubDeviceFlowClient<GitHubStubTransport> {
        GitHubDeviceFlowClient(transport: GitHubStubTransport(
            outcome: .response(
                Data(response.utf8),
                try! makeHTTPResponse(statusCode: 200)
            )
        ))
    }

    private func makeHTTPResponse(
        statusCode: Int
    ) throws -> HTTPURLResponse {
        let url = try #require(
            URL(string: "https://github.com/login/device/code")
        )

        return try #require(
            HTTPURLResponse(
                url: url,
                statusCode: statusCode,
                httpVersion: "HTTP/2",
                headerFields: nil
            )
        )
    }
}
