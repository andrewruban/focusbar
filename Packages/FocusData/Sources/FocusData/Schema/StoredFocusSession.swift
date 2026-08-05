import Foundation
import SwiftData

/// Append-only completed-focus history, one row per completed focus. Promoted verbatim from
/// docs/features/session-persistence/migrations/01_create_schemav1.up.swift (T2).
@Model
public final class StoredFocusSession {
    @Attribute(.unique) public var id: UUID
    public var plannedSeconds: Double
    public var actualSeconds: Double
    public var overtimeSeconds: Double
    /// Opaque plain text, ≤ 200 characters — enforced at input (the picker), not here; the repo's
    /// other storage has no CHECK constraints, so this column matches that convention.
    public var title: String?
    /// App-stamped at write time. NOT part of the frozen `FocusSession` — the engine emits no
    /// completion timestamp. Unused by any AC this month; exists so Month 5's Today view needs no
    /// migration to add it later.
    public var completedAt: Date

    public init(
        id: UUID,
        plannedSeconds: Double,
        actualSeconds: Double,
        overtimeSeconds: Double,
        title: String?,
        completedAt: Date
    ) {
        self.id = id
        self.plannedSeconds = plannedSeconds
        self.actualSeconds = actualSeconds
        self.overtimeSeconds = overtimeSeconds
        self.title = title
        self.completedAt = completedAt
    }
}
