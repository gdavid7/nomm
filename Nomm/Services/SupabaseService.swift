import Foundation
import Supabase

final class SupabaseService {
    static let shared = SupabaseService()

    let client: SupabaseClient

    private init() {
        // SUPABASE_HOST contains only the hostname (no scheme) because xcconfig
        // treats // as a comment. We prepend "https://" here.
        guard
            let host = Bundle.main.infoDictionary?["SUPABASE_HOST"] as? String, !host.isEmpty,
            let url = URL(string: "https://\(host)"),
            let key = Bundle.main.infoDictionary?["SUPABASE_ANON_KEY"] as? String, !key.isEmpty
        else {
            fatalError("Missing SUPABASE_HOST or SUPABASE_ANON_KEY in Info.plist. Check config.xcconfig.")
        }
        client = SupabaseClient(supabaseURL: url, supabaseKey: key)
    }
}
