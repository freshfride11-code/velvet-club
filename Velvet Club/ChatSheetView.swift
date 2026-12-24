//
//  ChatSheetView.swift
//  Velvet Club
//
//  Phase 4 chat: free text plus suggested lines that grow with
//  the relationship, memory hint, stage progress, proposal,
//  block and report. Replies come from the local NPC engine
//  now and the backend model later. No API keys in the client.
//

import SwiftUI

struct ChatSheetView: View {
    @ObservedObject var viewModel: GameViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft: String = ""
    @State private var showSafety: Bool = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                header
                if let notice = viewModel.chatNotice {
                    Text(notice)
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Color.pink.opacity(0.18))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                messageList
                if viewModel.isTyping {
                    Text("\(viewModel.chatNPC.name) is typing")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                suggestedLines
                inputRow
                Text("Local NPC engine. Memory saved on this phone.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle(viewModel.chatNPC.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Safety") { showSafety = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Safety", isPresented: $showSafety) {
                Button("Block \(viewModel.chatNPC.name)", role: .destructive) {
                    viewModel.blockChatNPC()
                }
                Button("Unblock \(viewModel.chatNPC.name)") {
                    viewModel.unblockChatNPC()
                }
                Button("Report harassment") {
                    viewModel.reportChatNPC(reason: "harassment")
                }
                Button("Report explicit content") {
                    viewModel.reportChatNPC(reason: "explicit")
                }
                Button("Cancel", role: .cancel) {}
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
                Text(viewModel.chatStage.rawValue)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.pink.opacity(0.2))
                    .clipShape(Capsule())
            }
            ProgressView(value: viewModel.chatProgress)
            Text("Bond \(viewModel.chatScore) of 100. \(viewModel.chatNextGate)")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let hint = viewModel.chatMemoryHint {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if viewModel.chatStage == .dating {
                Button("Propose") {
                    viewModel.proposeToChatNPC()
                }
                .buttonStyle(.borderedProminent)
                .tint(.pink)
            }
            if viewModel.chatStage == .engaged {
                Button(viewModel.currentVenue == .chapel
                        ? "Marry at the chapel"
                        : "Wedding: go to the chapel") {
                    viewModel.marryChatNPC()
                }
                .buttonStyle(.borderedProminent)
                .tint(.pink)
            }
        }
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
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
                                .foregroundStyle(message.fromPlayer
                                                 ? Color.white : Color.primary)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                            if !message.fromPlayer { Spacer(minLength: 40) }
                        }
                        .id(message.id)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .onChange(of: viewModel.chatMessages.count) { _, _ in
                if let last = viewModel.chatMessages.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
    }

    private var suggestedLines: some View {
        let personality = NPCBrainData.personality(
            for: viewModel.chatNPC.id)
        let lines = personality.map {
            NPCReplyEngine.suggestedLines(
                stage: viewModel.chatStage, personality: $0)
        } ?? []
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(lines, id: \.self) { line in
                    Button(line) {
                        viewModel.sendChatLine(line)
                    }
                    .buttonStyle(.bordered)
                    .disabled(viewModel.isTyping)
                }
            }
        }
    }

    private var inputRow: some View {
        HStack(spacing: 8) {
            TextField("Message \(viewModel.chatNPC.name)", text: $draft)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.send)
                .onSubmit { sendDraft() }
            Button("Send") { sendDraft() }
                .buttonStyle(.borderedProminent)
                .tint(.pink)
                .disabled(draft.trimmingCharacters(
                    in: .whitespaces).isEmpty || viewModel.isTyping)
        }
    }

    private func sendDraft() {
        let line = draft
        draft = ""
        viewModel.sendChatLine(line)
    }
}
