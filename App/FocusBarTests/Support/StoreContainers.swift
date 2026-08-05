import Foundation
import SwiftData
import FocusCore
import FocusData

/// The app bundle's single place to build a `ModelContainer` for a test — twelve cases across
/// seven suites used to construct their own, four different ways.
///
/// The lock is defence in depth, not a fix: F29's crash is inside Core Data's *store load*
/// (`addPersistentStoreWithType: → createTablesForEntities: → createTriggersForEntities: →
/// _generateTriggerSQL → -[__NSDictionaryM setObject:forKey:]`, `EXC_BAD_ACCESS`), which SwiftData
/// runs outside the initializer where this lock cannot reach — serializing construction alone
/// still crashed 2 runs in 25. The package gate fixes it with `--no-parallel`; this bundle has not
/// been observed crashing, so it keeps its parallelism and the single construction point.
/// `Packages/FocusData/Tests/FocusDataTests/Support/Builders.swift` mirrors this for the package.
private let containerCreationLock = NSLock()

/// An in-memory container — the default for a test that only needs a real store's semantics.
func makeTestContainer() throws -> ModelContainer {
    try makeTestContainer(configuration: ModelConfiguration(
        schema: Schema(versionedSchema: SchemaV1.self), isStoredInMemoryOnly: true
    ))
}

/// A real on-disk container at `url` — for the cases where in-memory would measure the wrong
/// thing (restore latency against a seeded history, durability across a reopen).
func makeTestContainer(at url: URL) throws -> ModelContainer {
    try makeTestContainer(configuration: ModelConfiguration(
        schema: Schema(versionedSchema: SchemaV1.self), url: url
    ))
}

private func makeTestContainer(configuration: ModelConfiguration) throws -> ModelContainer {
    containerCreationLock.lock()
    defer { containerCreationLock.unlock() }
    return try ModelContainer(
        for: Schema(versionedSchema: SchemaV1.self),
        migrationPlan: SessionSchemaMigrationPlan.self,
        configurations: configuration
    )
}
