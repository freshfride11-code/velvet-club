//
//  JobViews.swift
//  Velvet Club
//
//  Job mini task sheets, opened from the contextual Job
//  button in each club zone.
//
//  DJ set: 8 beats at the stage. A bar fills each beat,
//  tap inside the marked zone for full points.
//  Bartender shift: 4 orders at the bar. Tap the drinks
//  in the order shown.
//  Bottle service: brief sheet, then the route runs in
//  the club with a carried sign and checkpoint ring.
//
//  Finishing pays coins through GameViewModel.completeJob,
//  which records progress and starts the cooldown. A job
//  on cooldown shows the wait instead of the task.
//

import Combine
import SwiftUI

/// Sheet shell shared by the three jobs: title, zone,
/// reward range, past record, cooldown state.
struct JobSheetView: View {
    @ObservedObject var viewModel: GameViewModel
    let kind: JobKind
    @Environment(\.dismiss) private var dismiss
    // Captured on open. Finishing a job starts its
    // cooldown, and the result must stay on screen
    // instead of flipping to the cooldown notice.
    @State private var openedOnCooldown: Bool

    init(viewModel: GameViewModel, kind: JobKind) {
        self.viewModel = viewModel
        self.kind = kind
        _openedOnCooldown = State(
            initialValue: viewModel.jobCooldownRemaining(kind) > 0)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if openedOnCooldown {
                        cooldownNotice
                    } else {
                        switch kind {
                        case .dj:
                            DJTaskView(viewModel: viewModel)
                        case .bartender:
                            BartenderTaskView(viewModel: viewModel)
                        case .bottleService:
                            BottleBriefView(viewModel: viewModel) {
                                dismiss()
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var header: some View {
        let record = viewModel.progress(for: kind)
        return VStack(alignment: .leading, spacing: 4) {
            Text(kind.summary)
                .font(.subheadline)
            Text("\(kind.zoneLabel). Pays \(kind.baseReward) to \(kind.baseReward + kind.bonusReward) coins.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if record.completions > 0 {
                Text("Done \(record.completions) times, \(record.totalEarned) coins earned, best score \(record.bestScore).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var cooldownNotice: some View {
        let remaining = Int(
            viewModel.jobCooldownRemaining(kind).rounded())
        return VStack(alignment: .leading, spacing: 8) {
            Text(VelvetPackStore.text(
                    "job.cooldownTitle", "This job is resting."))
                .font(.headline)
            Text("Come back in \(remaining) seconds. Other jobs still pay.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - DJ set

/// Tap on the beat. Each beat the bar fills over 0.85
/// seconds. The marked zone at the end is worth 100,
/// just before it 60, anything else 0. The beat advances
/// on tap or when the bar fills.
private struct DJTaskView: View {
    @ObservedObject var viewModel: GameViewModel

    @MainActor
    private var totalBeats: Int {
        max(1, Int(VelvetPackStore.number("job.dj.beats", 8)))
    }

    /// Beat length: job.dj.beatSeconds wins, otherwise
    /// the job duration spread over the beats
    /// (6.8 s over 8 beats is the bundled 0.85 s).
    @MainActor
    private var beatSeconds: Double {
        max(0.05, VelvetPackStore.number(
            "job.dj.beatSeconds",
            JobKind.dj.durationSeconds / Double(totalBeats)))
    }

    @MainActor
    private var perfectScore: Int {
        Int(VelvetPackStore.number("job.dj.perfectScore", 100))
    }

    @MainActor
    private var closeScore: Int {
        Int(VelvetPackStore.number("job.dj.closeScore", 60))
    }

    @MainActor
    private var perfectThreshold: Double {
        min(max(VelvetPackStore.number(
            "job.dj.perfectThreshold", 0.8), 0), 1)
    }

    @MainActor
    private var closeThreshold: Double {
        min(max(VelvetPackStore.number(
            "job.dj.closeThreshold", 0.62), 0), 1)
    }

    @State private var beat = 0
    @State private var phase: Double = 0
    @State private var score = 0
    @State private var lastResult = "Tap when the bar reaches the marked zone."
    @State private var finished = false
    @State private var reward = 0
    @State private var running = false

    private let timer = Timer.publish(
        every: 1.0 / 30.0, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if finished {
                resultView
            } else if !running {
                Button("Start set") {
                    running = true
                }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity)
            } else {
                Text("Beat \(beat + 1) of \(totalBeats). Score \(score).")
                    .font(.subheadline.weight(.semibold))
                beatBar
                Text(lastResult)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Tap") { tap() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity)
            }
        }
        .onReceive(timer) { _ in tick() }
    }

    private var beatBar: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.secondary.opacity(0.25))
                // Marked zone, last fifth of the beat
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.green.opacity(0.45))
                    .frame(width: geometry.size.width
                        * CGFloat(1 - perfectThreshold))
                    .offset(x: geometry.size.width
                        * CGFloat(perfectThreshold))
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.primary)
                    .frame(width: max(
                        geometry.size.width * CGFloat(phase), 4))
            }
        }
        .frame(height: 22)
    }

    private var resultView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Set finished.")
                .font(.headline)
            Text("Score \(score) of \(totalBeats * perfectScore). Earned \(reward) coins. Wallet: \(viewModel.coins) coins.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private func tick() {
        guard running, !finished else { return }
        phase += VelvetPackStore.number(
            "job.dj.tickSeconds", 0.03) / beatSeconds
        if phase >= 1 {
            lastResult = "Missed that beat."
            advance()
        }
    }

    private func tap() {
        guard running, !finished else { return }
        if phase >= perfectThreshold {
            score += perfectScore
            lastResult = "On the beat. \(perfectScore) points."
        } else if phase >= closeThreshold {
            score += closeScore
            lastResult = "Close. \(closeScore) points."
        } else {
            lastResult = "Too early. No points."
        }
        advance()
    }

    private func advance() {
        beat += 1
        phase = 0
        if beat >= totalBeats {
            finished = true
            running = false
            reward = viewModel.completeJob(
                .dj, score: score,
                maxScore: totalBeats * perfectScore)
        }
    }
}

// MARK: - Bartender shift

/// Serve orders in sequence. Each order is 3 drinks.
/// A correct tap scores 25. A wrong drink costs 10 and
/// the order restarts, so guessing does not pay.
private struct BartenderTaskView: View {
    @ObservedObject var viewModel: GameViewModel

    @MainActor
    private var drinks: [String] {
        let configured = VelvetPackStore.list(
            "job.bartender.drinks",
            ["Mojito", "Negroni", "Spritz",
             "Martini", "Margarita", "Old Fashioned"])
        return configured.isEmpty ? ["Mojito"] : configured
    }

    @MainActor
    private var totalOrders: Int {
        max(1, Int(VelvetPackStore.number(
            "job.bartender.orders", 4)))
    }

    @MainActor
    private var drinksPerOrder: Int {
        max(1, Int(VelvetPackStore.number(
            "job.bartender.drinksPerOrder", 3)))
    }

    @MainActor
    private var correctScore: Int {
        Int(VelvetPackStore.number(
            "job.bartender.correctScore", 25))
    }

    @MainActor
    private var wrongPenalty: Int {
        max(0, Int(VelvetPackStore.number(
            "job.bartender.wrongPenalty", 10)))
    }

    @State private var order: [String] = []
    @State private var orderNumber = 0
    @State private var stepInOrder = 0
    @State private var score = 0
    @State private var message = "Tap the drinks in the order shown."
    @State private var finished = false
    @State private var reward = 0
    @State private var running = false

    @MainActor
    private var maxScore: Int {
        totalOrders * drinksPerOrder * correctScore
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if finished {
                resultView
            } else if !running {
                Button("Start shift") {
                    running = true
                    nextOrder()
                }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity)
            } else {
                Text("Order \(orderNumber + 1) of \(totalOrders). Score \(score).")
                    .font(.subheadline.weight(.semibold))
                orderRow
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                drinkGrid
            }
        }
    }

    private var orderRow: some View {
        HStack(spacing: 8) {
            ForEach(Array(order.enumerated()), id: \.offset) { index, drink in
                Text(drink)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(index < stepInOrder
                                ? Color.green.opacity(0.35)
                                : Color.secondary.opacity(0.2))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private var drinkGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()),
                            GridItem(.flexible())],
                  spacing: 10) {
            ForEach(drinks, id: \.self) { drink in
                Button(drink) { tap(drink) }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var resultView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Shift finished.")
                .font(.headline)
            Text("Score \(score) of \(maxScore). Earned \(reward) coins. Wallet: \(viewModel.coins) coins.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private func nextOrder() {
        order = (0..<drinksPerOrder).map { _ in
            drinks.randomElement() ?? drinks[0]
        }
        stepInOrder = 0
    }

    private func tap(_ drink: String) {
        guard running, !finished, stepInOrder < order.count else {
            return
        }
        if drink == order[stepInOrder] {
            score += correctScore
            stepInOrder += 1
            message = "Right drink."
            if stepInOrder >= order.count {
                orderNumber += 1
                if orderNumber >= totalOrders {
                    finished = true
                    running = false
                    reward = viewModel.completeJob(
                        .bartender, score: max(score, 0),
                        maxScore: maxScore)
                } else {
                    message = "Order served. Next order."
                    nextOrder()
                }
            }
        } else {
            score = max(score - wrongPenalty, 0)
            stepInOrder = 0
            message = "Wrong drink. Start this order again."
        }
    }
}

// MARK: - Bottle service brief

/// Route brief. Starting closes the sheet and the route
/// runs in the club: carried sign, gold checkpoint ring,
/// HUD distance and a cancel button.
private struct BottleBriefView: View {
    @ObservedObject var viewModel: GameViewModel
    let onStart: () -> Void
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(VelvetPackStore.text(
                "job.bottleService.brief",
                "Carry the sign from the VIP tables through each checkpoint. Faster routes pay more."))
                .font(.subheadline)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(ClubLayout.bottleRoute.enumerated()),
                        id: \.offset) { index, checkpoint in
                    Text("\(index + 1). \(checkpoint.label)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            if !message.isEmpty {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Button("Start route") {
                if viewModel.startBottleRoute() {
                    onStart()
                } else {
                    message = "Route could not start. It may be on cooldown."
                }
            }
            .buttonStyle(.borderedProminent)
            .frame(maxWidth: .infinity)
        }
    }
}
