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
