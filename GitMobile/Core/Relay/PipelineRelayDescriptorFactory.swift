import SwiftUI

/// Per-session hook a provider fills in so tracked pipelines can be
/// handed to the relay. `none` (the default) keeps a provider local.
nonisolated struct PipelineRelayDescriptorFactory: Sendable {
    var descriptor:
        @Sendable (GitLabPipelineRoute) -> PipelineActivityRelayDescriptor?

    static let none = PipelineRelayDescriptorFactory { _ in nil }
}

private struct PipelineRelayDescriptorFactoryKey: EnvironmentKey {
    static let defaultValue = PipelineRelayDescriptorFactory.none
}

extension EnvironmentValues {
    var pipelineRelayDescriptors: PipelineRelayDescriptorFactory {
        get { self[PipelineRelayDescriptorFactoryKey.self] }
        set { self[PipelineRelayDescriptorFactoryKey.self] = newValue }
    }
}
