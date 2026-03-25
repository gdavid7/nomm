import Foundation
import Supabase

final class SupabaseService {
    static let shared = SupabaseService()

    let client: SupabaseClient

    /// True when credentials were loaded successfully from config.xcconfig.
    let isConfigured: Bool

    private init() {
        // SUPABASE_HOST contains only the hostname (no scheme) because xcconfig
        // treats // as a comment. We prepend "https://" here.
        if let host = Bundle.main.infoDictionary?["SUPABASE_HOST"] as? String, !host.isEmpty,
           let url = URL(string: "https://\(host)"),
           let key = Bundle.main.infoDictionary?["SUPABASE_ANON_KEY"] as? String, !key.isEmpty {
            client = SupabaseClient(supabaseURL: url, supabaseKey: key)
            isConfigured = true
        } else {
            // Provide a dummy client so the app can launch (e.g. SwiftUI previews, tests).
            // All network calls will fail gracefully instead of crashing.
            client = SupabaseClient(
                supabaseURL: URL(string: "https://placeholder.supabase.co")!,
                supabaseKey: "placeholder"
            )
            isConfigured = false
            #if DEBUG
            print("⚠️ [SupabaseService] Missing SUPABASE_HOST or SUPABASE_ANON_KEY in Info.plist. Check config.xcconfig.")
            #else
            assertionFailure("Missing SUPABASE_HOST or SUPABASE_ANON_KEY in Info.plist. Check config.xcconfig.")
            #endif
        }
    }
}
