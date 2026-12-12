import Foundation

/// Queries several feeds at once so gaps in one are filled by another.
/// It fails only when every feed fails.
public struct MergedProvider: FlightDataProvider {
    public let id = ProviderID.merged
    private let providers: [any FlightDataProvider]

    public init(_ providers: [any FlightDataProvider]) {
        self.providers = providers
    }

    public func snapshot(in region: BoundingBox) async throws -> AircraftSnapshot {
        let results = await query { try await $0.snapshot(in: region) }
        var merge = Merge()
        for (id, result) in results { merge.add(result, from: id) }
        return try merge.snapshot()
    }

    /// Delivers a snapshot as each feed answers, so a slow or rate-limited feed never holds back the fast ones.
    public func updates(
        in region: BoundingBox,
        every interval: TimeInterval,
        clock: any TimeSource = SystemTimeSource()
    ) -> AsyncStream<Result<AircraftSnapshot, any Error>> {
        let providers = providers
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task {
                while !Task.isCancelled {
                    await withTaskGroup(of: (ProviderID, Result<AircraftSnapshot, any Error>).self) { group in
                        for provider in providers {
                            group.addTask {
                                do {
                                    return (provider.id, .success(try await provider.snapshot(in: region)))
                                } catch {
                                    return (provider.id, .failure(error))
                                }
                            }
                        }
                        var merge = Merge()
                        var delivered = false
                        for await (id, result) in group {
                            merge.add(result, from: id)
                            // A failure is only worth reporting once nothing else has produced aircraft.
                            if merge.succeeded || merge.count == providers.count {
                                continuation.yield(Result { try merge.snapshot() })
                                delivered = true
                            }
                        }
                        if !delivered { continuation.yield(Result { try merge.snapshot() }) }
                    }
                    do { try await clock.sleep(for: interval) } catch { break }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Feed answers folded into one snapshot.
    private struct Merge {
        var states: [ICAO24: AircraftState] = [:]
        var failures: [ProviderID: String] = [:]
        var fetchedAt = Date.distantPast
        var isComplete = false
        var firstError: (any Error)?
        var succeeded = false
        var count = 0

        mutating func add(_ result: Result<AircraftSnapshot, any Error>, from id: ProviderID) {
            count += 1
            switch result {
            case .success(let snapshot):
                succeeded = true
                fetchedAt = max(fetchedAt, snapshot.fetchedAt)
                isComplete = isComplete || snapshot.isComplete
                failures.merge(snapshot.failures) { _, new in new }
                for state in snapshot.aircraft {
                    states[state.id] = states[state.id]?.merged(with: state) ?? state
                }
            case .failure(let error):
                firstError = firstError ?? error
                failures[id] = String(describing: error)
            }
        }

        func snapshot() throws -> AircraftSnapshot {
            if !succeeded, let firstError { throw firstError }
            return AircraftSnapshot(
                aircraft: states.values.sorted { $0.id.value < $1.id.value },
                fetchedAt: fetchedAt,
                isComplete: isComplete,
                failures: failures
            )
        }
    }

    public func state(of icao24: ICAO24) async throws -> AircraftState? {
        let results = await query { try await $0.state(of: icao24) }
        var merged: AircraftState?
        var errors: [any Error] = []
        for (_, result) in results {
            switch result {
            case .success(let state?): merged = merged?.merged(with: state) ?? state
            case .success(nil): break
            case .failure(let error): errors.append(error)
            }
        }
        if merged == nil, errors.count == providers.count, let error = errors.first { throw error }
        return merged
    }

    /// Only fails when no feed produced a result and at least one threw.
    public func search(_ query: AircraftQuery) async throws -> [AircraftState] {
        var states: [ICAO24: AircraftState] = [:]
        var error: (any Error)?
        for (_, result) in await self.query({ try await $0.search(query) }) {
            switch result {
            case .success(let found):
                for state in found { states[state.id] = states[state.id]?.merged(with: state) ?? state }
            case .failure(let failure):
                error = failure
            }
        }
        if states.isEmpty, let error { throw error }
        return states.values.sorted { ($0.callsign ?? $0.id.value) < ($1.callsign ?? $1.id.value) }
    }

    /// The longest history any feed has.
    public func track(of icao24: ICAO24) async throws -> Track? {
        var best: Track?
        var error: (any Error)?
        for (_, result) in await query({ try await $0.track(of: icao24) }) {
            switch result {
            case .success(let track?):
                if track.points.count > best?.points.count ?? 0 { best = track }
            case .success(nil): break
            case .failure(let failure): error = failure
            }
        }
        if best == nil, let error { throw error }
        return best
    }

    /// Runs `body` against every provider concurrently, returning results in provider order.
    private func query<T: Sendable>(
        _ body: @escaping @Sendable (any FlightDataProvider) async throws -> T
    ) async -> [(ProviderID, Result<T, any Error>)] {
        await withTaskGroup(of: (Int, Result<T, any Error>).self) { group in
            for (index, provider) in providers.enumerated() {
                group.addTask {
                    do {
                        return (index, .success(try await body(provider)))
                    } catch {
                        return (index, .failure(error))
                    }
                }
            }
            var collected: [(Int, Result<T, any Error>)] = []
            for await item in group { collected.append(item) }
            return collected.sorted { $0.0 < $1.0 }.map { (providers[$0.0].id, $0.1) }
        }
    }
}
