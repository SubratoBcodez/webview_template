// lib/screens/webview_screen.dart
import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../constants.dart';
import '../widgets/error_widget.dart';
import '../widgets/loading_indicator.dart';

class WebViewScreen extends StatefulWidget {
  const WebViewScreen({super.key});

  @override
  State<WebViewScreen> createState() => _WebViewScreenState();
}

class _WebViewScreenState extends State<WebViewScreen> {
  late WebViewController _controller;
  bool _isLoading = true;
  bool _hasError = false;
  String _errorMessage = 'Loading... Please wait';
  bool _isConnected = false;

  late StreamSubscription<List<ConnectivityResult>> _connectivitySubscription;
  Timer? _loadingTimeout;

  @override
  void initState() {
    super.initState();
    _initializeWebView();
    _initializeConnectivity();
  }

  void _initializeWebView() {
    debugPrint('Initializing WebViewController...');
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (int progress) {
            debugPrint('Loading progress: $progress%');
            // You can update a progress bar here if you want
          },
          onPageStarted: (String url) {
            debugPrint('Page started loading: $url');
            if (mounted) {
              setState(() {
                _isLoading = true;
                _hasError = false;
                _errorMessage = '';
              });
            }
            // Reset timeout on new page start
            _loadingTimeout?.cancel();
            _loadingTimeout = Timer(const Duration(seconds: 15), () {
              if (mounted && _isLoading && !_hasError) {
                debugPrint('Loading timeout after 15s');
                setState(() {
                  _isLoading = false;
                  _hasError = true;
                  _errorMessage = 'Page load timed out. Check your connection or try refreshing.';
                });
              }
            });
          },
          onPageFinished: (String url) {
            debugPrint('Page finished loading: $url');
            _loadingTimeout?.cancel();
            if (mounted) {
              setState(() {
                _isLoading = false;
                _hasError = false;
                _errorMessage = '';
              });
            }
          },
          onWebResourceError: (WebResourceError error) {
            debugPrint(
              'Web resource error: ${error.description} (code: ${error.errorCode}, domain: ${error.url ?? "N/A"})',
            );
            _loadingTimeout?.cancel();
            if (mounted) {
              setState(() {
                _isLoading = false;
                _hasError = true;
                _errorMessage = error.description.isNotEmpty
                    ? '${error.description} (code: ${error.errorCode})'
                    : 'Failed to load resource (unknown error)';
              });
            }
          },
          onNavigationRequest: (NavigationRequest request) {
            debugPrint('Navigation request: ${request.url} (isMainFrame: ${request.isMainFrame})');

            final requestUri = Uri.tryParse(request.url);
            final baseUri = Uri.tryParse(baseUrl);

            if (requestUri == null || baseUri == null) {
              debugPrint('Invalid URI → preventing');
              return NavigationDecision.prevent;
            }

            final bool sameDomain = _isSameDomain(requestUri.host, baseUri.host);

            // Allow navigation if same domain (even subpaths, redirects, etc.)
            // Only intercept if different domain OR looks like file download
            if (!sameDomain || _isPotentialFileDownload(request.url)) {
              debugPrint('External / download detected → opening externally: ${request.url}');
              _launchExternalUrl(request.url);
              return NavigationDecision.prevent;
            }

            debugPrint('Allowed internal navigation: ${request.url}');
            return NavigationDecision.navigate;
          },
        ),
      );

    debugPrint('WebViewController initialized. Will load: $baseUrl');
  }

  bool _isSameDomain(String requestHost, String baseHost) {
    return requestHost == baseHost || requestHost.endsWith('.$baseHost');
  }

  bool _isPotentialFileDownload(String url) {
    final lowerUrl = url.toLowerCase();
    const extensions = [
      '.pdf', '.doc', '.docx', '.xls', '.xlsx', '.ppt', '.pptx',
      '.zip', '.rar', '.7z', '.tar', '.gz', '.apk',
      '.jpg', '.jpeg', '.png', '.gif', '.svg', '.mp3', '.mp4', '.wav',
    ];
    return extensions.any((ext) => lowerUrl.endsWith(ext));
  }

  Future<void> _launchExternalUrl(String urlString) async {
    final uri = Uri.tryParse(urlString);
    if (uri == null) {
      debugPrint('Invalid external URL: $urlString');
      return;
    }

    if (await canLaunchUrl(uri)) {
      try {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        debugPrint('Launched external URL: $urlString');
      } catch (e) {
        debugPrint('Failed to launch $urlString: $e');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not open link')),
          );
        }
      }
    } else {
      debugPrint('Cannot launch URL: $urlString');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cannot open this link')),
        );
      }
    }
  }

  void _initializeConnectivity() {
    debugPrint('Initializing connectivity listener...');
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen(
      _handleConnectivityChange,
    );

    Connectivity().checkConnectivity().then(_handleConnectivityChange);
  }

  void _handleConnectivityChange(List<ConnectivityResult> results) {
    final previouslyConnected = _isConnected;
    _isConnected = results.any((r) => r != ConnectivityResult.none);

    debugPrint('Connectivity changed: $_isConnected (results: $results)');

    if (mounted) {
      setState(() {});

      if (_isConnected && !previouslyConnected) {
        debugPrint('Became connected → attempting load');
        _loadInitialPage();
      }
    }
  }

  Future<void> _loadInitialPage() async {
    debugPrint('Attempting to load initial page: $baseUrl');

    if (!_isConnected) {
      debugPrint('No connection → showing error');
      if (mounted) {
        setState(() {
          _hasError = true;
          _errorMessage = 'No internet connection. Please check your network.';
          _isLoading = false;
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _hasError = false;
        _isLoading = true;
        _errorMessage = 'Loading page...';
      });
    }

    try {
      await _controller.loadRequest(Uri.parse(baseUrl));
      debugPrint('loadRequest called successfully for $baseUrl');
    } catch (e) {
      debugPrint('loadRequest failed: $e');
      if (mounted) {
        setState(() {
          _hasError = true;
          _errorMessage = 'Failed to start loading: $e';
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _onRefresh() async {
    debugPrint('Refresh requested');
    if (_isConnected) {
      await _controller.reload();
    } else {
      await _loadInitialPage();
    }
  }

  @override
  void dispose() {
    _loadingTimeout?.cancel();
    _connectivitySubscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        if (await _controller.canGoBack()) {
          debugPrint('Going back in WebView history');
          await _controller.goBack();
          return false;
        }
        debugPrint('No more back history → exiting app');
        return true;
      },
      child: Scaffold(
        body: SafeArea(
          child: _hasError
              ? CustomErrorWidget(
            message: _errorMessage,
            onRetry: _loadInitialPage,
          )
              : Stack(
            children: [
              RefreshIndicator(
                onRefresh: _onRefresh,
                child: WebViewWidget(controller: _controller),
              ),
              if (_isLoading)
                const CustomLoadingIndicator(),
            ],
          ),
        ),
      ),
    );
  }
}