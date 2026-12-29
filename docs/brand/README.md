# KoCourt logos

**In use (step 6):** the navy tile with a white K and an amber ball.
- Customer app: `kocourt_flutter/assets/images/` (`logo.png`, `app_icon.png`, `app_icon_foreground.png`, `splash_k.png`)
- Website: `frontend/public/` (`logo.png`, `favicon.ico`, `favicon-32x32.png`, `apple-touch-icon.png`, `icon-192.png`, `icon-512.png`)

**Old logo, kept:** the purple tile with a white K made from a cricket bat, in `old-logo/`.
It has the same file names as the website's icons, so to bring it back, copy those files over the
ones in `frontend/public/`. For the app, copy `old-logo/logo.png` over the app's `logo.png`, then
point `flutter_launcher_icons` and `flutter_native_splash` in `kocourt_flutter/pubspec.yaml` back
at it. The old setup used a white background.
