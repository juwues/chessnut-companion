import Coach
import Foundation
import LichessKit
import PlaySession
import Security

enum KeychainKey: String {
    case claudeAPIKey, coachInvitation, lichessToken
}

/// Kleine Hülle um Generic-Password-Einträge.
enum Keychain {
    struct Failure: Error { let status: OSStatus }

    static func data(for key: KeychainKey) -> Data? {
        var query = base(key)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    static func string(for key: KeychainKey) -> String? {
        data(for: key).flatMap { String(data: $0, encoding: .utf8) }
    }

    static func write(_ data: Data, for key: KeychainKey) throws {
        let attributes: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(base(key) as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(base(key).merging(attributes) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    static func write(_ string: String, for key: KeychainKey) throws {
        try write(Data(string.utf8), for: key)
    }

    static func delete(_ key: KeychainKey) throws {
        let status = SecItemDelete(base(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }

    private static func base(_ key: KeychainKey) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: Bundle.main.bundleIdentifier ?? "ChessnutCompanion",
            kSecAttrAccount: key.rawValue,
        ]
    }
}

struct CoachKeychain: CoachSecretStore {
    func secret(for access: CoachAccess) -> String? { Keychain.string(for: key(access)) }

    func setSecret(_ secret: String?, for access: CoachAccess) throws {
        if let secret { try Keychain.write(secret, for: key(access)) } else { try Keychain.delete(key(access)) }
    }

    private func key(_ access: CoachAccess) -> KeychainKey {
        switch access {
        case .invitation: .coachInvitation
        case .claude: .claudeAPIKey
        }
    }
}

/// Das Token liegt in der Keychain, der Name daneben in den Einstellungen. Fehlt eins davon, etwa auf einem neuen iPhone, gilt niemand als angemeldet.
struct LichessKeychain: LichessCredentialStore {
    private static let nameKey = "lichess.name"

    func load() -> LichessCredentials? {
        guard let name = UserDefaults.standard.data(forKey: Self.nameKey).flatMap({ try? JSONDecoder().decode(String.self, from: $0) }),
              let token = Keychain.data(for: .lichessToken).flatMap({ try? JSONDecoder().decode(LichessToken.self, from: $0) }) else { return nil }
        return LichessCredentials(name: name, token: token)
    }

    func save(_ credentials: LichessCredentials?) throws {
        guard let credentials else {
            // Zuerst der Name: Bleibt das Token liegen, ist trotzdem niemand mehr angemeldet.
            UserDefaults.standard.removeObject(forKey: Self.nameKey)
            return try Keychain.delete(.lichessToken)
        }
        let name = try JSONEncoder().encode(credentials.name)
        try Keychain.write(JSONEncoder().encode(credentials.token), for: .lichessToken)
        UserDefaults.standard.set(name, forKey: Self.nameKey)
    }
}
