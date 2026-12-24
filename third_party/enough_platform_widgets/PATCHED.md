# Patched copy of enough_platform_widgets 1.1.2

Copied from https://github.com/Enough-Software/enough_platform_widgets (tag v1.1.2, MIT License, see LICENSE).

Change: newer Flutter versions made `autofocus` on `TextButton.icon` and `FilledButton.icon`
non-nullable, so `platform_text_button_icon.dart` and `platform_filled_button_icon.dart` now pass
`autofocus ?? false`. Used through `dependency_overrides` in the app's pubspec.yaml
(the GIF picker, enough_giphy_flutter, depends on this package).
