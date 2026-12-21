# Nivo security

## Report a concern privately

[Open a private security report](https://github.com/panvenaidu/Nivo/security/advisories/new). Include the Nivo version, macOS version, the behavior you observed and the impact. Please remove personal paths and account details from any screenshots. Keep credentials, signing keys and your local library file private.

## Check a download

Use [the latest release](https://github.com/panvenaidu/Nivo/releases/latest). Beginning with 1.1.2, Nivo uses GitHub's immutable releases. GitHub signs a record tying the release tag, source commit and uploaded DMG together. Earlier downloads predate this protection.

For a graphical check, compare the SHA-256 shown in the release notes with the digest GitHub displays for the asset. To verify your local file independently, you can also use a recent [GitHub CLI](https://cli.github.com/manual/gh_release_verify-asset) from the folder containing the download.

```sh
gh release verify-asset Nivo.dmg --repo panvenaidu/Nivo
```

If a newer release has appeared since you downloaded the file, specify its original tag before the filename. Stop if verification fails.

## macOS trust and privacy

The app uses Hardened Runtime. The app and DMG carry local ad hoc signatures. This release has no Apple Developer ID or notarization ticket, so macOS can warn on first launch. GitHub verification establishes which file the project published. Apple evaluates developer identity and notarization separately. [Read Apple's guidance](https://support.apple.com/en-us/102445).

Live blur is rendered by macOS behind the launcher window. Nivo does not capture the screen, load the desktop picture or keep a copy of it.

The four-finger gesture is optional. It uses a private macOS framework and processes trackpad frames locally. Only the optional Dock badge reader uses Accessibility permission. You can leave that permission off and still use the gesture.

On first launch or upgrade, Nivo limits its library directory to its owner and uses owner-only files for new saves and recovery copies. Other programs running as the same macOS user may still have access. The production build excludes the test harness and screenshot tools.
