import SwiftUI

struct AIAssistantView: View {
    @StateObject private var deepSeek = DeepSeekService.shared
    @State private var messages: [ChatMessage] = []
    @State private var inputText = ""
    
    @State private var editingKey = false
    @State private var keyDraft = ""

    struct ChatMessage: Identifiable {
        let id = UUID()
        let text: String
        let isUser: Bool
    }
    
    let quickQuestions = [
        "Why am I so tired today?",
        "What should I eat for dinner?",
        "How can I study better?",
        "Give me health advice"
    ]
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Message List
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            if messages.isEmpty {
                                VStack(alignment: .leading, spacing: 16) {
                                    Text("What’s on your mind?").font(.title2.bold())
                                    Text("DeepSeek receives the messages you send here. Your journal stays private.")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                    ForEach(quickQuestions, id: \.self) { question in
                                        Divider()
                                        Button { sendMessage(question) } label: {
                                            HStack {
                                                Text(question).multilineTextAlignment(.leading)
                                                Spacer()
                                                Image(systemName: "arrow.up.right").foregroundStyle(.secondary)
                                            }.frame(minHeight: 36).contentShape(Rectangle())
                                        }.buttonStyle(.plain)
                                    }
                                }.journalPanel()
                            } else {
                                ForEach(messages) { message in
                                    MessageBubble(message: message)
                                }
                            }
                            if deepSeek.isLoading {
                                HStack {
                                    Spacer()
                                    TypingIndicator()
                                    Spacer()
                                }
                                .padding(.horizontal)
                            }
                        }
                        .padding()
                    }
                    .onChange(of: messages.count) {
                        withAnimation {
                            if let last = messages.last {
                                proxy.scrollTo(last.id, anchor: .bottom)
                            }
                        }
                    }
                }
                
                // Input Area
                HStack(spacing: 12) {
                    TextField("Ask about your health...", text: $inputText)
                        .textFieldStyle(.plain)
                        .padding(12)
                        .background(Color(.systemGray6))
                        .cornerRadius(12)
                        .disabled(deepSeek.isLoading)
                        .onSubmit { sendMessage(inputText) }
                    
                    Button(action: {
                        guard !inputText.isEmpty else { return }
                        sendMessage(inputText)
                    }) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 36))
                            .foregroundColor(inputText.isEmpty || deepSeek.isLoading ? .gray : .pink)
                    }
                    .accessibilityLabel("Send message")
                    .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || deepSeek.isLoading)
                }
                .padding()
                .background(Color(.systemBackground))
                .shadow(color: Color.black.opacity(0.06), radius: 8, x: 0, y: -2)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("AI Coach")
            .navigationBarTitleDisplayMode(.large)
            .sheet(isPresented: $editingKey) {
                NavigationStack {
                    Form {
                        Section("DeepSeek API key · this session only") {
                            SecureField("API key", text: $keyDraft)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                            Text("Messages you send in this chat go to DeepSeek.").font(.caption)
                        }
                        Button("Use key") { deepSeek.configure(keyDraft); editingKey = false }
                            .disabled(keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        Button("Cancel") { editingKey = false }
                    }.navigationTitle("Connect DeepSeek")
                }
                .onDisappear { keyDraft = "" }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("DeepSeek key", systemImage: "key") { editingKey = true }
                        .disabled(deepSeek.isLoading)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: {
                        inputText = ""
                        messages.removeAll()
                        deepSeek.clearHistory()
                    }) {
                        Image(systemName: "trash")
                            .foregroundColor(.red)
                    }.accessibilityLabel("Clear chat").disabled(messages.isEmpty && inputText.isEmpty)
                }
            }
        }
    }
    
    // MARK: - ⭐ 调用 DeepSeek API
    func sendMessage(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !deepSeek.isLoading else { return }
        guard !deepSeek.apiKey.isEmpty else {
            inputText = text
            editingKey = true
            return
        }
        messages.append(ChatMessage(text: text, isUser: true))
        inputText = ""
        
        // 调用 DeepSeek API
        deepSeek.sendMessage(text) { response in
            messages.append(ChatMessage(text: response, isUser: false))
        }
    }
}

// MARK: - UI Components
struct MessageBubble: View {
    let message: AIAssistantView.ChatMessage
    
    var body: some View {
        HStack {
            if message.isUser {
                Spacer()
            }
            
            Text(message.text)
                .font(.body)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(
                    message.isUser ?
                    Color(red: 0.80, green: 0.09, blue: 0.30) : Color(.secondarySystemGroupedBackground)
                )
                .foregroundColor(
                    message.isUser ? .white : .primary
                )
                .cornerRadius(18)
                .shadow(color: Color.black.opacity(0.04), radius: 4, x: 0, y: 2)
                .frame(maxWidth: 480, alignment: message.isUser ? .trailing : .leading)
            
            if !message.isUser {
                Spacer()
            }
        }
    }
}

struct TypingIndicator: View {
    @State private var animation = false
    
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3) { index in
                Circle()
                    .fill(Color.gray.opacity(0.5))
                    .frame(width: 8, height: 8)
                    .scaleEffect(animation ? 1.2 : 0.8)
                    .animation(
                        .easeInOut(duration: 0.6)
                        .repeatForever()
                        .delay(Double(index) * 0.2),
                        value: animation
                    )
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(.systemBackground))
        .cornerRadius(18)
        .shadow(color: Color.black.opacity(0.04), radius: 4, x: 0, y: 2)
        .onAppear { animation = true }
    }
}

#Preview {
    AIAssistantView()
}
