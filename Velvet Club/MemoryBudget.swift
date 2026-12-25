//
//  MemoryBudget.swift
//  Velvet Club
//
//  iOS Jetsam kills the process when remaining headroom
//  collapses, often before resident size looks fatal.
//  os_proc_available_memory() is the live budget. Optional
//  streaming (cast walks, signwalk, effects, extra traffic)
//  must stop while that budget is still above the kill line.
//  Floors come from the active device TierBudget.
//

import Darwin
import Foundation
import os

enum MemoryBudget {

    /// Bytes of headroom that must remain before an optional
    /// stage is allowed to parse another USDZ.
    enum Stage: Sendable {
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
        /// Open-world district chunks.
        case cityChunks
    }

    static var availableFloorMB: Int {
        DeviceProfile.budget.availableMemoryFloorMB
    }

    static var emergencyShedMB: Int {
        DeviceProfile.budget.emergencyShedMB
    }

    static var steadyFootprintTargetMB: Int {
        DeviceProfile.budget.steadyFootprintTargetMB
    }

    /// Remaining bytes this process may still allocate
    /// before iOS Jetsam. Zero means the API is unavailable
    /// or already exhausted; callers treat zero as "unknown"
    /// and fall back to the footprint watermark.
    nonisolated static func availableBytes() -> Int {
        Int(os_proc_available_memory())
    }

    nonisolated static func availableMemoryMB() -> Double {
        Double(availableBytes()) / 1_048_576
    }

    /// Jetsam-facing footprint from `TASK_VM_INFO`.
    /// `phys_footprint` is the value iOS compares against
    /// the process limit. `resident_size` under-reports
    /// compressed and IOKit mappings.
    nonisolated static func physFootprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size
                / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(
                to: integer_t.self, capacity: Int(count)) { rebound in
                task_info(mach_task_self_,
                          task_flavor_t(TASK_VM_INFO),
                          rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / 1_048_576
    }

    /// True when optional work may proceed. Headroom must
    /// stay above the tier floor, and footprint must stay
    /// under the tier steady target. Reads the live
    /// thermal overlay, so this stays on the main actor.
    @MainActor
    static func allows(_ stage: Stage, footprintMB: Double) -> Bool {
        if PerformanceGovernor.shared.pauseBackgroundStreaming,
           stage != .essential {
            return false
        }
        let available = availableBytes()
        let floorMB = Double(availableFloorMB)
        if available > 0 {
            if Double(available) / 1_048_576 < floorMB {
                return false
            }
        } else if footprintMB > 0,
                  footprintMB >= Double(steadyFootprintTargetMB) {
            return false
        }
        if footprintMB > 0,
           footprintMB >= Double(steadyFootprintTargetMB),
           stage != .essential {
            return false
        }
        return true
    }

    nonisolated static func shouldEmergencyShed(footprintMB: Double) -> Bool {
        let available = availableMemoryMB()
        if available > 0, available < Double(emergencyShedMB) {
            return true
        }
        return footprintMB >= Double(steadyFootprintTargetMB) * 1.15
    }
}
