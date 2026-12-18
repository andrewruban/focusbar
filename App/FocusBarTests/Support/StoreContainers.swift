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
        schema: Schema(versionedSchema: SchemaV2.self), isStoredInMemoryOnly: true
    ))
}

/// A real on-disk container at `url` — for the cases where in-memory would measure the wrong
/// thing (restore latency against a seeded history, durability across a reopen).
func makeTestContainer(at url: URL) throws -> ModelContainer {
    try makeTestContainer(configuration: ModelConfiguration(
        schema: Schema(versionedSchema: SchemaV2.self), url: url
    ))
}

private func makeTestContainer(configuration: ModelConfiguration) throws -> ModelContainer {
    containerCreationLock.lock()
    defer { containerCreationLock.unlock() }
    return try ModelContainer(
        for: Schema(versionedSchema: SchemaV2.self),
        migrationPlan: SessionSchemaMigrationPlan.self,
        configurations: configuration
    )
}

/// An in-memory container on the SHIPPED schema (`SchemaV4`). `makeTestContainer()` above opens
/// `SchemaV2`, which has neither the note table nor `StoredWorklogPreference`, so a real
/// `WorklogStore` cannot be exercised through it (today-worklog T7). Shares the construction lock.
func makeWorklogTestContainer() throws -> ModelContainer {
    containerCreationLock.lock()
    defer { containerCreationLock.unlock() }
    let schema = Schema(versionedSchema: SchemaV4.self)
    return try ModelContainer(
        for: schema,
        migrationPlan: SessionSchemaMigrationPlan.self,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    )
}

/// A real on-disk container at `url` on the SHIPPED schema (`SchemaV4`) — for the today-worklog
/// budgets, where an in-memory store would measure the wrong thing (spec §6: "against an on-disk
/// store"). Shares the construction lock with the other builders in this file.
func makeWorklogTestContainer(at url: URL) throws -> ModelContainer {
    containerCreationLock.lock()
    defer { containerCreationLock.unlock() }
    let schema = Schema(versionedSchema: SchemaV4.self)
    return try ModelContainer(
        for: schema,
        migrationPlan: SessionSchemaMigrationPlan.self,
        configurations: ModelConfiguration(schema: schema, url: url)
    )
}
