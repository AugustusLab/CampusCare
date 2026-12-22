import SwiftUI
import PhotosUI
import UserNotifications

struct ProfileView: View {
    @ObservedObject private var model = HealthDataModel.shared
    @EnvironmentObject private var steps: StepReader
    @State private var confirmingReset = false
    // MARK: - 用户信息
    @AppStorage("userName") private var userName: String = "Your name"
    @AppStorage("userSchool") private var userSchool: String = ""
    @AppStorage("userMajor") private var userMajor: String = ""
    @AppStorage("userHeight") private var userHeight: String = ""
    @AppStorage("userWeight") private var userWeight: String = ""
    @AppStorage("userGoal") private var userGoal: String = "Improve Sleep"
    
    // MARK: - 头像
    @State private var selectedImage: UIImage?
    @State private var isImagePickerPresented = false
    
    // MARK: - 通知
    @AppStorage("notificationsEnabled") private var notificationsEnabled: Bool = false
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined
    
    // MARK: - 暗色模式
    @AppStorage("darkModeEnabled") private var darkModeEnabled: Bool = false
    
    // MARK: - 其他状态
    @State private var showingEditSheet = false
    @State private var editField: EditField = .name
    @State private var tempValue: String = ""
    
    enum EditField {
        case name, school, major, height, weight, goal
    }
    
    let goals = ["Improve Sleep", "Study More", "Exercise More", "Eat Healthier", "Reduce Stress", "Drink More Water"]
    
    var body: some View {
        NavigationStack {
            List {
                // MARK: - 头像（可编辑）
                Section {
                    HStack {
                        Spacer()
                        VStack(spacing: 8) {
                            // 头像显示
                            if let image = selectedImage {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 80, height: 80)
                                    .clipShape(Circle())
                                    .overlay(Circle().stroke(Color.pink, lineWidth: 2))
                            } else {
                                Image(systemName: "person.circle.fill")
                                    .font(.system(size: 72))
                                    .foregroundStyle(.pink)
                            }
                            
                            Text(userName)
                                .font(.headline)
                            
                            Text("Tap to change photo")
                                .font(.caption)
                                .foregroundStyle(.pink)
                                .onTapGesture {
                                    isImagePickerPresented = true
                                }
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
                .onTapGesture {
                    isImagePickerPresented = true
                }
                
                // MARK: - 个人信息（可编辑）
                Section("Personal Info") {
                    ProfileRow(label: "Name", value: userName) {
                        editField = .name
                        tempValue = userName
                        showingEditSheet = true
                    }
                    
                    ProfileRow(label: "School", value: userSchool) {
                        editField = .school
                        tempValue = userSchool
                        showingEditSheet = true
                    }
                    
                    ProfileRow(label: "Major", value: userMajor) {
                        editField = .major
                        tempValue = userMajor
                        showingEditSheet = true
                    }
                    
                    ProfileRow(label: "Height", value: userHeight) {
                        editField = .height
                        tempValue = userHeight
                        showingEditSheet = true
                    }
                    
                    ProfileRow(label: "Weight", value: userWeight) {
                        editField = .weight
                        tempValue = userWeight
                        showingEditSheet = true
                    }
                }
                
                // MARK: - 健康目标（可编辑）
                Section("Health goal") {
                    NavigationLink {
                        GoalsEditor(model: model)
                    } label: {
                        Label("健康目标", systemImage: "target")
                            .badge(model.goals.steps.formatted() + " 步")
                    }.accessibilityIdentifier("editDailyGoals")
                    NavigationLink {
                        ZeppSyncView()
                    } label: {
                        Label("华米手表同步", systemImage: "applewatch.radiowaves.left.and.right")
                    }.accessibilityIdentifier("zeppSync")
                    NavigationLink {
                        WatchSourcesView(model: model)
                    } label: {
                        Label("手表与数据来源", systemImage: "arrow.triangle.swap")
                            .badge(model.plan.primary?.title ?? "未选择")
                    }.accessibilityIdentifier("watchSources")
                    HStack {
                        Text("Goal")
                        Spacer()
                        Text(userGoal)
                            .foregroundStyle(.pink)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        editField = .goal
                        tempValue = userGoal
                        showingEditSheet = true
                    }
                }
                
                // MARK: - 设置
                Section("Settings") {
                    NavigationLink { PrivacyCenter(model:model) } label: {
                        Label("数据与隐私", systemImage:"hand.raised.fill")
                    }.accessibilityIdentifier("privacyCenter")
                    // 通知开关
                    Toggle("Notifications", isOn: $notificationsEnabled)
                        .onChange(of: notificationsEnabled) { _, newValue in
                            if newValue {
                                requestNotificationPermission()
                            } else {
                                disableNotifications()
                            }
                        }
                    
                    // 暗色模式开关
                    Toggle("Dark mode", isOn: $darkModeEnabled)

                }
                
                // MARK: - 统计数据
                Section("Your activity") {
                    HStack {
                        Text("Total Check-ins")
                        Spacer()
                        Text("\(model.history.count)")
                            .foregroundColor(.secondary)
                    }
                    
                    HStack {
                        Text("Days Active")
                        Spacer()
                        let days = Set(model.history.map {
                            Calendar.current.startOfDay(for: $0.date)
                        }).count
                        Text("\(days)")
                            .foregroundColor(.secondary)
                    }
                }
                
                // MARK: - 关于
                Section("About") {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text("1.0.0")
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Text("App")
                        Spacer()
                        Text("CampusCare")
                            .foregroundColor(.secondary)
                    }
                }
                
                // MARK: - 退出
                Section {
                    Button(role: .destructive) {
                        confirmingReset = true
                    } label: {
                        Text("Reset All Data")
                            .frame(maxWidth: .infinity)
                            .foregroundColor(.red)
                    }
                }
            }
            .confirmationDialog("Erase all CampusCare data on this iPhone?", isPresented: $confirmingReset) {
                Button("Reset All Data", role: .destructive) {
                    do { try model.eraseLocal() } catch { return }
                    disableNotifications()
                    UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
                    UNUserNotificationCenter.current().removeAllDeliveredNotifications()
                    DeepSeekService.shared.clearHistory()
                    DeepSeekService.shared.configure("")
                    if let domain = Bundle.main.bundleIdentifier {
                        UserDefaults.standard.removePersistentDomain(forName: domain)
                    }
                    ZeppLink.shared.forget()
                    steps.reset()

                }
                Button("Cancel", role: .cancel) {}
            }
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.large)
            .sheet(isPresented: $showingEditSheet) {
                EditSheet(
                    title: editFieldTitle(),
                    value: $tempValue,
                    isGoal: editField == .goal,
                    goals: goals,
                    onSave: {
                        saveEditedValue()
                        showingEditSheet = false
                    }
                )
                .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $isImagePickerPresented) {
                ImagePicker(selectedImage: $selectedImage)
            }
            .onAppear {
                checkNotificationStatus()
                // 加载头像
                loadImage()
            }
        }
    }
    
    // MARK: - Helper Functions
    private func editFieldTitle() -> String {
        switch editField {
        case .name: return "Edit Name"
        case .school: return "Edit School"
        case .major: return "Edit Major"
        case .height: return "Edit Height"
        case .weight: return "Edit Weight"
        case .goal: return "Select Goal"
        }
    }
    
    private func saveEditedValue() {
        switch editField {
        case .name:
            userName = tempValue
        case .school:
            userSchool = tempValue
        case .major:
            userMajor = tempValue
        case .height:
            userHeight = tempValue
        case .weight:
            userWeight = tempValue
        case .goal:
            userGoal = tempValue
        }
    }
    
    // MARK: - 头像
    private func loadImage() {
        if let data = UserDefaults.standard.data(forKey: "userAvatar"),
           let image = UIImage(data: data) {
            selectedImage = image
        }
    }
    
    private func saveImage(_ image: UIImage) {
        if let data = image.jpegData(compressionQuality: 0.8) {
            UserDefaults.standard.set(data, forKey: "userAvatar")
        }
    }
    
    // MARK: - 通知
    private func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, error in
            DispatchQueue.main.async {
                guard notificationsEnabled else { return }
                if granted {
                    notificationsEnabled = true
                    scheduleDailyNotification()
                } else {
                    notificationsEnabled = false
                }
            }
        }
    }
    
    private func checkNotificationStatus() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            DispatchQueue.main.async {
                notificationStatus = settings.authorizationStatus
                if settings.authorizationStatus == .denied {
                    notificationsEnabled = false
                }
            }
        }
    }
    
    private func disableNotifications() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["dailyCheckin"])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["dailyCheckin"])
    }
    
    private func scheduleDailyNotification() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["dailyCheckin"])
        
        let content = UNMutableNotificationContent()
        content.title = "CampusCare Check-in"
        content.body = "How are you feeling today? Take 20 seconds to check in!"
        content.sound = .default
        
        var dateComponents = DateComponents()
        dateComponents.hour = 20
        dateComponents.minute = 0
        
        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
        let request = UNNotificationRequest(identifier: "dailyCheckin", content: content, trigger: trigger)
        
        center.add(request) { error in
            if let error = error {
                print("Notification error: \(error)")
            }
        }
    }
    

}

// MARK: - Profile Row
struct ProfileRow: View {
    let label: String
    let value: String
    let onTap: () -> Void
    
    var body: some View {
        HStack {
            Text(label)
            Spacer()
            Text(value.isEmpty ? "Add" : value)
                .foregroundStyle(.secondary)
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundColor(.gray.opacity(0.5))
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onTap()
        }
    }
}

// MARK: - Edit Sheet
struct EditSheet: View {
    let title: String
    @Binding var value: String
    let isGoal: Bool
    let goals: [String]
    let onSave: () -> Void
    
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                
                if isGoal {
                    Picker("Goal", selection: $value) {
                        ForEach(goals, id: \.self) { goal in
                            Text(goal).tag(goal)
                        }
                    }
                    .pickerStyle(.wheel)
                    .padding(.top, 10)
                } else {
                    TextField("Enter value", text: $value)
                        .textFieldStyle(.roundedBorder)
                        .padding(.horizontal)
                        .padding(.top, 20)
                }
                
                HStack(spacing: 20) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .foregroundColor(.red)
                    
                    Button("Save") {
                        onSave()
                    }
                    .foregroundStyle(.pink)
                    .fontWeight(.semibold)
                    .disabled(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.bottom, 20)
            }
            .padding()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Image Picker
struct ImagePicker: UIViewControllerRepresentable {
    @Binding var selectedImage: UIImage?
    @Environment(\.dismiss) private var dismiss
    
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 1
        
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }
    
    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: ImagePicker
        
        init(_ parent: ImagePicker) {
            self.parent = parent
        }
        
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            
            guard let provider = results.first?.itemProvider else { return }
            
            if provider.canLoadObject(ofClass: UIImage.self) {
                provider.loadObject(ofClass: UIImage.self) { image, _ in
                    DispatchQueue.main.async {
                        if let image = image as? UIImage {
                            self.parent.selectedImage = image
                            // 保存头像
                            if let data = image.jpegData(compressionQuality: 0.8) {
                                UserDefaults.standard.set(data, forKey: "userAvatar")
                            }
                        }
                    }
                }
            }
        }
    }
}

#Preview {
    ProfileView().environmentObject(StepReader())
}
