import AppKit
import Sparkle

/*
 변경 전 정책 - Sparkle delegate가 없어, 시트가 떠 있으면 macOS가 앱 종료를 막아 설치·재실행이 멈췄다.
 변경 후 정책 - 업데이트로 재실행하기 직전에 열린 창과 시트의 종료 막기를 풀어 바로 종료·설치·재실행되게 한다.
 변경 이유 - 업데이트 확인 버튼이 설정 시트 안에 있어, 거기서 업데이트하면 시트를 직접 닫을 때까지 설치가 끝나지 않았다.
 영향 범위 - 업데이트 재실행 때 열려 있는 모든 창·시트. 일반 종료(⌘Q)의 동작은 바뀌지 않는다.
 */
final class UpdateRelaunchDelegate: NSObject, SPUUpdaterDelegate {
  nonisolated func updaterWillRelaunchApplication(_ updater: SPUUpdater) {
    MainActor.assumeIsolated {
      for window in NSApp.windows {
        window.preventsApplicationTerminationWhenModal = false
      }
    }
  }
}
