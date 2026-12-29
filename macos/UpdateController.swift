import Foundation
import Sparkle

@MainActor
final class AppUpdater: NSObject, ObservableObject, SPUUpdaterDelegate {
    static let shared = AppUpdater()

    @Published private(set) var status = "自动检查已启用"
    @Published private(set) var automaticChecks = true
    @Published private(set) var sessionInProgress = false

#if UI_TEST
    private static let startsUpdater = false
#else
    private static let startsUpdater = true
#endif
    private lazy var updaterController = SPUStandardUpdaterController(
        startingUpdater: Self.startsUpdater,
        updaterDelegate: self,
        userDriverDelegate: nil
    )

    override private init() {
        super.init()
        let updater = updaterController.updater
        automaticChecks = updater.automaticallyChecksForUpdates
        sessionInProgress = updater.sessionInProgress
    }

    var updater: SPUUpdater { updaterController.updater }

    func checkForUpdates() {
        status = "正在检查更新…"
        updaterController.checkForUpdates(nil)
    }

    func setAutomaticChecks(_ enabled: Bool) {
        updater.automaticallyChecksForUpdates = enabled
        automaticChecks = enabled
        status = enabled ? "自动检查已启用" : "自动检查已关闭"
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        sessionInProgress = true
        status = "发现新版本 " + item.displayVersionString
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        sessionInProgress = false
        status = "已是最新版本"
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        sessionInProgress = false
        status = "更新失败：" + error.localizedDescription
    }

    func updater(
        _ updater: SPUUpdater,
        didFinishUpdateCycleFor updateCheck: SPUUpdateCheck,
        error: Error?
    ) {
        sessionInProgress = updater.sessionInProgress
        if let error {
            status = "更新检查结束：" + error.localizedDescription
        } else if !updater.sessionInProgress {
            status = "更新检查完成"
        }
    }
}
