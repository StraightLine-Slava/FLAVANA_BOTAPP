import Foundation

/// Заполни три вещи перед сборкой (см. README).
enum Config {
    /// Supabase → Project Settings → API → Project URL
    static let supabaseURL = URL(string: "https://YOUR-PROJECT.supabase.co")!
    /// Supabase → Project Settings → API → anon public key
    static let supabaseAnonKey = "YOUR-ANON-KEY"
    /// Ники в Telegram без @ — для кнопки «Позвонить»
    static let telegram: [Person: String] = [
        .slava: "your_slava_username",
        .anya: "your_anya_username"
    ]

    static var isConfigured: Bool {
        !supabaseURL.absoluteString.contains("YOUR-PROJECT") && !supabaseAnonKey.hasPrefix("YOUR")
    }
}
