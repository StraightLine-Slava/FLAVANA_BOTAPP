import Foundation

enum Config {
    /// Supabase → Project Settings → API
    static let supabaseURL = URL(string: "https://jswwphsuoaupuawygkrn.supabase.co")!
    /// Publishable key: читать и добавлять сигналы (права заданы в supabase/schema.sql)
    static let supabaseAnonKey = "sb_publishable_oC6fpaXFuDx0p_8QqO5YHw_ErsUIhh1"
    /// Telegram ID для кнопки «Позвонить» (открывает чат в приложении Telegram)
    static let telegram: [Person: Int64] = [
        .slava: 5545597967,
        .anya: 1489757670
    ]

    static var isConfigured: Bool {
        !supabaseURL.absoluteString.contains("YOUR-PROJECT") && !supabaseAnonKey.hasPrefix("YOUR")
    }
}
