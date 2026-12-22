import Foundation
import Testing
@testable import CanifKit

@MainActor
struct ScrollStoreTests {
    /// Réglages enregistrés par canif avant la réécriture (forme exacte relevée sur un Mac).
    private func seedSettings(_ d: UserDefaults) {
        d.set("optionsExist", forKey: "optionsExist")
        for k in ["smooth", "smoothVertical", "smoothHorizontal", "reverse", "reverseVertical", "reverseHorizontal"] {
            d.set(true, forKey: k)
        }
        d.set(false, forKey: "smoothSimTrackpad")
        d.set(19.6014, forKey: "step"); d.set(2.7, forKey: "speed"); d.set(4.35, forKey: "duration")
        d.set(Data(#"{"code":56,"type":"keyboard"}"#.utf8), forKey: "toggle")
        d.set(Data(#"{"code":55,"type":"keyboard"}"#.utf8), forKey: "block")
        d.set(1.0, forKey: "deadZone")
        let apps = #"""
        [{"scroll":{"toggle":{"code":56,"type":"keyboard"},"reverseHorizontal":true,"smoothHorizontal":true,"dash":{"code":58,"type":"keyboard"},"reverseVertical":true,"block":{"code":55,"type":"keyboard"},"smoothSimTrackpad":false,"smoothVertical":true,"deadZone":1,"smooth":true,"step":7.416025000000001,"reverse":true,"duration":2.74,"speed":1},"path":"\/Applications\/BambuStudio.app\/Contents\/MacOS\/BambuStudio","inherit":false,"displayName":""}]
        """#
        d.set(Data(apps.utf8), forKey: "applications")
    }

    @Test func readsExistingSettings() {
        withScratchDefaults { d in
            seedSettings(d)
            let store = ScrollStore(defaults: d)
            #expect(store.global.step == 19.6014)
            #expect(store.global.dash == nil)
            #expect(store.global.toggle == .keyboard(56))
            #expect(store.global.block == .keyboard(55))
            let path = "/Applications/BambuStudio.app/Contents/MacOS/BambuStudio"
            #expect(store.profiles.map(\.id) == [path])
            #expect(!store.inherits(path))
            let s = store.settings(for: path)
            #expect(s.step == 7.416025000000001 && s.speed == 1 && s.duration == 2.74)
            #expect(s.dash == .keyboard(58))
        }
    }

    @Test func freshDomainUsesDefaults() {
        withScratchDefaults { d in
            let store = ScrollStore(defaults: d)
            #expect(store.global == .defaults)
            #expect(store.global.dash == .keyboard(KeyCodes.optionLeft))
            #expect(!store.canReset(nil))
        }
    }

    @Test func firstLaunchSeedsDefaults() {
        withScratchDefaults { d in
            _ = ScrollStore(defaults: d)
            #expect(d.object(forKey: "optionsExist") != nil)
            #expect(d.object(forKey: "smooth") as? Bool == true)
            let again = ScrollStore(defaults: d)
            #expect(again.global == .defaults)
        }
    }

    @Test func savedDomainReadsMissingBoolsAsFalse() {
        withScratchDefaults { d in
            d.set("optionsExist", forKey: "optionsExist")
            let store = ScrollStore(defaults: d)
            #expect(!store.global.smooth && !store.global.reverse)
            #expect(store.global.dash == nil)
            #expect(store.global.deadZone == 1)
        }
    }

    @Test func writesRoundTripAndKeepUnknownFields() throws {
        try withScratchDefaults { d in
            seedSettings(d)
            var apps = try JSONSerialization.jsonObject(with: d.data(forKey: "applications")!) as! [[String: Any]]
            apps[0]["futur"] = "gardé"
            d.set(try JSONSerialization.data(withJSONObject: apps), forKey: "applications")
            let store = ScrollStore(defaults: d)
            let path = store.profiles[0].id
            store.update(for: nil) { $0.step = 12.5; $0.dash = .keyboard(58); $0.toggle = nil }
            store.update(for: path) { $0.speed = 4 }
            let again = ScrollStore(defaults: d)
            #expect(again.global.step == 12.5)
            #expect(again.global.dash == .keyboard(58))
            #expect(again.global.toggle == nil)
            #expect(again.settings(for: path).speed == 4)
            let raw = try JSONSerialization.jsonObject(with: d.data(forKey: "applications")!) as! [[String: Any]]
            #expect(raw[0]["futur"] as? String == "gardé")
        }
    }

    @Test func addedProfileInheritsThenResets() {
        withScratchDefaults { d in
            let store = ScrollStore(defaults: d)
            let path = "/Applications/Essai.app"
            store.addProfile(path: path)
            store.addProfile(path: path)
            #expect(store.profiles.count == 1)
            #expect(store.inherits(path))
            store.update(for: nil) { $0.step = 77 }
            #expect(store.settings(for: path).step == 77)
            #expect(!store.canReset(path))
            store.setInherit(path, false)
            #expect(store.settings(for: path) == .defaults)
            store.update(for: path) { $0.step = 5 }
            #expect(store.canReset(path))
            store.reset(path)
            #expect(store.settings(for: path) == .defaults)
            #expect(store.global.step == 77)
            store.removeProfile(path)
            #expect(store.profiles.isEmpty)
        }
    }

    @Test func allowlistLimitsToListedApps() {
        withScratchDefaults { d in
            let store = ScrollStore(defaults: d)
            let listed = AppIdentity(bundlePath: "/Applications/A.app", executablePath: "/Applications/A.app/Contents/MacOS/A", bundleIdentifier: nil)
            let other = AppIdentity(bundlePath: "/Applications/B.app", executablePath: "/Applications/B.app/Contents/MacOS/B", bundleIdentifier: nil)
            store.addProfile(path: "/Applications/A.app/Contents/MacOS/A")
            #expect(store.effectiveSettings(for: other) != nil)
            store.allowlist = true
            #expect(store.effectiveSettings(for: other) == nil)
            #expect(store.effectiveSettings(for: listed) == store.global)
            #expect(store.effectiveSettings(for: nil) == nil)
            #expect(ScrollStore(defaults: d).allowlist)
        }
    }
}
