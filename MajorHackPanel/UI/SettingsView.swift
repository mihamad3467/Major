import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @State private var apiKeyInput = ""
    @State private var modelInput = ""
    @State private var adminCodeInput = ""
    @State private var status = ""
    @State private var liveModels: [String] = []
    @State private var loadingModels = false

    var body: some View {
        NavigationStack {
            List {
                // Admin Mode Section
                Section("وضع المشرف (Admin Mode)") {
                    HStack {
                        Text("الحالة الحالية")
                        Spacer()
                        Text(store.isAdminMode ? "👑 مشرف مفعّل" : "👤 مستخدم عادي")
                            .font(.caption.weight(.bold))
                            .foregroundColor(store.isAdminMode ? .yellow : .secondary)
                    }
                    if store.isAdminMode {
                        Button("قفل وضع المشرف والعودة لمستخدم عادي", role: .destructive) {
                            store.exitAdminMode()
                            status = "تم قفل وضع المشرف."
                        }
                    } else {
                        SecureField("أدخل رمز المشرف", text: $adminCodeInput)
                            .autocapitalization(.allCharacters)
                            .disableAutocorrection(true)
                        Button("تفعيل وضع المشرف") {
                            if store.verifyAdminCode(adminCodeInput) {
                                adminCodeInput = ""
                                status = "تم تفعيل وضع المشرف بنجاح — الآن كل الوكلاء يعرفونك كالمشرف!"
                            } else {
                                status = "رمز المشرف غير صحيح."
                            }
                        }
                        .foregroundColor(store.activeTheme.accent)
                    }
                }

                Section("Google Gemini API (مخزّن في Keychain)") {
                    HStack {
                        Text("الحالة")
                        Spacer()
                        Text(store.apiKeyConfigured ? KeychainStore.masked(store.currentAPIKey()) : "غير مضاف")
                            .font(.caption.monospaced())
                            .foregroundColor(store.apiKeyConfigured ? .green : .orange)
                    }
                    SecureField("ألصق مفتاح Gemini API هنا", text: $apiKeyInput)
                    Button("حفظ المفتاح بأمان") {
                        store.saveAPIKey(apiKeyInput)
                        apiKeyInput = ""
                        status = "تم الحفظ في Keychain."
                    }
                    .foregroundColor(store.activeTheme.accent)
                }

                Section("النموذج الافتراضي لجميع الـ 108 وكيل") {
                    TextField("gemini-3.5-flash-lite", text: $modelInput)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Button("تطبيق هذا النموذج على جميع الوكلاء") {
                        store.applyModelToAllAgents(modelInput)
                        status = "تم تحديث جميع الـ 108 وكيل إلى: \(modelInput)"
                    }
                    .foregroundColor(store.activeTheme.accent)

                    Button {
                        Task {
                            loadingModels = true
                            do {
                                liveModels = try await store.gemini.listModels(apiKey: store.currentAPIKey())
                                status = "تم جلب \(liveModels.count) نموذج متاح من Google!"
                            } catch {
                                status = error.localizedDescription
                            }
                            loadingModels = false
                        }
                    } label: {
                        HStack {
                            Text("تحديث النماذج المتاحة من Google")
                            if loadingModels { Spacer(); ProgressView() }
                        }
                    }

                    if !liveModels.isEmpty {
                        ForEach(liveModels, id: \.self) { m in
                            Button {
                                modelInput = m
                                store.applyModelToAllAgents(m)
                                status = "تم اختيار وتطبيق \(m) على كل الوكلاء!"
                            } label: {
                                HStack {
                                    Text(m).font(.caption.monospaced()).foregroundColor(store.activeTheme.text)
                                    Spacer()
                                    if store.globalModel == m {
                                        Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                                    }
                                }
                            }
                        }
                    }
                }

                Section("البحث والمحادثات") {
                    Toggle("تفعيل بحث Google داخل الوكلاء افتراضياً", isOn: $store.globalWebSearch)
                        .tint(store.activeTheme.accent)
                        .onChange(of: store.globalWebSearch) { _ in store.persist() }
                    Button("مسح جميع سجلّات المحادثات", role: .destructive) {
                        store.clearAllHistories()
                        status = "تم مسح جميع المحادثات."
                    }
                }

                if !status.isEmpty {
                    Section("الحالة") {
                        Text(status).font(.caption).foregroundColor(store.activeTheme.accent)
                    }
                }

                Section("المطور") {
                    Link("حساب المطور الرسمي على تلغرام (@Maj_ors0)", destination: URL(string: store.devTelegramURL)!)
                        .foregroundColor(store.activeTheme.accent)
                }
            }
            .scrollContentBackground(.hidden)
            .background(store.activeTheme.background.ignoresSafeArea())
            .navigationTitle("الإعدادات")
            .onAppear { modelInput = store.globalModel }
        }
    }
}
