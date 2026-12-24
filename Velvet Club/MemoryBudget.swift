//
//  MemoryBudget.swift
//  Velvet Club
//
//  iOS Jetsam kills the process when remaining headroom
//  collapses, often before resident size looks fatal.
//  os_proc_available_memory() is the live budget. Optional
//  streaming (cast walks, signwalk, effects, extra traffic)
//  must stop while that budget is still above the kill line.
//

import Foundation
import os

enum MemoryBudget {

    /// Bytes of headroom that must remain before an optional
    /// stage is allowed to parse another USDZ.
    enum Stage {
        /// Club mesh, player idle, first capsules.
        case essential
        /// Background NPC idle rigs.
        case castIdle
        /// Walk, signwalk, dance, sit clips.
        case secondaryAnimation
        /// Tiles, moving heads, lasers, layered lights.
        case effects
        /// Extra street traffic, parked cars, showroom.
        case streetTraffic
        /// Sign boards and table props.
        case clubProps

        var floorBytes: Int {
            switch self {
            case .essential: return 80 * 1_048_576
            case .castIdle: return 140 * 1_048_576
            case .secondaryAnimation: return 180 * 1_048_576
            case .effects: return 160 * 1_048_576
            case .streetTraffic: return 150 * 1_048_576
            case .clubProps: return 140 * 1_048_576
            }
        }
    }

    /// Remaining bytes this process may still allocate
    /// before iOS Jetsam. Zero means the API is unavailable
    /// or already exhausted; callers treat zero as "unknown"
    /// and fall back to the resident watermark.
    static func availableBytes() -> Int {
        Int(os_proc_available_memory())
    }

    static func availableMemoryMB() -> Double {
        Double(availableBytes()) / 1_048_576
    }

    /// True when optional work may proceed. A missing API
    /// reading does not fail open into unlimited streaming:
    /// the resident watermark still has to stay under 420 MB.
    static func allows(_ stage: Stage, residentMB: Double) -> Bool {
        let available = availableBytes()
        if available > 0 {
            return available >= stage.floorBytes
        }
        return residentMB > 0 && residentMB < 420
    }
}
