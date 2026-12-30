import KakaoLinearCore
import SwiftUI

/// 정리·재정리에 쓸 AI model을 보여주고 바로 바꾸는 메뉴. 고른 값은 설정에 저장된다.
struct AIModelMenu: View {
  @ObservedObject var state: AppState

  var body: some View {
    Menu {
      Picker("모델", selection: selection) {
        ForEach(options) { model in
          Text(model.name).tag(model.id)
        }
      }
      .pickerStyle(.inline)
      if state.isLoadingAICatalog {
        Text("모델 목록을 불러오는 중…")
      } else if state.aiCatalogError != nil {
        Text("모델 목록을 불러오지 못했습니다")
        Button("다시 불러오기") { Task { await state.refreshAIModel(reloadCatalog: true) } }
      }
      Divider()
      Button("Provider 변경…") { state.showingSettings = true }
    } label: {
      Label(currentName, systemImage: "cpu")
        .labelStyle(.titleAndIcon)
        .lineLimit(1)
        .truncationMode(.middle)
    }
    .disabled(state.isLoading || state.aiConfiguration == nil)
    .help(helpText)
    .accessibilityLabel("정리에 쓸 AI 모델")
    .accessibilityValue(currentName)
  }

  private var configured: String { state.aiConfiguration?.model ?? "" }

  private var options: [AIModelInfo] {
    AIModelChoices(configured: configured, catalog: state.aiCatalog).options
  }

  private var selection: Binding<String> {
    Binding(
      get: { configured },
      set: { id in Task { await state.selectAIModel(id) } }
    )
  }

  private var currentName: String {
    guard let ai = state.aiConfiguration else { return "모델 확인 중…" }
    if let name = options.first(where: { $0.id == ai.model })?.name { return name }
    return ai.provider.usesCLICredential ? "CLI 기본 모델" : "모델 미지정"
  }

  private var helpText: String {
    guard let ai = state.aiConfiguration else { return "AI 설정을 불러오는 중입니다" }
    var text = "\(ai.provider.displayName) · \(currentName)"
    if let vision = ai.visionModel, vision != ai.model { text += "\n사진이 있으면 \(vision) 사용" }
    return text
  }
}
