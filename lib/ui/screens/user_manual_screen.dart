import 'package:flutter/material.dart';

class UserManualScreen extends StatelessWidget {
  const UserManualScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('User Manual'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: const [
          _ManualSection(
            title: 'Master Password',
            icon: Icons.key,
            content:
                'Your master password is the only key to your vault. It encrypts all your passwords, notes, and media using local AES-256 encryption. We do not store your master password anywhere. If you lose it, your data cannot be recovered.',
          ),
          _ManualSection(
            title: 'Cloud Synchronization',
            icon: Icons.cloud_sync,
            content:
                'Bindery One syncs your encrypted vault directly to your personal Google Drive appDataFolder (an isolated space hidden from third-party apps). All passwords, cards, notes, and media attachments are encrypted on-device with your Vault Key before leaving your device.\n\n'
                '• Auto Sync: Automatically syncs your vault whenever you resume the app or make updates. If a sync fails (e.g. network issue or passphrase mismatch), Auto Sync disables itself automatically to prevent continuous error loops. When you re-enable Auto Sync in Settings, Bindery One tests synchronization first; if it fails, it keeps Auto Sync off and prompts you to check your master passphrase.\n\n'
                '• Sync Now: Tap "Sync Now" in Settings > Cloud Sync anytime to trigger an immediate two-way synchronization.\n\n'
                '• Two-Way Merge: Uses Last-Write-Wins (LWW) based on item timestamps. Deleted items use tombstones so deletions propagate across all your devices without resurrecting.',
          ),
          _ManualSection(
            title: 'Managing Sync & Passphrase Changes',
            icon: Icons.lock_reset_rounded,
            content:
                'Because Bindery One uses zero-knowledge encryption, your Master Passphrase and Secret Key form the encryption key for all backups.\n\n'
                '• Changing Passphrase on Device 1: Rekeying your passphrase rekeys your local vault and attempts a standard sync. It will NEVER silently overwrite your cloud backup without your consent.\n\n'
                '• Syncing on Device 2: If Device 1 updated the cloud passphrase, Device 2 will detect a passphrase mismatch when syncing. You will be prompted with clear choices:\n'
                '  - Keep Local: Leaves your cloud backup intact without making changes (protects your cloud data against accidental typos).\n'
                '  - Update Passphrase: Update your Master Passphrase in Settings to match Device 1.\n'
                '  - Overwrite Cloud: If this device has the authoritative data, explicitly replace the cloud backup with this device\'s vault and passphrase.\n\n'
                '• First Sync Conflict: If both your local device and Google Drive already have vault data on first connection, Bindery One prompts you to choose "Merge Both (LWW)", "Overwrite Local", or "Overwrite Cloud".',
          ),
          _ManualSection(
            title: 'Offline Backups (.onevault)',
            icon: Icons.archive_outlined,
            content:
                'You can create completely offline, standalone encrypted backups without cloud dependencies:\n\n'
                '• Export Backup: Go to Settings > Offline Backups > Export Backup to generate an encrypted .onevault file. This container includes all your passwords, notes, cards, and salt encrypted with AES-256-GCM. Share or save it to cold storage, external drives, or your computer.\n\n'
                '• Import Backup: Go to Settings > Offline Backups > Import Backup to restore your vault. You will be prompted to enter the Master Passphrase and Secret Key used when the backup was created.\n\n'
                '• Security Note: Secret Keys are strictly excluded from .onevault backup files for two-factor decoupling. Keep your Secret Key saved in an Emergency Kit.',
          ),
          _ManualSection(
            title: 'Password Vault',
            icon: Icons.password,
            content:
                'Store your login credentials securely. You can generate strong, randomized passwords, copy usernames/passwords to your clipboard, and organize them easily. All entries are encrypted locally.',
          ),
          _ManualSection(
            title: 'Secure Notes & Drawings',
            icon: Icons.note,
            content:
                'Create rich text notes. Use the 3-dot menu to seamlessly insert images, videos, PDF files, and hand-drawn sketches. All attachments are securely encrypted and saved within the note context.',
          ),
          _ManualSection(
            title: 'Payment Cards Vault',
            icon: Icons.credit_card,
            content:
                'Store your credit cards, debit cards, and IDs. Keep your sensitive financial information protected behind your master password.',
          ),
          _ManualSection(
            title: 'Media & File Manager',
            icon: Icons.folder,
            content:
                'Browse your local files and explore cloud storage on Google Drive and OneDrive.',
          ),
          _ManualSection(
            title: 'Wi-Fi File Transfer',
            icon: Icons.wifi,
            content:
                'Securely transfer files between your Android or iOS device and your computer over your local network using HTTPS. Open the File Manager and tap the Wi-Fi icon to start the HTTPS server, then open the provided https:// URL in your computer\'s browser (accept the one-time self-signed certificate prompt; you can verify the SHA-256 fingerprint shown in the app). To authenticate, tap "Scan Browser QR to Approve" in the app and confirm your computer\'s IP. On Android, transferred files are saved in /storage/emulated/0/OneShared (visible in your phone\'s File Manager); on iOS, use "Open OneShared Folder" in the app. The server keeps running while you browse files or lock your screen on Android until you tap "Stop Server". Tip: If your Wi-Fi router blocks device-to-device connections, turn on your phone\'s Mobile Hotspot and connect your computer to it instead.',
          ),
          _ManualSection(
            title: 'Biometric Authentication',
            icon: Icons.fingerprint,
            content:
                'Enable biometric unlock (Face ID / Touch ID) in Settings. This securely stores your master password on your device\'s secure hardware enclave for fast, password-less access to your vault.',
          ),
          _ManualSection(
            title: '128-bit Secret Key & Emergency Kit',
            icon: Icons.vpn_key_rounded,
            content:
                'Your vault uses dual-factor cryptographic key derivation: Argon2id derives your vault encryption key from your Master Passphrase combined with your unique 128-bit Secret Key (formatted in Crockford Base32). You can view your Secret Key at any time in Settings. Keep a copy in a secure offline location (such as an Emergency Kit document). You will need both your Master Passphrase and Secret Key to set up new devices or restore offline .onevault backups.',
          ),
          _ManualSection(
            title: 'Forgot Master Password or Recovery?',
            icon: Icons.warning_amber_rounded,
            content:
                'If you forget your master passphrase, your data cannot be decrypted by anyone. When setting up a new device or recovering from an offline .onevault backup, both your Master Passphrase and Secret Key are required. If you still have your Google Drive connected, your secret key envelope is stored safely in your isolated appDataFolder. If both your passphrase and emergency records are lost, the only option is to use "Wipe All Data" in Settings to reset the app locally.',
          ),
        ],
        ),
      ),
    );
  }
}

class _ManualSection extends StatelessWidget {
  final String title;
  final String content;
  final IconData icon;

  const _ManualSection({
    required this.title,
    required this.content,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: ExpansionTile(
        leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        children: [
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Text(
              content,
              style: const TextStyle(height: 1.5),
            ),
          ),
        ],
      ),
    );
  }
}
