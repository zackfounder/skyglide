/// System Settings panes by spoken name, English and French. Ids read from /System/Library/ExtensionKit/Extensions on macOS 26.
enum Panes {
    private static let table: [(String, [String])] = [
        ("com.apple.Sound-Settings.extension", ["sound", "son"]),
        ("com.apple.Displays-Settings.extension", ["displays", "display", "screen", "moniteurs", "ecran", "ecrans"]),
        ("com.apple.Appearance-Settings.extension", ["appearance", "dark mode", "apparence", "mode sombre"]),
        ("com.apple.Keyboard-Settings.extension", ["keyboard", "clavier"]),
        ("com.apple.Trackpad-Settings.extension", ["trackpad"]),
        ("com.apple.Mouse-Settings.extension", ["mouse", "souris"]),
        ("com.apple.wifi-settings-extension", ["wi-fi", "wifi"]),
        ("com.apple.BluetoothSettings", ["bluetooth"]),
        ("com.apple.Network-Settings.extension", ["network", "reseau"]),
        ("com.apple.Battery-Settings.extension", ["battery", "energy", "batterie", "energie"]),
        ("com.apple.Notifications-Settings.extension", ["notifications"]),
        ("com.apple.Focus-Settings.extension", ["focus", "do not disturb", "concentration", "ne pas deranger"]),
        ("com.apple.Wallpaper-Settings.extension", ["wallpaper", "fond d'ecran"]),
        ("com.apple.Desktop-Settings.extension", ["desktop & dock", "desktop and dock", "dock", "bureau et dock"]),
        ("com.apple.ControlCenter-Settings.extension", ["control center", "control centre", "menu bar", "centre de controle"]),
        ("com.apple.Lock-Screen-Settings.extension", ["lock screen", "ecran verrouille"]),
        ("com.apple.Accessibility-Settings.extension", ["accessibility", "accessibilite"]),
        ("com.apple.settings.PrivacySecurity.extension", ["privacy", "security", "privacy & security", "privacy and security", "confidentialite", "securite", "confidentialite et securite"]),
        ("com.apple.LoginItems-Settings.extension", ["login items", "ouverture"]),
        ("com.apple.Users-Groups-Settings.extension", ["users", "users & groups", "users and groups", "utilisateurs", "utilisateurs et groupes"]),
        ("com.apple.Touch-ID-Settings.extension", ["touch id"]),
        ("com.apple.Localization-Settings.extension", ["language", "language & region", "language and region", "langue", "langue et region"]),
        ("com.apple.Date-Time-Settings.extension", ["date & time", "date and time", "date et heure"]),
        ("com.apple.Software-Update-Settings.extension", ["software update", "updates", "mise a jour", "mise a jour de logiciels"]),
        ("com.apple.settings.Storage", ["storage", "stockage"]),
        ("com.apple.Print-Scan-Settings.extension", ["printers", "printers & scanners", "imprimantes"]),
        ("com.apple.Sharing-Settings.extension", ["sharing", "partage"]),
        ("com.apple.Time-Machine-Settings.extension", ["time machine"]),
        ("com.apple.Siri-Settings.extension", ["siri"]),
        ("com.apple.Spotlight-Settings.extension", ["spotlight"]),
        ("com.apple.SystemProfiler.AboutExtension", ["about", "a propos"]),
        ("com.apple.NetworkExtensionSettingsUI.NESettingsUIExtension", ["vpn"]),
        ("com.apple.Screen-Time-Settings.extension", ["screen time", "temps d'ecran"]),
    ]
    static func id(_ name: String) -> String? {
        let want = AXEyes.fold(name).replacingOccurrences(of: "’", with: "'")
        return table.first { $0.1.contains(want) }?.0
    }
}
