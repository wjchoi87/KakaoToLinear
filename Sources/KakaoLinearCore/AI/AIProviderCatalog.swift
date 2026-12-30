import Foundation

public struct AIProviderInfo: Codable, Equatable, Identifiable, Sendable {
  public let id: String
  public let name: String
  public let setupHint: String
  public let supportsImages: Bool

  public init(kind: AIProviderKind) {
    id = kind.rawValue
    name = kind.displayName
    setupHint = kind.setupHint
    supportsImages = kind != .openCodeFree
  }
}

public struct AIModelInfo: Codable, Equatable, Identifiable, Sendable {
  public let id: String
  public let name: String

  public init(id: String, name: String) {
    self.id = id
    self.name = name
  }
}

/*
 변경 전 정책 - 저장된 model이 provider 목록에 없으면 설정 화면이 말없이 목록의 첫 model로 바꿨다.
 변경 후 정책 - 저장된 model은 목록에 없어도 선택지 맨 앞에 넣어 유지한다. 저장된 model이 비어 있을 때만 목록의 첫 model을 고른다.
 변경 이유 - 사용자가 저장한 model이 설정 화면을 여는 것만으로 다른 model로 바뀌면 안 된다.
 영향 범위 - 설정 화면과 정리 화면의 model 선택지. CLI의 `ai models` 출력은 그대로다.
 */
public struct AIModelChoices: Equatable, Sendable {
  public let selected: String
  public let options: [AIModelInfo]

  public init(configured: String, catalog: [AIModelInfo]) {
    if catalog.contains(where: { $0.id == configured }) {
      selected = configured
      options = catalog
    } else if configured.isEmpty {
      selected = catalog.first?.id ?? ""
      options = catalog
    } else {
      selected = configured
      options = [AIModelInfo(id: configured, name: configured)] + catalog
    }
  }
}

public struct AIProviderCatalog: Sendable {
  private let session: URLSession

  public init(session: URLSession = .shared) {
    self.session = session
  }

  public func providers() -> [AIProviderInfo] {
    AIProviderKind.allCases.map(AIProviderInfo.init)
  }

  public func models(
    provider: AIProviderKind,
    baseURL: String,
    apiKey: String?,
    configuredModel: String = ""
  ) async throws -> [AIModelInfo] {
    switch provider {
    case .codexSubscription:
      return configuredModel.isEmpty
        ? [AIModelInfo(id: "", name: "Codex CLI 기본 모델")]
        : [AIModelInfo(id: configuredModel, name: configuredModel)]
    case .claudeSubscription:
      // Claude Code CLI model alias. 빈 값은 CLI 기본 모델(구독 플랜 설정)을 따른다.
      var models = [
        AIModelInfo(id: "", name: "Claude CLI 기본 모델"),
        AIModelInfo(id: "opus", name: "opus"),
        AIModelInfo(id: "sonnet", name: "sonnet"),
      ]
      if !models.contains(where: { $0.id == configuredModel }) {
        models.append(AIModelInfo(id: configuredModel, name: configuredModel))
      }
      return models
    case .openCodeFree:
      guard let apiKey, !apiKey.isEmpty else {
        throw KakaoLinearError.permission("OpenCode API key가 없습니다. kakao-linear auth ai를 실행해주세요.")
      }
      return try await OpenCodeFreeCatalog(session: session).models(apiKey: apiKey)
    case .alibabaTokenPlan:
      guard let apiKey, !apiKey.isEmpty else {
        throw KakaoLinearError.permission(
          "Alibaba Token Plan key가 없습니다. API key를 입력한 뒤 모델 새로고침을 누르세요."
        )
      }
      return try await openAIModels(baseURL: baseURL, apiKey: apiKey)
    case .liteLLM, .openAICompatible:
      return try await openAIModels(baseURL: baseURL, apiKey: apiKey)
    }
  }

  private func openAIModels(baseURL: String, apiKey: String?) async throws -> [AIModelInfo] {
    guard let base = URL(string: baseURL),
      ["http", "https"].contains(base.scheme?.lowercased())
    else {
      throw KakaoLinearError.invalidInput("AI provider base URL이 올바르지 않습니다.")
    }
    var request = URLRequest(url: base.appending(path: "models"))
    request.timeoutInterval = 15
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    if let apiKey, !apiKey.isEmpty {
      request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
    }
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
      throw KakaoLinearError.aiProvider("AI provider model catalog 요청에 실패했습니다.")
    }
    guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
      let entries = root["data"] as? [[String: Any]]
    else {
      throw KakaoLinearError.aiProvider("AI provider model catalog 형식이 올바르지 않습니다.")
    }
    let models = entries.compactMap { entry -> AIModelInfo? in
      guard let id = entry["id"] as? String, !id.isEmpty else { return nil }
      return AIModelInfo(id: id, name: id)
    }.sorted { $0.id < $1.id }
    guard !models.isEmpty else {
      throw KakaoLinearError.aiProvider("AI provider가 사용 가능한 model을 반환하지 않았습니다.")
    }
    return models
  }
}
