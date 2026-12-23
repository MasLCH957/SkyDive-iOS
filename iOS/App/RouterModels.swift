import Foundation

/// Direct DeepSeek build: the vision model is DeepSeek V4.1 Flash through
/// DeepSeek's own API (`deepseek-flash` always routes to the latest Flash).
/// Author-measured on OpenRouter 2026-12-22: 10/14 tasks, 0.5s median pace.
extension RouterModel {
    static let tested = [
        RouterModel(id: "deepseek-flash", name: "DeepSeek V4.1 Flash", maker: "DeepSeek", pixels: false,
                    pace: 0.5, passed: 10, cents: 20),
    ]
    static let trials = 14
}
extension RouterSetup.Preset {
    var model: RouterModel { RouterModel.tested[0] }
}
