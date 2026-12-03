import Foundation

nonisolated protocol AvatarImageLoading:
    Sendable
{
    func image(
        at url: URL,
        targetPixelWidth: Int
    ) async throws -> GitLabMarkdownDecodedImage
}

actor UnavailableGitLabAvatarImageLoader:
    AvatarImageLoading
{
    func image(
        at url: URL,
        targetPixelWidth: Int
    ) async throws -> GitLabMarkdownDecodedImage {
        throw GitLabMarkdownImageError.unavailable
    }
}

nonisolated struct GitLabAvatarImageLoader:
    AvatarImageLoading
{
    let accountID: AccountID
    let imageLoader: any MarkdownImageLoading

    func image(
        at url: URL,
        targetPixelWidth: Int
    ) async throws -> GitLabMarkdownDecodedImage {
        try await imageLoader.image(
            GitLabMarkdownImageLoadRequest(
                accountID: accountID,
                url: url,
                targetPixelWidth: targetPixelWidth
            )
        )
    }
}
