import AppKit
import KakaoLinearCore
import SwiftUI

struct SettingsView: View {
  let onSaved: () -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var aiBaseURL = ""
  @State private var aiModel = ""
  @State private var visionModel = ""
  @State private var aiProvider: AIProviderKind = .codexSubscription
  @State private var commandPath = ""
  @State private var availableModels: [AIModelInfo] = []
  @State private var loadingModels = false
  @State private var linearEndpoint = ""
  @State private var linearKey = ""
  @State private var aiKey = ""
  @State private var linearKeySaved = false
  @State private var aiKeySaved = false
  @State private var hotkeyChoice = "option-command-l"
  @State private var agentsMd: String = ""
  @State private var message: String?
  @State private var autoUpdate = false
  private let runtime = KakaoLinearRuntime()

  var body: some View {
    Form {
      Section("권한") {
        HStack {
          Text("KakaoTalk database와 현재 채팅방을 읽기 위한 macOS 권한입니다.")
          Spacer()
          Button("Full Disk Access") { openPrivacy("Privacy_AllFiles") }
          Button("Accessibility") { openPrivacy("Privacy_Accessibility") }
        }
      }
      Section("AGENTS.md") {
        Text("AI 프롬프트에 포함되는 사전지침입니다. 비우면 기본 프롬프트만 사용됩니다.")
          .font(.caption)
          .foregroundStyle(.secondary)
        TextEditor(text: $agentsMd)
          .font(.body.monospaced())
          .frame(height: 160)
          .scrollContentBackground(.visible)
        // 글자수는 입력 폼 아래 별도 행의 우측에 배치해 입력 영역과 겹치지 않게 한다.
        HStack {
          Spacer()
          Text("\(agentsMd.count)자")
            .font(.caption2)
            .foregroundStyle(.tertiary)
        }
      }
      Section("AI Provider") {
        Picker("Provider", selection: Binding(get: { aiProvider }, set: changeProvider)) {
          ForEach(AIProviderKind.allCases) { provider in
            Text(provider.displayName).tag(provider)
          }
        }
        if availableModels.isEmpty {
          TextField("Model  ·  비우면 provider 기본값", text: $aiModel)
        } else {
          Picker("Model", selection: $aiModel) {
            ForEach(availableModels) { model in
              Text(model.name).tag(model.id)
            }
          }
        }
        if loadingModels { ProgressView().controlSize(.small) }
        if aiProvider == .alibabaTokenPlan
          || aiProvider == .liteLLM
          || aiProvider == .openAICompatible
        {
          TextField("Base URL", text: $aiBaseURL)
        }
        if aiProvider == .alibabaTokenPlan
          || aiProvider == .liteLLM
          || aiProvider == .openAICompatible
        {
          TextField("Vision Model (선택)", text: $visionModel)
        }
        if !aiProvider.usesCLICredential {
          LabeledContent("Credential owner", value: aiProvider.credentialOwner)
          SecretStatusField(
            placeholder: "API Key",
            text: $aiKey,
            isSaved: aiKeySaved,
            savedLabel: aiKeySaved ? "설정됨 · 키 입력 시 대체" : (aiKey.isEmpty ? "설정 안 됨" : "설정됨 예정")
          )
          Button("모델 새로고침") { Task { await loadModels() } }
        } else {
          LabeledContent("Credential owner", value: aiProvider.credentialOwner)
          HStack {
            Text(aiProvider.setupHint).font(.callout.monospaced()).textSelection(.enabled)
            Spacer()
            Button("복사") { copy(aiProvider.setupHint) }
          }
          Text("KakaoToLinear는 해당 CLI의 token/OAuth 파일을 읽거나 복사하지 않습니다.")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        if aiProvider.usesCLICredential {
          TextField("CLI path override (선택)", text: $commandPath)
        }
      }
      Section("Linear") {
        TextField("GraphQL Endpoint", text: $linearEndpoint)
        SecretStatusField(
          placeholder: "API Key",
          text: $linearKey,
          isSaved: linearKeySaved,
          savedLabel: linearKeySaved ? "설정됨 · 키 입력 시 대체" : (linearKey.isEmpty ? "설정 안 됨" : "설정됨 예정")
        )
      }
      Section("단축키") {
        Picker("Global Hotkey", selection: $hotkeyChoice) {
          Text("⌥⌘L").tag("option-command-l")
          Text("⌥⌘I").tag("option-command-i")
          Text("⇧⌘L").tag("shift-command-l")
        }
      }
      Section("업데이트") {
        Toggle("자동으로 업데이트 확인", isOn: $autoUpdate)
          .onChange(of: autoUpdate) { _, newValue in
            AppDelegate.shared?.updater.automaticallyChecksForUpdates = newValue
          }
        HStack {
          Button("지금 업데이트 확인…") {
            AppDelegate.shared?.checkForUpdates()
          }
          Spacer()
          if !updaterConfigured {
            Text("업데이트 서버가 아직 구성되지 않았습니다.")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
        }
        // Sparkle은 Developer ID 서명된 앱에서만 업데이트를 확인/설치할 수 있다.
        // (ad-hoc 서명 배포에서는 버튼이 동작해도 업데이트를 받아들이지 않는다)
        Text("자동 업데이트는 Developer ID로 서명된 배포 버전에서 동작합니다.")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      if let message { Text(message).foregroundStyle(.secondary) }
      HStack {
        Spacer()
        Button("취소") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("저장") { Task { await save() } }
          .buttonStyle(.borderedProminent)
          .keyboardShortcut(.defaultAction)
      }
    }
    .formStyle(.grouped)
    .frame(width: 620, height: 620)
    .task { await load() }
  }

  private var updaterConfigured: Bool {
    AppDelegate.shared?.isUpdateConfigured ?? false
  }

  private func load() async {
    do {
      let config = try await runtime.configuration.load()
      autoUpdate = AppDelegate.shared?.updater.automaticallyChecksForUpdates ?? false
      aiProvider = config.ai.provider
      aiBaseURL = config.ai.baseURL
      aiModel = config.ai.model
      visionModel = config.ai.visionModel ?? ""
      commandPath = config.ai.commandPath ?? ""
      linearEndpoint = config.linear.endpoint
      hotkeyChoice = choice(for: config.hotkey)
      // 키 저장 여부 상태 초기화 (비어있으면 "설정 안 됨" 표시)
      aiKeySaved = aiKeyExists(for: config.ai.provider)
      linearKeySaved = (try? runtime.secrets.get(.linearAPIKey)) != nil
      if let saved = config.linear.agentsMd, !saved.isEmpty {
        agentsMd = saved
      } else {
        agentsMd = defaultAgentsMd()
      }
      await loadModels()
    } catch {
      message = error.localizedDescription
    }
  }

  /*
   변경 전 정책 - docs/AGENTS.md(개발 작업 지시서)를 AI 기본 사전지침으로 읽어, 모든 이슈 초안에 개발 지시문이 섞였다.
   변경 후 정책 - 이슈 작성 전용 지침인 docs/ISSUE_GUIDELINES.md를 기본값으로 읽는다. docs/AGENTS.md는 저장소 작업용 문서로만 둔다.
   변경 이유 - 이슈 내용이 개발 지시문(2-pass 분석 구조 개선 요청 등)으로 오염되는 문제를 막기 위해서다.
   영향 범위 - 설정 창의 사전지침 기본값(설정이 비어 있을 때)과 번들 리소스 복사에 적용된다.
   */
  private func defaultAgentsMd() -> String {
    var candidates: [URL] = []
    // 1st: 배포 번들 리소스 (build-app.sh가 docs/ISSUE_GUIDELINES.md를 복사해 넣는다)
    if let bundled = Bundle.main.url(
      forResource: "ISSUE_GUIDELINES", withExtension: "md", subdirectory: "documents")
    {
      candidates.append(bundled)
    }
    // 2nd: 소스 경로 기반 (개발 환경)
    // SettingsView.swift → Views → KakaoLinearApp → Sources → 프로젝트 루트 (상위 4단계)
    let sourceBased = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()  // Views
      .deletingLastPathComponent()  // KakaoLinearApp
      .deletingLastPathComponent()  // Sources
      .deletingLastPathComponent()  // 프로젝트 루트
      .appending(path: "docs/ISSUE_GUIDELINES.md")
    candidates.append(sourceBased)
    // 3rd: 실행 디렉토리 기준
    if let cwd = ProcessInfo.processInfo.environment["PWD"] {
      candidates.append(URL(fileURLWithPath: "\(cwd)/docs/ISSUE_GUIDELINES.md"))
    }
    // 4th: 홈 디렉토리에 사용자가 직접 넣은 경우
    candidates.append(
      FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "docs/ISSUE_GUIDELINES.md")
    )
    for u in candidates {
      if let content = try? String(contentsOf: u, encoding: .utf8),
        !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      {
        return content
      }
    }
    return ""
  }

  /*
   변경 전 정책 - CLI path override는 provider와 무관하게 입력값 그대로 저장했다.
   변경 후 정책 - provider를 바꾸고 path를 손대지 않았으면 이전 provider의 path로 보고 비운다.
   변경 이유 - Codex·Claude가 같은 ai.commandPath를 쓰므로, Codex path가 Claude 실행 파일로 쓰이는 것을 막는다.
   영향 범위 - 설정 창에서 provider를 바꿔 저장할 때의 ai.commandPath. provider가 같거나 path를 직접 고치면 기존과 동일하다.
   */
  private func save() async {
    do {
      var config = try await runtime.configuration.load()
      if config.ai.provider != aiProvider, commandPath == (config.ai.commandPath ?? "") {
        commandPath = ""
      }
      config.ai.provider = aiProvider
      config.ai.baseURL = aiBaseURL
      config.ai.model = aiModel
      config.ai.visionModel = visionModel.isEmpty ? nil : visionModel
      config.ai.commandPath = commandPath.isEmpty ? nil : commandPath
      config.linear.endpoint = linearEndpoint
      config.linear.agentsMd = agentsMd.isEmpty ? nil : agentsMd
      config.hotkey = hotkey(for: hotkeyChoice)
      try await runtime.configuration.save(config)
      if !aiProvider.usesCLICredential, !aiKey.isEmpty {
        try runtime.setAISecret(aiKey, for: aiProvider)
        aiKeySaved = true
        aiKey = ""
      }
      if !linearKey.isEmpty {
        try runtime.secrets.set(linearKey, for: .linearAPIKey)
        linearKeySaved = true
        linearKey = ""
      }
      message = "저장했습니다."
      NotificationCenter.default.post(name: .reloadKakaoLinearHotkey, object: nil)
      onSaved()
      dismiss()
    } catch {
      message = error.localizedDescription
    }
  }

  private func openPrivacy(_ pane: String) {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
      NSWorkspace.shared.open(url)
    }
  }

  private func aiKeyExists(for provider: AIProviderKind) -> Bool {
    if provider.usesCLICredential { return true }  // Codex·Claude는 CLI가 credential을 소유
    return (try? runtime.aiSecret(for: provider)) != nil
  }

  /*
   변경 전 정책 - aiProvider 값이 바뀔 때마다(onChange) model을 provider 기본값으로 되돌렸다. 설정을 열어 저장된 provider를
     채울 때도 실행돼, 저장된 model 대신 기본 model이 보이고 그대로 저장하면 기본값으로 덮어썼다.
   변경 후 정책 - 사용자가 Provider를 직접 바꿨을 때만 model·base URL·key 입력을 새 provider 기준으로 되돌린다.
   변경 이유 - 저장한 model이 설정을 다시 열면 풀려 있어 model 변경이 적용되지 않는 것처럼 동작했다.
   영향 범위 - 설정 화면을 열 때의 model·base URL 표시와 그 뒤의 저장값. Provider를 직접 바꾸는 동작은 기존과 같다.
   */
  private func changeProvider(_ provider: AIProviderKind) {
    guard provider != aiProvider else { return }
    aiProvider = provider
    aiModel = provider.suggestedModel
    availableModels = []
    if !provider.suggestedBaseURL.isEmpty { aiBaseURL = provider.suggestedBaseURL }
    aiKey = ""
    aiKeySaved = aiKeyExists(for: provider)
    Task { await loadModels() }
  }

  private func loadModels() async {
    let provider = aiProvider
    loadingModels = true
    defer { if provider == aiProvider { loadingModels = false } }
    do {
      let catalog = try await AIProviderCatalog().models(
        provider: provider,
        baseURL: aiBaseURL,
        apiKey: aiKey.isEmpty ? try runtime.aiSecret(for: provider) : aiKey,
        configuredModel: aiModel
      )
      // 불러오는 사이 provider를 바꿨으면 이전 provider의 목록은 버린다.
      guard provider == aiProvider else { return }
      let choices = AIModelChoices(configured: aiModel, catalog: catalog)
      availableModels = choices.options
      aiModel = choices.selected
    } catch {
      guard provider == aiProvider else { return }
      availableModels = []
      message = error.localizedDescription
    }
  }

  private func copy(_ value: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(value, forType: .string)
  }

  private func choice(for hotkey: AppConfiguration.Hotkey) -> String {
    if hotkey.keyCode == 34 { return "option-command-i" }
    if hotkey.modifiers == 768 { return "shift-command-l" }
    return "option-command-l"
  }

  private func hotkey(for choice: String) -> AppConfiguration.Hotkey {
    switch choice {
    case "option-command-i": .init(keyCode: 34, modifiers: 2_304)
    case "shift-command-l": .init(keyCode: 37, modifiers: 768)
    default: .init(keyCode: 37, modifiers: 2_304)
    }
  }
}

/*
 변경 전 정책 - API Key SecureField는 placeholder만 있고 저장 여부를 알 수 없었다.
 변경 후 정책 - 저장된 키 여부 상태(isSaved/savedLabel)를 표시하고, 입력 중에는 "설정됨 예정"을 보여준다.
 변경 이유 - 설정창에서 키가 저장됐는지 안 됐는지 사용자가 구분할 수 있어야 한다.
 영향 범위 - AI Provider / Linear 섹션의 API Key 입력 UI.
 */
private struct SecretStatusField: View {
  let placeholder: String
  @Binding var text: String
  let isSaved: Bool
  let savedLabel: String

  var body: some View {
    HStack(spacing: 8) {
      SecureField("\(placeholder)  ·  비우면 기존 값 유지", text: $text)
      statusBadge
    }
  }

  private var statusBadge: some View {
    let (label, color): (String, Color)
    if isSaved {
      label = savedLabel
      color = text.isEmpty ? .green : .orange
    } else {
      label = text.isEmpty ? "설정 안 됨" : "설정됨 예정"
      color = text.isEmpty ? .red : .orange
    }
    return Text(label)
      .font(.caption2.weight(.medium))
      .padding(.horizontal, 6)
      .padding(.vertical, 2)
      .background(color.opacity(0.15))
      .foregroundColor(color)
      .clipShape(Capsule())
      .fixedSize()
  }
}
