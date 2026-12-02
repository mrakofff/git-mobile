import Foundation
import Testing
@testable import GitMobile

@Suite("Bitbucket token authenticator")
struct BitbucketAuthenticatorTests {
    private static let userJSON = #"""
    {
      "uuid": "{11111111-2222-3333-4444-555555555555}",
      "display_name": "Test Person",
      "username": "test-user",
      "links": {"avatar": {"href": "https://example.com/avatar.png"}}
    }
    """#

    @Test("Signs in with GET /user and a Bearer token")
    func signsIn() async throws {
        let transport = BitbucketStubTransport(
            .response(Data(Self.userJSON.utf8), try response(200))
        )

        let session = try await authenticator(transport).authenticate(
            token: "  bb-secret \n"
        )

        #expect(session.token == "bb-secret")
        #expect(session.user.id == 8_154_338_193_227_555_308)
        #expect(session.user.username == "test-user")
        #expect(session.user.name == "Test Person")

        let request = try #require(transport.lastRequest)
        #expect(request.httpMethod == "GET")
        #expect(
            request.url?.absoluteString
                == "https://api.bitbucket.org/2.0/user"
        )
        #expect(
            request.value(forHTTPHeaderField: "Authorization")
                == "Bearer bb-secret"
        )
    }

    @Test("A blank token fails without a request")
    func rejectsBlankToken() async throws {
        let transport = BitbucketStubTransport(
            .response(Data(), try response(200))
        )

        await #expect(throws: BitbucketSignInError.emptyToken) {
            try await authenticator(transport).authenticate(token: " \n")
        }
        #expect(transport.requestCount == 0)
    }

    @Test("401 reads as an invalid or expired token")
    func mapsUnauthorized() async throws {
        let transport = BitbucketStubTransport(
            .response(Data(), try response(401))
        )

        await #expect(throws: BitbucketSignInError.invalidToken) {
            try await authenticator(transport).authenticate(token: "bad")
        }
        #expect(
            BitbucketSignInError.invalidToken.description
                .contains("invalid or has expired")
        )
    }

    @Test("403 names the missing scope from the body")
    func mapsForbiddenWithScopes() async throws {
        let body = Data(
            #"""
            {"type":"error","error":{"message":"Your credentials lack one or more required privilege scopes.","detail":{"required":["read:user:bitbucket"]}}}
            """#.utf8
        )
        let transport = BitbucketStubTransport(
            .response(body, try response(403))
        )

        await #expect(
            throws: BitbucketSignInError.missingScopes(
                ["read:user:bitbucket"]
            )
        ) {
            try await authenticator(transport).authenticate(token: "t")
        }
        #expect(
            BitbucketSignInError.missingScopes(["read:user:bitbucket"])
                .description.contains("read:user:bitbucket")
        )
    }

    @Test("403 without a body lists the three required scopes")
    func mapsForbiddenWithoutScopes() async throws {
        let transport = BitbucketStubTransport(
            .response(Data(), try response(403))
        )

        await #expect(throws: BitbucketSignInError.missingScopes([])) {
            try await authenticator(transport).authenticate(token: "t")
        }

        let text = BitbucketSignInError.missingScopes([]).description
        for scope in BitbucketSignInError.requiredScopes {
            #expect(text.contains(scope))
        }
    }

    @Test("Other failures keep the typed Bitbucket error")
    func keepsTypedError() async throws {
        let transport = BitbucketStubTransport(
            .urlError(URLError(.notConnectedToInternet))
        )

        await #expect(
            throws: BitbucketSignInError.request(
                .connectivity(.notConnectedToInternet)
            )
        ) {
            try await authenticator(transport).authenticate(token: "t")
        }
    }

    private func authenticator(
        _ transport: BitbucketStubTransport
    ) -> BitbucketPersonalAccessTokenAuthenticator<BitbucketStubTransport> {
        BitbucketPersonalAccessTokenAuthenticator(transport: transport)
    }

    private func response(_ statusCode: Int) throws -> HTTPURLResponse {
        let url = try #require(
            URL(string: "https://api.bitbucket.org/2.0/user")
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
