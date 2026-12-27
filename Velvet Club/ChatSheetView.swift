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
                        .background(HUDTheme.uiColor("chat.notice", fallback: .pink).opacity(VelvetPackStore.number("chat.noticeOpacity", 0.18)))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                messageList
                if viewModel.isTyping,
                   VelvetPackStore.flag("chat.showTyping", true) {
                    Text("\(viewModel.chatNPC.name) \(VelvetPackStore.text("text.chat.typing", "is typing"))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if VelvetPackStore.flag("chat.showSuggestedLines", true) {
                    suggestedLines
                }
                if VelvetPackStore.flag("chat.allowFreeText", true) {
                    inputRow
                }
                if VelvetPackStore.flag("chat.showFooter", true) {
                    Text(VelvetPackStore.text("text.chat.footer", "Local NPC engine. Memory saved on this phone."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
            .navigationTitle(viewModel.chatNPC.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if VelvetPackStore.flag("chat.showSafety", true) {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(VelvetPackStore.text("text.chat.safety", "Safety")) { showSafety = true }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(VelvetPackStore.text("text.common.done", "Done")) { dismiss() }
                }
            }
            .confirmationDialog(VelvetPackStore.text("text.chat.safety", "Safety"), isPresented: $showSafety) {
                Button("\(VelvetPackStore.text("text.chat.block", "Block")) \(viewModel.chatNPC.name)", role: .destructive) {
                    viewModel.blockChatNPC()
                }
                Button("\(VelvetPackStore.text("text.chat.unblock", "Unblock")) \(viewModel.chatNPC.name)") {
                    viewModel.unblockChatNPC()
                }
                Button(VelvetPackStore.text("text.chat.reportHarassment", "Report harassment")) {
                    viewModel.reportChatNPC(reason: "harassment")
                }
                Button(VelvetPackStore.text("text.chat.reportExplicit", "Report explicit content")) {
                    viewModel.reportChatNPC(reason: "explicit")
                }
                Button(VelvetPackStore.text("text.common.cancel", "Cancel"), role: .cancel) {}
            }
        }
        .presentationDetents(VelvetPackStore.flag("chat.largeDetentOnly", false) ? Set<PresentationDetent>([.large]) : Set<PresentationDetent>([.medium, .large]))
    }

    @MainActor private var header: some View {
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
                    .background(HUDTheme.uiColor("chat.stagePill", fallback: .pink).opacity(VelvetPackStore.number("chat.stagePillOpacity", 0.2)))
                    .clipShape(Capsule())
            }
            if VelvetPackStore.flag("chat.showBondProgress", true) {
                ProgressView(value: viewModel.chatProgress)
                Text("\(VelvetPackStore.text("text.chat.bond", "Bond")) \(viewModel.chatScore) \(VelvetPackStore.text("text.chat.bondOf", "of")) \(Int(VelvetPackStore.number("chat.bondMax", 100))). \(viewModel.chatNextGate)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let hint = viewModel.chatMemoryHint,
               VelvetPackStore.flag("chat.showMemoryHint", true) {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if viewModel.chatStage == .dating,
               VelvetPackStore.flag("chat.showPropose", true) {
                Button(VelvetPackStore.text("text.chat.propose", "Propose")) {
                    viewModel.proposeToChatNPC()
                }
                .buttonStyle(.borderedProminent)
                .tint(HUDTheme.uiColor("chat.accent", fallback: .pink))
            }
            if viewModel.chatStage == .engaged,
               VelvetPackStore.flag("chat.showMarry", true) {
                Button(viewModel.currentVenue == .chapel
                        ? VelvetPackStore.text("text.chat.marryAtChapel", "Marry at the chapel")
                        : VelvetPackStore.text("text.chat.goToChapel", "Wedding: go to the chapel")) {
                    viewModel.marryChatNPC()
                }
                .buttonStyle(.borderedProminent)
                .tint(HUDTheme.uiColor("chat.accent", fallback: .pink))
            }
        }
    }

    @MainActor private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if viewModel.chatMessages.isEmpty {
                        Text(VelvetPackStore.text("text.chat.empty", "Say something to start the conversation."))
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
                                            ? HUDTheme.uiColor("chat.playerBubble", fallback: .pink).opacity(VelvetPackStore.number("chat.playerBubbleOpacity", 0.85))
                                            : HUDTheme.uiColor("chat.npcBubble", fallback: .gray).opacity(VelvetPackStore.number("chat.npcBubbleOpacity", 0.25)))
                                .foregroundStyle(message.fromPlayer
                                                 ? Color.white : Color.primary)
                                .clipShape(RoundedRectangle(cornerRadius: CGFloat(VelvetPackStore.number("chat.bubbleCornerRadius", 14))))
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

    @MainActor private var suggestedLines: some View {
        let personality = NPCBrainData.personality(
            for: viewModel.chatNPC.id)
        let engineLines = personality.map {
            NPCReplyEngine.suggestedLines(
                stage: viewModel.chatStage, personality: $0)
        } ?? []
        // Pack dialogue wins: per-stage lines first, then
        // a general set, then the lists entry, then the
        // engine's own suggestions.
        let lines = VelvetPackStore.config.dialogue[
                "chat.suggested.\(viewModel.chatStage.rawValue)"]
            ?? VelvetPackStore.config.dialogue["chat.suggested"]
            ?? VelvetPackStore.list("chat.suggestedLines", engineLines)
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

    @MainActor private var inputRow: some View {
        HStack(spacing: 8) {
            TextField("\(VelvetPackStore.text("text.chat.messagePlaceholder", "Message")) \(viewModel.chatNPC.name)", text: $draft)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.send)
                .onSubmit { sendDraft() }
            Button(VelvetPackStore.text("text.chat.send", "Send")) { sendDraft() }
                .buttonStyle(.borderedProminent)
                .tint(HUDTheme.uiColor("chat.accent", fallback: .pink))
                .disabled(draft.trimmingCharacters(
                    in: .whitespaces).isEmpty || viewModel.isTyping)
        }
    }

    @MainActor
    private func sendDraft() {
        let maxCharacters = Int(VelvetPackStore.number("chat.maxCharacters", 0))
        let line = maxCharacters > 0
            ? String(draft.prefix(maxCharacters)) : draft
        draft = ""
        viewModel.sendChatLine(line)
    }
}
