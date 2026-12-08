import 'dart:io';

import 'package:animeone/core/GlobalData.dart';
import 'package:animeone/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:url_launcher/url_launcher_string.dart';

/// This class communicates with native code
class AnimeOne {
  final _logger = Logger('AnimeOneChannel');
  // This is a channel to connect with native side
  static const nativeChannel = MethodChannel('org.github.henryquan.animeone');

  /// If native channel is supported
  bool _isSupported() {
    return Platform.isAndroid || Platform.isWindows;
  }

  Future? _invokeMethod(String method, [dynamic arguments]) async {
    if (_isSupported()) {
      return await nativeChannel.invokeMethod(method, arguments);
    }

    return null;
  }

  /// Restart the app
  Future? restartApp() async {
    return await _invokeMethod('restartAnimeOne');
  }

  /// Popup native browser and get cookie from webview
  Future<List<String>>? _getAnimeOneCookie() async {
    // Let the native webview match the app's light/dark theme.
    final dark = GlobalData().getForceDark() ||
        WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark;
    final list = await _invokeMethod(
      'getAnimeOneCookie',
      {'link': GlobalData.requestCookieLink, 'dark': dark},
    ) as List;

    // Nothing came back (user closed the webview, native error...).
    if (list.isEmpty) return ['', ''];

    // Windows hands back one URL-encoded "cookie|userAgent" blob. Split on
    // the literal separator BEFORE decoding, so a %7C inside the content
    // cannot be mistaken for the separator.
    if (Platform.isWindows) {
      final blob = list[0] as String;
      // The native side reports a missing/failed WebView2 runtime.
      if (blob == '__webview2_missing__' || blob == '__webview2_failed__') {
        return [blob, ''];
      }
      final sep = blob.indexOf('|');
      if (sep < 0) return ['', ''];
      return [
        Uri.decodeComponent(blob.substring(0, sep)),
        Uri.decodeComponent(blob.substring(sep + 1)),
      ];
    }
    return list.map((e) => e as String).toList();
  }

  void bypassWebsiteCheck(BuildContext context) {
    _getAnimeOneCookie()?.then((output) {
      if (output.length < 2) return;
      final cookie = output[0];
      final userAgent = output[1];
      if (cookie.startsWith('__webview2_')) {
        if (!context.mounted) return;
        showDialog(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(AppLocalizations.of(context)!.fixFailed),
            content: const Text(
              'Microsoft Edge WebView2 Runtime is not installed or could not '
              'start, so the Cloudflare verification window cannot open.\n\n'
              '微軟 WebView2 執行環境未安裝或無法啟動，無法打開驗證視窗。',
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => launchUrlString(
                    'https://go.microsoft.com/fwlink/p/?LinkId=2124703'),
                child: const Text('Download WebView2'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: Text(AppLocalizations.of(context)!.ok),
              ),
            ],
          ),
        );
        return;
      }
      if (cookie.isNotEmpty && cookie.contains('cf_clearance')) {
        _logger.info(cookie);
        final data = GlobalData();
        data.updateCookie(cookie);
        data.updateUserAgent(userAgent);
        // Refetch failed data with the new cookie (Android restarts the app
        // anyway; desktop reloads in place).
        data.refreshData();

        // restart if successful, only show the error if it failed
        restartApp();
      } else if (userAgent.isNotEmpty) {
        // No Cloudflare challenge was triggered, but the WebView's real user
        // agent is still more accurate than the built-in fallback.
        final data = GlobalData();
        if (cookie.isNotEmpty) data.updateCookie(cookie);
        data.updateUserAgent(userAgent);
        data.refreshData();
      } else {
        if (!context.mounted) return;
        final l = AppLocalizations.of(context)!;
        showDialog(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(l.fixFailed),
            content: Text(l.fixFailedContent),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(l.ok),
              ),
            ],
          ),
        );
      }
    });
  }
}
