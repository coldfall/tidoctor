# TiDoctor 钛医院

English · [简体中文](README.md)

TiDoctor is a desktop assistant for personal computer maintenance. It combines local diagnostics, system monitoring and a user-configured model to help investigate computer problems in natural language. Selected maintenance actions require explicit confirmation.

The project is in **Beta development**. The latest macOS source version is **v0.7.020**, developed and tested primarily on Intel Macs. The Windows client is still being ported and has a smaller feature set.

## Implemented features

### macOS

- **System health and monitoring** — Inspect CPU, memory, disk and other system status. Keep local samples and consultation history.
- **Natural-language consultations** — Analyze local diagnostic results with the selected model. View a concise answer and expand the detailed diagnosis when needed. Follow-up questions and image attachments are supported.
- **Diagnostic playbooks** — 17 built-in playbooks cover applications, login items, performance, memory, disk I/O, networking, Wi-Fi, VPN, battery, printers, backups and system updates. Select one from the playbook page or the `/` menu. The selection persists within the same consultation.
- **Controlled maintenance** — Selected actions have a separate confirmation flow, including uninstalling applications, removing legacy login items, requesting launch at login for TiDoctor, canceling the current user's print jobs and requesting a normal application quit. Availability depends on system permissions and preconditions.
- **Local history and feedback** — Review past consultations, switch model profiles and contact the maintainer using the WeChat QR code in Settings.

Playbooks are limited to read-only diagnostic tools registered by the client. The playbook update interface is reserved for future development. Automatic system update repair, backup integrity verification, VPN configuration repair and general cache cleanup are not implemented yet.

### Windows

The Windows project includes a basic WPF client, a subset of read-only consultations, model configuration and an x64 installer. The macOS diagnostic and maintenance features have not all been ported. Installation, upgrade and removal still need validation on Windows.

## Installation and setup

Distribution packages are provided through GitHub Releases. Check each release for available versions.

- **macOS** — Requires macOS 14 or later. The universal build supports Intel and Apple silicon. Open the DMG and drag TiDoctor to Applications. Local builds use an ad hoc signature and have not completed Developer ID signing or Apple notarization. macOS may show a security warning on first launch.
- **Windows** — Use the x64 installer. The installer is a test build and may trigger Windows security warnings. Verify its origin before installing.

For the Community edition, configure a model endpoint compatible with OpenAI Chat Completions, a model ID and an API key in Settings. Full consultations require tool calling. macOS consultations also require streaming support. The connection check sends a short request and may incur a small charge.

## Security and privacy

- Safe mode is read-only by default. The client shows the specific action before requesting confirmation and checks the result where applicable.
- Consultations send the question, necessary diagnostic summaries and relevant context to the configured model service. Review the provider's privacy policy and avoid entering sensitive information.
- macOS stores consultation history and monitoring data under `~/Library/Application Support/TiDoctor/`. Keys are stored in the current user's local application data. Do not commit keys, raw logs or personal archives.
- Settings contains the maintainer's personal WeChat feedback QR code. It becomes public when the source or installer is published.
- Imported playbooks cannot register scripts or execute commands. See [SECURITY.md](SECURITY.md) for security reporting.

## Project status

| Area | Status |
| --- | --- |
| macOS client | v0.7.020 Intel development build compiled. UI and system authorization still require on-device validation |
| macOS installer | v0.7.020 universal DMG built and image-verified with a drag-to-Applications layout |
| Windows client | v0.7.018 x64 test installer cross-compiled. Feature porting continues |
| Playbook updates | Placeholder UI exists. Independent updates are planned |
| Formal distribution | Production signing, notarization and cross-platform installation validation remain pending |

## Roadmap

These are current priorities. Their order may change with real-world feedback and available development time.

1. **Improve macOS maintenance** — Validate printer, login item, system update and uninstall failure scenarios. Improve error messages and post-action checks.
2. **Expand diagnostics** — Evaluate backup verification, VPN troubleshooting and repair, and cache and leftover-file cleanup. Keep modifying actions explicitly confirmed and scoped.
3. **Improve playbooks** — Develop independent updates and refine matching, version management and result presentation.
4. **Continue the Windows port** — Add diagnostics, monitoring and controlled actions, then validate installation, upgrades and removal on Windows.
5. **Prepare distribution** — Complete production macOS signing and notarization and improve package verification, release notes and feedback workflows.

## Local development

macOS development requires macOS 14 or later, Xcode Command Line Tools, Swift and Python 3.

```bash
bash app/tests/core.sh
bash scripts/build-macos-dev.sh
```

Development builds default to Intel x86_64 and are written to `TiDoctor-v<version>/钛医院.app` in the project root. The build script retains the three most recent complete development builds.

To build a universal macOS DMG when needed

```bash
bash packaging/build-macos.sh community
```

Windows builds require the .NET 8 SDK. In Windows PowerShell, run

```powershell
./packaging/build-windows.ps1 -Edition Community
```

Packages are written to `dist/macos/` or `dist/windows/`. See [CONTRIBUTING.md](CONTRIBUTING.md) for contribution guidance.

## Repository layout

- `app/core/` — Diagnostic contracts, consultation scope and shared logic
- `app/native/` — macOS UI and system integration
- `app/skills/` and `app/recipes/` — Official skill descriptions and playbooks
- `app/tests/` — Offline tests
- `windows/` — Windows client and installer
- `packaging/` — Packaging scripts

## License

The project uses the [TiDoctor Source Available License 1.0](LICENSE). It permits free personal and internal business use and modification, and free non-commercial redistribution with the license and attribution retained. Selling, paid hosting, inclusion in commercial products and resale require prior written authorization. This is a source-available license and does not meet the OSI definition of open source. Third-party components retain their respective licenses.
