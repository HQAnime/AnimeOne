import 'package:animeone/core/AnimeOne.dart';
import 'package:animeone/core/GlobalData.dart';
import 'package:animeone/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

class ErrorButton extends StatelessWidget {
  ErrorButton({
    super.key,
    this.msg,
    this.showFix = true,
  });

  final String? msg;

  /// Whether to offer the Cloudflare/WebView "auto fix" button. Disable it
  /// for genuine empty results (e.g. a search that found nothing).
  final bool showFix;
  final global = GlobalData();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    String finalMsg = '${l.error404}\n\n${msg ?? ''}';
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Text(finalMsg, textAlign: TextAlign.center),
            renderFixButton(context),
          ],
        ),
      ),
    );
  }

  Widget renderFixButton(BuildContext context) {
    if (!showFix) return const SizedBox.shrink();
    // Always offer the fix. A Cloudflare challenge can come back as HTTP 200,
    // in which case parsing fails before requestCookieLink is recorded - that
    // used to leave desktop users with no way to open the verification window.
    return ElevatedButton(
      onPressed: () {
        if (GlobalData.requestCookieLink?.isEmpty ?? true) {
          GlobalData.requestCookieLink = GlobalData.domain;
        }
        final one = AnimeOne();
        one.bypassWebsiteCheck(context);
      },
      child: Text(AppLocalizations.of(context)!.autoFix),
    );
  }
}
