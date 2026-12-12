# Privacy Policy — Bindery One

*Last updated: December 2026*

**Bindery One** is a privacy-first, open-source password manager, secure notes app, and encrypted file vault. We do not operate central servers, collect your vault data, sell data, or show ads.

---

## 1. Zero-Knowledge Local Storage
- All passwords, payment cards, secure notes, drawings, and imported files are stored locally on your device and encrypted using **Argon2id** key derivation and **XChaCha20-Poly1305** / **AES-GCM** with **SQLCipher** database encryption.
- Your **Master Passphrase** and **128-bit Secret Key** never leave your device unencrypted and are never transmitted to the developer.

## 2. Bring Your Own Cloud (BYOC) Sync
- If you enable cloud synchronization, your already-encrypted vault (`vault_backup.enc`, `vault_secret_key.enc`, and encrypted `Media/` attachments) is uploaded directly from your device to **your own personal Google Drive (`appDataFolder`) or Microsoft OneDrive** account.
- Authentication uses official OAuth flows with Google / Microsoft. The developer has zero access to your cloud account or your encrypted backups.

## 3. Crash Diagnostics (Opt-In / Toggleable)
- Bindery One includes optional crash reporting via **Sentry** (when configured in official builds) to help diagnose application crashes.
- You can enable or disable **Crash Diagnostics** at any time in **Settings → Preferences → Crash Diagnostics**. No vault contents, passwords, notes, or keys are intentionally included in crash reports.

## 4. In-App Purchases (Tip Jar)
- On Apple App Store and Google Play builds, voluntary Tip Jar purchases are processed entirely by Apple or Google through their native In-App Purchase systems. We do not collect or store your payment details.

## 5. Contact
For privacy questions or security reports, please open an issue on [GitHub Issues](https://github.com/rohitfortune/one-multiplatform/issues) or submit a private report via [GitHub Security Advisories](https://github.com/rohitfortune/one-multiplatform/security/advisories/new).
