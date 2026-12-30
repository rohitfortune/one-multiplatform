# Contributing to Bindery One

Thank you for your interest in contributing to **Bindery One**! Whether you are fixing a bug, improving documentation, or proposing a new feature, your help is welcome.

---

## Security Vulnerabilities

Because Bindery One is a password manager and encrypted vault, **please do not open public GitHub issues for security vulnerabilities**.

Instead, report security issues privately via GitHub Security Advisories (`https://github.com/rohitfortune/one-multiplatform/security/advisories/new`) or by contacting the maintainer directly. Please include steps to reproduce, affected platforms, and any relevant details so we can investigate and patch the issue before disclosure.

---

## Getting Started

1. **Fork and clone** the repository:
   ```bash
   git clone https://github.com/<your-username>/one-multiplatform.git
   cd one-multiplatform
   ```
2. **Configure environment variables**:
   ```bash
   cp .env.example .env
   ```
   Fill in your own Google / OneDrive client IDs if you are testing cloud sync.
3. **Install dependencies and generate Drift code**:
   ```bash
   flutter pub get
   dart run build_runner build --delete-conflicting-outputs
   ```
4. **Verify your setup**:
   ```bash
   flutter analyze
   flutter test
   ```

---

## Making Changes

- Create a focused branch from `develop` (e.g., `fix/clipboard-timeout` or `feat/tip-jar`) and open your Pull Request targeting **`develop`**.
- Follow the existing Flutter/Riverpod architecture and `analysis_options.yaml` lint rules.
- Keep cryptographic, sync, and database changes well-tested. Never commit `.env` files, API secrets, or keystores.
- Run `flutter analyze` and `flutter test` before opening a Pull Request.

---

## Pull Request Process

1. Ensure your branch is up to date with `develop` and all tests/lints pass.
2. Open a Pull Request targeting **`develop`** with a clear summary of **what** changed, **why**, and **how** it was tested (including platforms tested: iOS, Android, macOS, Windows, or Web).
3. Address any review feedback cleanly.

---

## Licensing, CLA & Trademarks

- **Code License (GPL-3.0)**: This project is licensed under the [GNU General Public License v3.0 (GPL-3.0)](LICENSE). Any third-party distribution of this code or derivative works must remain open-source under GPL-3.0.
- **Contributor License Agreement (CLA)**: By submitting a Pull Request or other contribution to this repository, you confirm that you have the right to submit it and you grant the project maintainer (`rohitfortune`) a perpetual, worldwide, non-exclusive, no-charge, royalty-free, irrevocable copyright and patent license to reproduce, prepare derivative works of, publicly display, publicly perform, sublicense, and distribute your contribution under **GPL-3.0** as well as alternative/commercial terms (including official Apple App Store and Google Play Store distributions and future proprietary enhancements).
- **Trademarks & Branding**: The GPL-3.0 License applies to the source code only and does not grant rights to the **Bindery One** name, logo, or app icon. If you fork and distribute your own builds (including on app stores), please use a distinct app name and icon.
