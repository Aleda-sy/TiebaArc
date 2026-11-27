# Changelog

## Current

- About page checks GitHub Releases, downloads the IPA to local cache and shares it with sideloading tools; app version is v1.0.1 (build 1).
- Standalone TiebaArc identity (`com.tieba.arc`) with an iOS 17+ SwiftUI app and UIKit navigation shell.
- 1024px editable icon layers and Light, Dark, and Tinted app icon variants; no Icon Composer document is included.
- Forum, feed, profile, thread, media, search, sign-in, safety, offline-cache and iPad layouts are implemented in the native client.
- Release packaging uses ad-hoc signing; CI builds and tests on the GitHub-hosted `xcode-27` runner.
- Local-only fictional demo scenarios support README screenshots and are compiled only in DEBUG builds.

## Recent milestones

- P40: theme modes, reply-risk gate, app-lifetime sign-in, search parsing and photo sharing improvements.
- P39: iPad dense masonry layout, full-image initial fitting and tab reselect scroll/refresh behavior.
- P38: removed the fabricated forum header image, added native video playback and tab reselect actions.
- P37: corrected dark-mode controls and forum navigation presentation.
- P36: established the TiebaArc bundle identity and UIKit navigation shell.
