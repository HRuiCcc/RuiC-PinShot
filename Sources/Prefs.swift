//
//  Prefs.swift
//  PinShot
//
//  设置全部落在 UserDefaults 里，不建数据库、不联网。
//

import Cocoa

enum PrefKey {
    static let saveDirectory = "saveDirectory"
    static let useFunctionKeys = "useFunctionKeys"
    static let pinOpacity = "pinOpacity"
}

final class Prefs {
    static let shared = Prefs()

    private let defaults = UserDefaults.standard

    private init() {
        defaults.register(defaults: [
            PrefKey.useFunctionKeys: false,
            PrefKey.pinOpacity: 1.0,
        ])
    }

    var saveDirectory: URL {
        get {
            if let path = defaults.string(forKey: PrefKey.saveDirectory), !path.isEmpty {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
            return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser
        }
        set {
            defaults.set(newValue.path, forKey: PrefKey.saveDirectory)
        }
    }

    /// 是否注册 F1 / F3 / F4（会接管键盘上的亮度/调度中心键，默认关闭）。
    var useFunctionKeys: Bool {
        get { defaults.bool(forKey: PrefKey.useFunctionKeys) }
        set { defaults.set(newValue, forKey: PrefKey.useFunctionKeys) }
    }

    var pinOpacity: CGFloat {
        get { CGFloat(defaults.double(forKey: PrefKey.pinOpacity)) }
        set { defaults.set(Double(newValue), forKey: PrefKey.pinOpacity) }
    }
}
