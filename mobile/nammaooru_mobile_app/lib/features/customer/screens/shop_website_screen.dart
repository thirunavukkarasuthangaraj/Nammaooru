import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../../app/routes.dart';
import '../../../core/theme/village_theme.dart';

/// The shop's own website link, or null when the shop sells through our
/// product screens. Only https is accepted: both platforms refuse plain http
/// in a web view, and anything else is not a page we can show.
String? shopWebsiteUrl(Map<String, dynamic>? shop) {
  // The admin's on/off switch: a saved link alone does not open the website.
  if (shop?['websiteEnabled'] != true) return null;
  final raw = shop?['websiteUrl']?.toString().trim() ?? '';
  if (raw.isEmpty) return null;
  final uri = Uri.tryParse(raw);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
  return raw;
}

/// Shows a shop's own website inside the app, for shops that already sell
/// online and are listed with us as a link rather than a catalogue.
class ShopWebsiteScreen extends StatefulWidget {
  final String url;
  final String shopName;

  const ShopWebsiteScreen({
    super.key,
    required this.url,
    required this.shopName,
  });

  @override
  State<ShopWebsiteScreen> createState() => _ShopWebsiteScreenState();
}

class _ShopWebsiteScreenState extends State<ShopWebsiteScreen> {
  late final WebViewController _controller;
  int _progress = 0;
  bool _failed = false;

  @override
  void dispose() {
    // Deferred like the increment below: the bar's listener rebuilds, which is
    // not allowed while this screen is being torn down.
    Future.microtask(() => AppRouter.bottomNavHiddenBy.value--);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // Our Home / Cart / Orders / Profile bar must not sit under the shop's own
    // site - customers take our Cart for the site's cart. Deferred because the
    // bar's listener rebuilds, which is not allowed during this build.
    Future.microtask(() => AppRouter.bottomNavHiddenBy.value++);
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
          onPageStarted: (_) {
            if (mounted) setState(() => _failed = false);
          },
          onWebResourceError: (error) {
            // Sub-resource failures (an ad, a tracker) must not blank a page
            // that otherwise loaded.
            if (error.isForMainFrame == true && mounted) {
              setState(() => _failed = true);
            }
          },
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri == null) return NavigationDecision.prevent;
            if (uri.scheme == 'https' ||
                uri.scheme == 'http' ||
                uri.scheme == 'about') {
              return NavigationDecision.navigate;
            }
            // tel:, mailto:, whatsapp:, upi:, intent: and the like cannot be
            // rendered by a web view - hand them to the phone.
            _openOutside(uri);
            return NavigationDecision.prevent;
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.url));
  }

  Future<void> _openOutside(Uri uri) async {
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) _showCannotOpen();
    } catch (_) {
      _showCannotOpen();
    }
  }

  void _showCannotOpen() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('No app on this phone can open that link')),
    );
  }

  Future<void> _openInBrowser() async {
    final current = await _controller.currentUrl();
    await _openOutside(Uri.parse(current ?? widget.url));
  }

  Future<void> _retry() async {
    setState(() {
      _failed = false;
      _progress = 0;
    });
    // reload() does nothing when the very first load never produced a page.
    final current = await _controller.currentUrl();
    if (current == null || current.isEmpty || current == 'about:blank') {
      await _controller.loadRequest(Uri.parse(widget.url));
    } else {
      await _controller.reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        // Phone back steps back through the website first, and only leaves
        // the shop once there is no earlier page.
        final navigator = Navigator.of(context);
        if (!_failed && await _controller.canGoBack()) {
          await _controller.goBack();
        } else {
          navigator.pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: VillageTheme.primaryGreen,
          foregroundColor: Colors.white,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Close',
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.shopName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              Text(
                Uri.parse(widget.url).host,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: Colors.white70),
              ),
            ],
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Reload',
              onPressed: _retry,
            ),
            IconButton(
              icon: const Icon(Icons.open_in_browser),
              tooltip: 'Open in browser',
              onPressed: _openInBrowser,
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(3),
            child: (_progress < 100 && !_failed)
                ? LinearProgressIndicator(
                    value: _progress == 0 ? null : _progress / 100,
                    minHeight: 3,
                    backgroundColor: Colors.white24,
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(Colors.white),
                  )
                : const SizedBox(height: 3),
          ),
        ),
        body: _failed ? _buildError() : WebViewWidget(controller: _controller),
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off, size: 64, color: Colors.grey[400]),
            const SizedBox(height: 12),
            Text(
              "Couldn't open ${widget.shopName}'s website",
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              'Check your internet connection and try again.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: Colors.grey[600]),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _retry,
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
            TextButton(
              onPressed: _openInBrowser,
              child: const Text('Open in browser'),
            ),
          ],
        ),
      ),
    );
  }
}
