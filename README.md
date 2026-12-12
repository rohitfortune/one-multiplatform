# Bindery One

Bindery One is a highly secure, cross-platform password manager, secure notes application, and file vault built with Flutter and Riverpod. 
It emphasizes complete privacy, giving users full control over their data without requiring a centralized third-party backend for storage.

## ✨ Core Features

### 🔐 Uncompromised Security
- **Military-Grade Encryption**: All your passwords, payment cards, and sensitive notes are encrypted locally on your device using `XChaCha20-Poly1305` before they ever leave your device.
- **Zero-Knowledge Architecture**: Your vault is secured by a single Master Password that is never stored persistently on your device and never sent to any server. If you lose your Master Password, your data is completely unrecoverable.
- **Biometric Authentication**: Conveniently unlock your vault locally using Touch ID, Face ID, or Windows Hello on supported native platforms.

### ☁️ Bring Your Own Cloud (BYOC) Sync
Instead of storing your highly sensitive data on a random company's server, Bindery One syncs your encrypted vault directly to **your own personal Google Drive or Microsoft OneDrive**. 
- **Seamless Merging**: When multiple devices sync to the same cloud account, Bindery One intelligently merges your local changes with remote changes using UUIDs and timestamps, ensuring no data is ever lost.
- **Provider Agnostic**: You can choose Google Drive or OneDrive independently in the settings.

### 🌐 Cross-Platform & Web Viewer
- **Native Apps**: Available natively as lightning-fast applications on iOS, Android, macOS, and Windows.
- **Secure Web Viewer**: Access your vault on the go from any web browser! The web version is strictly a **read-only client** that operates entirely in memory using WebAssembly SQLite (`sqlite3.wasm`). When you close the browser tab, your data instantly ceases to exist locally.

### 📁 Isolated File Manager
Securely import files and documents into your encrypted vault, backed by native OS storage and isolated databases.


---

## 🌩️ Sync Architecture & Multi-Device Topologies

Because Bindery One operates client-side without a central server orchestrating data, synchronization is driven by a decentralized, cryptographically secure engine using **Google Drive `appDataFolder`** (or OneDrive):

### 1. Cloud Storage Envelope & Formats

All cloud backup files are stored within the isolated application storage folder (`appDataFolder`), inaccessible to third-party applications:

- **`vault_backup.enc`**: The primary database backup container.
  ```
  +-------------------------+----------------------------------------+---------------------------------------+
  | 4-byte Big-Endian Length| JSON Metadata Header                   | Encrypted Database Payload            |
  | (jsonLen)               | {"salt": "...", "verification": "..."} | (Passwords, Secure Notes, Cards JSON) |
  +-------------------------+----------------------------------------+---------------------------------------+
  ```
  - **Header Length (4 bytes)**: Big-endian unsigned 32-bit integer indicating the length of the metadata JSON.
  - **Metadata Header**: Contains the 32-byte Base64-encoded `salt` and the encrypted `verification` token (`VAULT_VALID`). Allows zero-risk pre-flight verification before decrypting database contents.
  - **Encrypted Payload**: AES-GCM / XChaCha20-Poly1305 encrypted JSON blob containing records for passwords, notes, and payment cards.
- **`vault_secret_key.enc`**: Secret key envelope storing the user's Crockford-Base32 Secret Key encrypted with their Master Passphrase for fresh device recovery.
- **`Media/` Folder**: Remote directory containing pre-encrypted binary attachments (`.enc`) for secure notes, synchronized incrementally.

### 2. Key Derivation & Encryption

Vault keys are derived on-device:
$$\text{Vault Key} = \text{Argon2id}(\text{Master Passphrase} + \text{Secret Key}, \text{Salt})$$
- **Passphrase**: User-selected master passphrase (minimum 12 characters).
- **Secret Key**: High-entropy 128-bit key formatted in Crockford-Base32.
- **Salt**: 32-byte cryptographically secure random salt unique to each vault.

### 3. Synchronization Decision Matrix

Each sync cycle evaluates three timestamps:
1. `localModifiedTime`: Latest `updatedAt` timestamp among all local passwords, secure notes, and payment cards.
2. `remoteModifiedTime`: Cloud metadata `modifiedTime` for `vault_backup.enc`.
3. `lastSyncTime`: Persisted timestamp of the most recent successful sync.

| Condition | Action | Behavior |
| :--- | :--- | :--- |
| **No remote backup** | `syncToCloud` | Initial upload of local vault. |
| **First sync & empty local DB** | `restoreFromCloud` | Restores remote vault to initialize fresh device. |
| **First sync & non-empty local DB** | Pre-Flight Conflict Guard | Halts and prompts user to choose **Merge Both**, **Overwrite Local**, or **Overwrite Cloud**. |
| **Remote > lastSync & Remote > Local** | `mergeFromCloud` | Downloads remote backup, executes 2-way LWW merge, and pushes merged result back to cloud. |
| **Local > lastSync & Local > Remote** | `syncToCloud` | Uploads local updates to cloud. |
| **Neither is newer** | No-op | Vault is already synchronized. |

### 4. Two-Way Last-Write-Wins (LWW) Merger

When remote and local have concurrent modifications:
- **Timestamp Priority**: Matched by unique ID (`UUIDv4`). Whichever record has the newer `updatedAt` timestamp wins.
- **Tombstone Propagation**: Deletions set `isDeleted = true` with a refreshed `updatedAt` timestamp. Deletions propagate across devices rather than resurrecting deleted records.
- **Deterministic Tie-Breaking**: If local and remote records have identical timestamps down to the millisecond, the **tombstone deletion wins** (`isDeleted = true`) to prevent accidental retention of sensitive data.

### 5. Multi-Device Passphrase Change & Rekey Protection

In multi-device setups (Device 1 and Device 2 connected to the same cloud account), rekeying the master passphrase is guarded against accidental clobbering:

- **No Silent Cloud Overwrites**: Changing the master passphrase on a device rekeys local storage and attempts a standard non-destructive sync. It **never** silently forces an overwrite of the cloud backup.
- **Mismatch Detection**: If Device 1 changed the passphrase to `PasswordB` and pushed it to cloud, Device 2 (still on `PasswordA`) will fail decryption verification (`SecretBoxAuthenticationError`).
- **Cloud Sync Notice**: If sync fails after changing a passphrase locally:
  - **Overwrite Cloud**: Only used if this device is authoritative and the user explicitly confirms replacing the cloud backup with the new passphrase.
  - **Keep Local**: Preserves the existing cloud backup intact, safeguarding against mistyped passwords or accidental overrides of changes made on another device.
- **Manual Resolution in Settings**: When manual **Sync Now** detects a passphrase mismatch, an interactive dialog allows users to safely choose between updating to the cloud passphrase or explicitly overwriting the cloud.

---

## 🏗️ Architecture & Technologies

Bindery One uses a modern Flutter architecture emphasizing security and separation of concerns:

- **State Management**: `flutter_riverpod` is used for predictable, reactive state management across the app.
- **Database Layer**: `drift` provides a robust, type-safe SQLite database. 
  - On native platforms, this uses `drift_sqflite` (physical device storage).
  - On the web, it utilizes `sqlite3.wasm` and an ephemeral in-memory database to guarantee data destruction upon exit.
- **Encryption**: The `cryptography` package provides robust XChaCha20-Poly1305 encryption. Local secure enclaves (Keychain/Keystore) are managed via `flutter_secure_storage`.
- **Dependency Injection**: Services (like `CryptoService`, `CloudSyncService`, `GDriveService`, `OneDriveService`) are injected cleanly via Riverpod providers.
- **Web Compatibility**: Native `dart:io` operations are stubbed out via conditional imports (`io_compat.dart`) allowing seamless compilation across mobile and web without sacrificing native capabilities.

---

## 🚀 Setup & Running Locally

### Prerequisites
- Flutter SDK (3.24+)
- Google Cloud Console Project (for Google Drive Sync)
- Microsoft Azure App Registration (for OneDrive Sync)

### 1. Configure Environment Variables
Copy `.env.example` to `.env` in the root of the project:
```bash
cp .env.example .env
```
Fill in your Google and OneDrive Client IDs (including `GOOGLE_REVERSED_CLIENT_ID`), then sync the iOS/macOS Xcode config:
```bash
./tool/sync_env.sh
```

### 2. Download Dependencies
```bash
flutter pub get
```

### 3. Generate Drift Database Files
Bindery One uses code generation for its robust database layer. Run the build runner to generate the necessary files:
```bash
dart run build_runner build --delete-conflicting-outputs
```

### 4. Setup Web (Optional)
If running on the web, ensure the WebAssembly SQLite binaries are placed in your `web/` directory (these are already included in the repository by default). 

Because Google Identity Services requires strict origin matching, make sure you configure your Google Cloud Console "Authorized JavaScript origins" with a static port (e.g., `http://localhost:5000`) and run Flutter using that port:
```bash
flutter run -d chrome --release --dart-define-from-file=.env --web-port=5000
```

### 5. Run the Native Application
Run the app on your preferred native platform:
```bash
flutter run --dart-define-from-file=.env
```

---

## 🤝 Contributing

Contributions are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md) for guidelines on setting up your environment, submitting pull requests, and reporting security vulnerabilities privately.

---

## 💖 Support the Project

Bindery One is free and open-source software. If you find it useful and would like to support ongoing development:

- **GitHub Sponsors**: [github.com/sponsors/rohitfortune](https://github.com/sponsors/rohitfortune)
- **In-App Tip Jar**: On iOS and Android store builds, voluntary tips are handled through native Consumable In-App Purchases.

---

## 👤 Maintainer & Contact

Maintained by **Rohit** ([LinkedIn](https://www.linkedin.com/in/rohitfortune)).

- **Bugs & Feature Requests**: [GitHub Issues](https://github.com/rohitfortune/one-multiplatform/issues)
- **Questions & Ideas**: [GitHub Discussions](https://github.com/rohitfortune/one-multiplatform/discussions)
- **Security Vulnerabilities**: [GitHub Security Advisories](https://github.com/rohitfortune/one-multiplatform/security/advisories/new) *(please do not report security issues publicly)*
- **Privacy Policy**: See [PRIVACY.md](PRIVACY.md)

---

## 📄 License

This project is licensed under the **GNU General Public License v3.0 (GPL-3.0)** — see the [LICENSE](LICENSE) file for details.

> **Trademarks & Official Builds**: The GPL-3.0 License applies to the source code only and does not grant permission to use the **Bindery One** name, logo, or app icon. Forks or third-party redistributions must remain open-source under GPL-3.0 and use their own branding. Official App Store / Google Play builds and future commercial enhancements may be distributed by the maintainer under separate terms via our [CLA](CONTRIBUTING.md#licensing-cla--trademarks).
