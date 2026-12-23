//
//  ChatSheetView.swift
//  Velvet Club
//
//  Chat with the nearest NPC. Replies are local placeholder lines.
//  No backend, no network, no AI model yet. The relationship meter
//  is stored on the device only.
//

import SwiftUI

struct ChatSheetView: View {
    @ObservedObject var viewModel: GameViewModel
    @Environment(\.dismiss) private var dismiss

    private let playerLines = [
        "Hey, I am new here.",
        "Your outfit is great.",
        "What do you think of the music tonight?"
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                header
                messageList
                lineButtons
                Text("Local prototype replies. No backend yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle(viewModel.chatNPC.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(viewModel.chatNPC.role)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(NPCData.stageLabel(forScore: viewModel.chatScore))
                    .font(.subheadline.weight(.semibold))
            }
            ProgressView(value: Double(viewModel.chatScore), total: 100)
            Text("Relationship \(viewModel.chatScore) of 100")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var messageList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if viewModel.chatMessages.isEmpty {
                    Text("Say something to start the conversation.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(viewModel.chatMessages) { message in
                    HStack {
                        if message.fromPlayer { Spacer(minLength: 40) }
                        Text(message.text)
                            .font(.body)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(message.fromPlayer
                                        ? Color.pink.opacity(0.85)
                                        : Color.gray.opacity(0.25))
                            .foregroundStyle(message.fromPlayer ? Color.white : Color.primary)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        if !message.fromPlayer { Spacer(minLength: 40) }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var lineButtons: some View {
        VStack(spacing: 8) {
            ForEach(playerLines, id: \.self) { line in
                Button(line) {
                    viewModel.sendChatLine(line)
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)
            }
        }
    }
}
