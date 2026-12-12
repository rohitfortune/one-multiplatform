# 🛡️ ONE MULTIPLATFORM — ARCHITECTURE & SECURITY DIRECTIVES FOR AI AGENTS

> **Notice for AI Agents:** This document is the authoritative architectural specification for the **One Multiplatform** vault application. Any AI agent modifying, refactoring, or extending this codebase **must** adhere strictly to the cryptographic standards, security invariants, and UX guidelines established here.

---

## 1. Core Philosophy: Zero-Knowledge & Defense-in-Depth

One is an ultra-secure, multiplatform personal vault (passwords, notes, payment cards, offline files). 
The core principle is **Zero-Knowledge**:
1. Neither cloud providers (Google Drive), nor compromised filesystems, nor GPU cracking clusters can decrypt user data.
2. The user's **Master Passphrase** is never sent over any network and never written to unencrypted disk.
3. Every layer of the application enforces Defense-in-Depth:
   - **At Rest:** SQLCipher full-database encryption + field-level AES-256-GCM.
   - **In Transit / In Cloud:** Double AES-256-GCM encryption before touching Google Drive `appDataFolder`.
   - **In Memory:** Ephemeral session keys zeroed on lock; SQLite database connection explicitly closed on lock.
   - **In OS Shell:** Hardware Secure Enclave / Keystore protection, screen capture prevention (`FLAG_SECURE`), and conditional clipboard sanitization.

---

## 2. Cryptographic Architecture

### 2.1 Key Derivation Function (KDF): Argon2id
* **Algorithm:** Argon2id (hybrid data-independent & data-dependent memory-hard function).
* **Parameters (OWASP standard):**
  - Memory ($m$): **64 MB** ($65,536\text{ KB}$)
  - Iterations ($t$): **3 passes**
  - Parallelism ($p$): **4 threads**
  - Output Key Length: **256 bits** ($32\text{ bytes}$)
  - Salt: **32 bytes** cryptographically secure random bytes
* **Isolate Execution:** Argon2id **must always execute in a background isolate** via `Isolate.run()` returning raw bytes (`Uint8List`) to ensure zero main-thread UI jank, and reconstruct `SecretKey(bytes)` on the main isolate. Never run Argon2id directly on the main UI isolate.

### 2.2 Symmetric Encryption: AES-256-GCM
* **Algorithm:** Authenticated AES-GCM with 256-bit keys (`AesGcm.with256bits()`).
* **Nonce:** 12-byte random nonce per encryption operation. Never reuse a nonce.
* **Authentication Tag (MAC):** 16-byte tag verifying data integrity. Any bit alteration aborts decryption.

### 2.3 The 128-bit Secret Key (Second Factor)
* **Generation:** Generated on first vault setup as a 128-bit random binary string (`SecretKeyData.random(length: 16)`), encoded as Base64URL.
* **Role:** Acts as an unguessable ($2^{128} \approx 3.4 \times 10^{38}$ combinations) second factor.
* **Vault Key Derivation Formula:**
  $$\text{Vault Key} = \text{Argon2id}\big(\text{MasterPassphrase} \mathbin{\Vert} \text{SecretKey},\ \text{Salt},\ m=64\text{MB},\ t=3\big)$$
* **Why it matters:** Even if an attacker steals the encrypted SQLite database file and brute-forces the Master Passphrase, they cannot decrypt the vault without the 128-bit Secret Key.

### 2.4 Passphrase Generation: Diceware (EFF Long Wordlist)
* **Format:** **6-word** passphrase chosen randomly from the EFF 7,776-word dictionary.
* **Entropy:** $\approx 77.5\text{ bits}$ ($7776^6 \approx 2.6 \times 10^{23}$ combinations).
* **Cracking Resilience:** Even against a 1,000-GPU cluster calculating Argon2id, exhaustion requires $\approx 33\text{ billion years}$. Knowing the wordlist provides zero mathematical advantage (Kerckhoffs's principle).

### 2.5 Cryptographically Secure Randomness
* All salts, nonces, PINs, and random bytes must strictly use `Random.secure()`. Never instantiate unseeded `dart:math` `Random()`.

---

## 3. Storage & Key Lifecycle Architecture

```
┌────────────────────────────────────────────────────────────────────────┐
│                          LOCAL STORAGE                                 │
│                                                                        │
│   Hardware Secure Enclave / Keystore (FlutterSecureStorage)           │
│   ├── 'vault_secret_key'          (128-bit Secret Key)                │
│   ├── 'master_password_salt'      (32-byte Salt)                      │
│   ├── 'master_password_verify'    (AES-GCM "VAULT_VALID")             │
│   └── 'biometric_master_password' (OPTIONAL: Only if biometrics ON)   │
│                                                                        │
│   Filesystem (Local App Data Directory)                                │
│   └── secure_vault.sqlite         (Encrypted with SQLCipher)          │
└────────────────────────────────────────────────────────────────────────┘
                                    ▲
                                    │ Automated Sync / Restore
                                    ▼
┌────────────────────────────────────────────────────────────────────────┐
│                       CLOUD SYNC (Google Drive)                        │
│                                                                        │
│   Private appDataFolder (Hidden from Drive UI, isolated to app)        │
│   ├── one_vault_backup.enc        (Encrypted DB payload)              │
│   └── vault_secret_key.enc        (Secret Key ENCRYPTED with Passphrase)
└────────────────────────────────────────────────────────────────────────┘
```

### 3.1 Local Secure Storage
* **Apple (iOS / macOS):** Uses the Apple **Secure Enclave** via Keychain services (`MacOsOptions(usesDataProtectionKeychain: false)`).
* **Android:** Uses the Android **Hardware-backed Keystore / Titan M2 TEE** with `AndroidOptions(resetOnError: true)`. To prevent Keystore desynchronization crashes on reinstall, `AndroidManifest.xml` must set `android:allowBackup="false"`.
* **Windows / Linux:** Uses DPAPI / Libsecret.

### 3.2 Biometric Authentication Rules
1. Biometrics is **disabled by default**.
2. When the user enables biometrics in Settings, the master passphrase is saved into hardware secure storage under `biometric_master_password`.
3. If biometrics is turned off: **The master passphrase is NEVER stored on disk or in keystore.** It only exists in volatile RAM while unlocked.

### 3.3 Zero-Knowledge Google Drive Cloud Sync
* **Single Sync Provider:** Google Drive is the sole cloud sync backend. OneDrive is completely removed from the sync provider layer.
* **Target Folder:** Google Drive's hidden `appDataFolder` (`drive.appdata` scope). It is invisible in standard Google Drive file browsing.
* **Zero-Knowledge Secret Key Cloud Backup:**
  To eliminate the "cloud double-exposure" risk (where a compromised Google account exposes both DB and Secret Key), the Secret Key uploaded to Google Drive is **encrypted with the Master Passphrase**:
  $$\text{CloudSecretKey} = \text{AES-256-GCM}\Big(\text{Argon2id}(\text{MasterPassphrase}, \text{sync\_salt}),\ \text{SecretKey}\Big)$$
  Binary envelope format: `[12-byte Nonce] || [32-byte Salt] || [Ciphertext] || [16-byte MAC Tag]`. Because the envelope encapsulates its own salt and nonce, secondary devices can decrypt the Secret Key using the Master Passphrase alone with zero prior local state or chicken-and-egg dependencies.
  The database backup payload (`vault_backup.enc`) is encrypted directly using the active derived session key `activeKey`, eliminating the need to retain the plaintext passphrase in memory or re-run Argon2id during background sync.
* **Pre-Flight Collision Guard (Dual-Device Secret Key Collision):**
  When connecting Google Drive, the app **must never silently overwrite an existing cloud vault**.
  1. Check if `vault_secret_key.enc` already exists in `appDataFolder`.
  2. If found and differs from local key: **halt sync immediately** and display the resolution dialog:
     - `Switch to Cloud Vault` (Recommended): Prompts for Master Passphrase $P_1$, decrypts cloud Secret Key $K_1$, pulls cloud vault, replaces local dummy vault, and saves $K_1$ in local Keychain.
     - `Merge Both Vaults`: Prompts for Cloud Master Passphrase $P_1$, decrypts cloud vault into memory, merges local records into cloud dataset (preserving Cloud identity $(P_1, K_1)$ as canonical so Device 1 remains compatible), re-keys local database to $(P_1, K_1)$, and uploads merged vault.
     - `Replace Cloud Vault`: Explicit destructive overwrite requiring user to type `"OVERWRITE"`. Pushes local $(P_2, K_2)$ and new database.
     - `Disconnect`: Aborts cloud connection, keeps local vault offline.
* **Google Account Switching:** Users can disconnect or switch Google accounts in Settings at any time without destroying local data. Tapping "Sync" on a new account seamlessly pushes the encrypted vault and encrypted Secret Key to the new identity.

### 3.4 Secret Key Encoding (Crockford's Base32)
* Secret Keys displayed to the user for manual transcription must use **Crockford's Base32** (uppercase alphanumerics excluding ambiguous characters `0/O`, `1/I/L`) formatted in 4-character hyphenated blocks:
  $$\mathbf{A3K9-7M2P-98TX-44BC}$$
* **Error-Tolerant Input Normalization:** When parsing user-entered Secret Keys, always auto-normalize: convert to uppercase, strip hyphens/spaces (`[-\s]`), map `O` $\rightarrow$ `0`, and map `I`, `L` $\rightarrow$ `1`.

---

## 4. Offline Data Sovereignty: `.onevault` Backups

For users who want zero reliance on cloud providers:
1. **Manual Export (`.onevault`):**
   - Packages the SQLCipher database, salt, and verification token into an authenticated encrypted container (`ONEVAULT_V1`).
   - **Two-Factor Decoupling:** The `.onevault` file **NEVER** includes the Secret Key. This ensures that even if an attacker steals an offline backup file, they cannot decrypt it with the Master Passphrase alone.
   - Invokes `SharePlus` or native file picker to save anywhere (USB flash drive, Files app, local Downloads, AirDrop).
   - Before packaging, always executes `PRAGMA wal_checkpoint(TRUNCATE)` to ensure all in-flight WAL transactions are committed.
2. **Manual Import (`.onevault`):**
   - Validates header magic bytes (`ONEVAULT_V1`).
   - If restoring onto a fresh device with no local key: prompts the user for both **Master Passphrase** and **Secret Key** (which the user safely retrieved from *Settings $\rightarrow$ View Secret Key*).
   - Atomically verifies the file by decrypting and checking integrity in memory **before** touching the local database.
   - Once verified, saves the Secret Key into native Hardware Keychain/Keystore and imports the database records.

---

## 5. Process & Memory Hardening

### 5.1 Memory Zeroing on Vault Lock
* Dart strings cannot be manually zeroed due to garbage collection immutability.
* To protect against cold-boot attacks and RAM dumps:
  - `_activeSessionPassword` is **never** held in singleton services.
  - Only `_activeSessionKey` (`SecretKey` object from `cryptography`) is kept in memory.
  - On `lock()`:
    1. `_activeSessionKey` is set to `null`.
    2. `AppDatabase.close()` is called immediately with `PRAGMA cipher_memory_security = ON;` enabled to zero unmanaged C buffer pages in native SQLite memory.
    3. All Riverpod UI state notifiers (`PasswordsNotifier`, `NotesNotifier`, `CardsNotifier`) immediately wipe their in-memory decrypted record lists: `state = const AsyncValue.data([]);` and reset `_searchQuery = '';`.
    4. Zero cleartext passwords, cards, or notes persist in application RAM while locked.

### 5.2 Conditional Clipboard Auto-Cleaner
* Naively clearing the system clipboard after a timer wipes whatever the user might have copied from another app in the meantime.
* **The Invariant:** The clipboard is cleaned conditionally:
  1. Record `_lastCopiedSecret = text`.
  2. Set timer (45 seconds).
  3. When timer fires:
     $$\text{if } (\text{clipboard.text} == \text{_lastCopiedSecret}) \implies \text{clear clipboard;}$$
     $$\text{else } \implies \text{do nothing (preserve user's new clipboard data).}$$
* On Android 13+, flag the clipboard item with `ClipDescription.EXTRA_IS_SENSITIVE = true` to suppress cleartext preview popups.

### 5.3 Screen & Overview Protection
* Wrapped with `SecureApplication` controller:
  - **Android:** Enforces `FLAG_SECURE` at the OS window level (blocks screenshots, video capture, and recent-apps task switcher snapshots).
  - **iOS / macOS:** Displays a secure blur overlay when app resigns active focus or enters background.

### 5.4 Lifecycle-Gated Database & Lock-Sync Invariant
* `databaseProvider` is managed as a lifecycle-gated provider (`AppDatabase?`).
* On cold launch: `databaseProvider` is `null`. Repositories (`PasswordRepository?`, etc.) watch `databaseProvider` and gracefully return `null` when locked. UI Notifiers safely emit empty state without crashing.
* On unlock: `MasterPasswordService` derives the AES session key, instantiates `AppDatabase(openConnection(hexKey))` with `PRAGMA cipher_memory_security = ON;`, and emits the active instance, reactively re-initializing repositories and loading items.
* On lock: `AppLockOverlay` actively invokes `masterPasswordService.lock()`. Active key is zeroed, database is closed (`db.close()`), and `databaseProvider` is set to `null` to flush all SQLite cache pages from RAM.
* Biometric unlock on `AppLockOverlay` must retrieve `biometric_master_password` from Secure Enclave/Keystore and re-derive/re-open the database, ensuring zero keys linger in RAM while locked.

### 5.5 Encrypted Media & Offline File Storage
* All local media attachments (note images, attachments) and offline cloud files must be encrypted with AES-256-GCM using the active vault key prior to being written to disk (`.enc`).
* Decryption occurs ephemerally in RAM or temporary secure cache files which are purged immediately on vault lock.

### 5.6 Atomic Master Passphrase Re-Keying & Biometric Recovery
* When changing the Master Passphrase in Settings:
  1. **Authentication Gate:**
     - If Biometrics is active: User may authenticate via Biometrics (Touch ID / Face ID / Fingerprint) to authorize the change without needing to recall a forgotten old passphrase.
     - If Biometrics is disabled: User must provide their current Master Passphrase.
  2. Derive $V_{\text{new}} = \text{Argon2id}(P_{\text{new}} \parallel K)$.
  3. Re-key local SQLCipher database via `PRAGMA rekey = "x'$newHexKey'"`. If `PRAGMA rekey` throws (e.g. storage error), abort immediately with zero changes to local keys or cloud backups.
  4. Re-encrypt verification token and Secret Key: $E_{P_{\text{new}}}(K)$.
  5. Atomically upload `vault_secret_key.enc` and `one_vault_backup.enc` to Google Drive `appDataFolder`.
  6. Update `biometric_master_password` in Secure Storage.
  7. Multi-device sync: Secondary devices that detect a key change must prompt for $P_{\text{new}}$ before resuming synchronization.

### 5.7 Local Wi-Fi Transfer Sandboxing & Path Traversal Prevention
* Wi-Fi File Transfer is restricted to **Android and iOS** and serves **HTTPS-only** using an ephemeral on-device self-signed ECDSA P-256 certificate (`TlsCertificateHelper`).
* On Android, `WifiTransferService` strictly jails its served root directory to `/storage/emulated/0/OneShared` (requiring storage permission; never falling back to `docDir`). On iOS, it jails to `docDir/OneShared` without enabling `UIFileSharingEnabled`. It must **never** expose the app's root documents directory where `secure_vault.sqlite` resides.
* Authentication uses **Browser QR + App Scan & Approve** only (no PIN fallback), issuing `HttpOnly; Secure; SameSite=Strict` session cookies bound to the client IP with a 15-minute idle timeout and `X-CSRF-Token` validation on uploads.
* Every download and upload request must verify canonical path containment, reject symlinks, and block database/key files (`.sqlite`, `.sqlite-wal`, `.sqlite-shm`, `.db`, `.enc`, `.key`).
* Conflicting upload filenames are auto-renamed rather than silently overwritten.

### 5.8 Telemetry Privacy & Crash Reporting Sanitization
* Sentry telemetry must be strictly privacy-preserving:
  - `options.sendDefaultPii = false;`
  - All stack traces, breadcrumbs, and exception messages must pass through a `beforeSend` sanitizer to strip potential passwords, keys, notes, or card numbers.
  - A user-facing "Anonymous Crash Reporting" toggle in Settings must allow complete disabling of Sentry.

### 5.9 Local Filesystem Permissions (POSIX 0600)
* On Unix platforms (macOS/Linux), all database and key files must be created with strict POSIX permissions `0600` (read/write only by the application process owner).

### 5.10 Atomic Cloud & Backup Restore Verification
* When restoring from Google Drive or `.onevault`, never update local salt, verification tokens, or database records until the backup payload has been completely decrypted, parsed, and verified in memory.
* If any error occurs during decryption or validation, abort immediately with zero changes to local state.

---

## 6. UX Directives for AI Agents

When building or modifying UI screens:
1. **Initial Welcome Screen (`AuthScreen`):**
   Must always offer two clear, non-confusing paths when no local vault exists:
   - `Create New Vault` (Fresh setup with passphrase generator)
   - `Restore Existing Vault` (Restore from Google Drive or Import `.onevault` file)
2. **Passphrase Text Fields:**
   Always disable autocorrect features that corrupt passphrases:
   ```dart
   TextField(
     autocorrect: false,
     enableSuggestions: false,
     textCapitalization: TextCapitalization.none,
     obscureText: _obscure,
     ...
   )
   ```
   Always normalize user input with `.trim().replaceAll(RegExp(r'\s+'), ' ')` and Unicode Normalization Form C (NFC) to ensure cross-platform character encoding consistency.
3. **Secret Key Management:**
   Never block first-time onboarding with mandatory "Emergency Kit" confirmation barriers. Generate the Secret Key silently. Provide an optional `View Secret Key` button in **Settings $\rightarrow$ Security** protected by biometric authentication.
4. **Unlock Screen Brute-Force Rate Limiting:**
   Enforce exponential backoff on invalid unlock attempts (attempts 1–5: normal; attempts 6–9: 30s lockout; 10+: 5min lockout) to prevent physical dictionary attacks.

---

## 7. Verification Checklist for AI Agents

Before submitting any code changes touching cryptography, storage, or sync:
- [ ] Run `dart analyze` — must return **0 errors and 0 warnings**.
- [ ] Ensure no plaintext passwords or secret keys are logged via `print()` or crash reporting.
- [ ] Ensure Argon2id is executed inside `compute()`.
- [ ] Ensure `AppDatabase.close()` is invoked during `lock()`.
- [ ] Ensure all database queries work cleanly on macOS and Android without permission crashes.

