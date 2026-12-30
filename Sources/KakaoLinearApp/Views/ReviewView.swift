import KakaoLinearCore
import SwiftUI

struct ReviewView: View {
  @ObservedObject var state: AppState
  @State private var confirmingCancel = false

  /*
   변경 전 정책: AI 검토 화면에는 원문 보기/재정리/확정만 있어 draft를 버리고 흐름을 끝내는 경로가 없었다(창 닫기뿐).
   변경 후 정책: "취소" → 확인 대화상자(폐기/아니오) → 폐기 시 draft·원문·선택 메시지를 비우고 채팅방 선택으로 돌아간다(AppState.reset, 완료 화면 "새 이슈 만들기"와 동일).
   변경 이유: AI 정리 결과를 쓰지 않기로 했을 때 이슈 생성 없이 폐기할 수 있어야 함(대장님 제보 2026-12-02). 확인 대화상자는 오 클릭 방지(대장님 요청 2026-12-02).
   영향 범위: Review 화면에 secondary 버튼 1개와 확인 대화상자 추가. reset 동작과 다른 화면 흐름은 무변경. Linear 생성 화면에도 같은 취소 추가.
   */
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        Text("AI 정리 결과").font(.title2.bold())
        Text("원문은 고정되어 있고, 아래 draft만 수정됩니다.")
          .foregroundStyle(.secondary)
        GroupBox("제목") {
          TextField("이슈 제목", text: binding(\.title)).textFieldStyle(.roundedBorder)
        }
        GroupBox("요약") {
          TextEditor(text: binding(\.summary)).frame(minHeight: 80)
        }
        GroupBox("요청사항") {
          TextEditor(text: listBinding(\.requirements)).frame(minHeight: 110)
        }
        GroupBox("완료 조건") {
          TextEditor(text: listBinding(\.acceptanceCriteria)).frame(minHeight: 110)
        }
        GroupBox("확인 필요") {
          TextEditor(text: listBinding(\.questions)).frame(minHeight: 70)
        }
        if let source = state.source {
          GroupBox("첨부") {
            VStack(alignment: .leading) {
              ForEach(source.resolvedAttachments, id: \.attachment.id) { item in
                Label(
                  item.attachment.originalName ?? item.fileURL.lastPathComponent,
                  systemImage: "paperclip")
              }
              ForEach(source.attachmentFailures, id: \.attachmentId) { failure in
                Label("\(failure.attachmentId) · 원본 확보 실패", systemImage: "exclamationmark.triangle")
                  .foregroundStyle(.orange)
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
        if let evidence = state.evidence, !evidence.attachmentInsights.isEmpty {
          GroupBox("AI가 본 첨부 분석") {
            VStack(alignment: .leading, spacing: 10) {
              ForEach(evidence.attachmentInsights, id: \.attachmentId) { insight in
                VStack(alignment: .leading, spacing: 4) {
                  Label(
                    "\(insight.attachmentId) (\(insight.type))",
                    systemImage: "vision.pro"
                  )
                  .font(.caption.bold())
                  ForEach(insight.observations, id: \.self) { observation in
                    Text("• \(observation)").font(.caption)
                  }
                  if !insight.ambiguities.isEmpty {
                    ForEach(insight.ambiguities, id: \.self) { ambiguity in
                      Label("\(ambiguity)", systemImage: "questionmark.circle")
                        .font(.caption).foregroundStyle(.orange)
                    }
                  }
                }
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
        GroupBox("추가/수정 지시") {
          VStack(alignment: .leading, spacing: 8) {
            TextField("예: PC 범위는 제외하고 태블릿 완료 조건을 추가해", text: $state.revisionInstruction)
              .textFieldStyle(.roundedBorder)
            HStack {
              Text("재정리 모델").foregroundStyle(.secondary)
              AIModelMenu(state: state).frame(maxWidth: 320, alignment: .leading)
              Spacer()
            }
            HStack {
              Button("원문 보기") { state.showingSource = true }
              Button("취소") { confirmingCancel = true }
              Spacer()
              Button("재정리") { Task { await state.revise() } }
                .disabled(
                  state.revisionInstruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
              Button("확정") { Task { await state.prepareLinear() } }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
          }
        }
      }
      .padding(20)
    }
    .confirmationDialog(
      "draft를 폐기할까요?", isPresented: $confirmingCancel, titleVisibility: .visible
    ) {
      Button("폐기", role: .destructive) { Task { await state.reset() } }
      Button("아니오", role: .cancel) {}
    } message: {
      Text("AI 정리 결과와 선택한 메시지가 버려지고 채팅방 선택으로 돌아갑니다. 되돌릴 수 없습니다.")
    }
  }

  private func binding(_ keyPath: WritableKeyPath<IssueDraft, String>) -> Binding<String> {
    Binding(
      get: { state.draft?[keyPath: keyPath] ?? "" },
      set: { state.draft?[keyPath: keyPath] = $0 }
    )
  }

  private func listBinding(_ keyPath: WritableKeyPath<IssueDraft, [String]>) -> Binding<String> {
    Binding(
      get: { state.draft?[keyPath: keyPath].joined(separator: "\n") ?? "" },
      set: { value in
        state.draft?[keyPath: keyPath] = value.split(separator: "\n").map(String.init)
      }
    )
  }
}
