import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_toastr/flutter_toastr.dart';
import 'package:proxypin/l10n/app_localizations.dart';
import 'package:proxypin/network/components/manager/report_server_manager.dart';
import 'package:proxypin/network/http/http.dart';
import 'package:proxypin/network/util/compress.dart';
import 'package:proxypin/network/util/logger.dart';
import 'package:proxypin/utils/har.dart';

/// 手动分享请求到上报服务器的工具类
class ReportShareService {
  static final HttpClient _httpClient = HttpClient();

  /// 发送单条请求到指定上报服务器
  static Future<bool> sendRequest(HttpRequest request, ReportServer server) async {
    try {
      final payload = Har.toHar(request);
      return await _post(server, payload);
    } catch (e, st) {
      logger.e('ReportShareService.sendRequest failed', error: e, stackTrace: st);
      return false;
    }
  }

  /// 批量发送请求到指定上报服务器，返回 (success, failed) 数量
  static Future<(int, int)> sendRequests(List<HttpRequest> requests, ReportServer server) async {
    int success = 0;
    int failed = 0;
    for (final req in requests) {
      final ok = await sendRequest(req, server);
      if (ok) {
        success++;
      } else {
        failed++;
      }
    }
    return (success, failed);
  }

  static Future<bool> _post(ReportServer server, Map payload) async {
    var serverUrl = server.serverUrl.trim();
    if (serverUrl.isEmpty) return false;
    if (!serverUrl.startsWith('http://') && !serverUrl.startsWith('https://')) {
      serverUrl = 'http://$serverUrl';
    }

    final uri = Uri.parse(serverUrl);
    List<int> body = utf8.encode(jsonEncode(payload));

    final compression = server.compression?.toLowerCase();
    if (compression == 'gzip') {
      try {
        body = gzipEncode(body);
      } catch (e) {
        logger.w('ReportShareService gzip compress failed: $e');
      }
    }

    final req = await _httpClient.postUrl(uri).timeout(const Duration(seconds: 10));
    req.headers.set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
    if (compression == 'gzip') {
      req.headers.set(HttpHeaders.contentEncodingHeader, 'gzip');
    }
    if (server.name.isNotEmpty) {
      req.headers.set('X-Report-Name', Uri.encodeComponent(server.name));
    }
    // 标记这是手动触发的分享，方便服务端区分
    req.headers.set('X-Report-Trigger', 'manual');

    req.add(body);
    final resp = await req.close().timeout(const Duration(seconds: 30));
    await resp.drain<void>();

    final ok = resp.statusCode >= 200 && resp.statusCode < 300;
    logger.i('ReportShareService -> ${server.name} (${uri}) status=${resp.statusCode}');
    return ok;
  }
}

/// 选择上报服务器并发送的 BottomSheet
class SendToServerSheet extends StatefulWidget {
  final List<HttpRequest> requests;

  const SendToServerSheet({super.key, required this.requests});

  @override
  State<SendToServerSheet> createState() => _SendToServerSheetState();
}

class _SendToServerSheetState extends State<SendToServerSheet> {
  List<ReportServer> _servers = [];
  bool _loading = true;
  bool _sending = false;

  AppLocalizations get l10n => AppLocalizations.of(context)!;

  @override
  void initState() {
    super.initState();
    _loadServers();
  }

  Future<void> _loadServers() async {
    final manager = await ReportServerManager.instance;
    if (mounted) {
      setState(() {
        // 只展示已启用的服务器
        _servers = manager.servers.where((s) => s.enabled).toList();
        _loading = false;
      });
    }
  }

  Future<void> _sendTo(ReportServer server) async {
    if (_sending) return;
    setState(() => _sending = true);

    if (widget.requests.length == 1) {
      final ok = await ReportShareService.sendRequest(widget.requests.first, server);
      if (mounted) {
        Navigator.pop(context);
        FlutterToastr.show(
          ok ? l10n.sendToServerSuccess : l10n.sendToServerFail,
          context,
          duration: FlutterToastr.lengthShort,
        );
      }
    } else {
      final (success, failed) = await ReportShareService.sendRequests(widget.requests, server);
      if (mounted) {
        Navigator.pop(context);
        final msg = failed == 0
            ? '${l10n.sendToServerSuccess} ($success)'
            : '${l10n.sendToServerSuccess}: $success  ${l10n.sendToServerFail}: $failed';
        FlutterToastr.show(msg, context, duration: FlutterToastr.lengthLong);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 拖动手柄
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: theme.dividerColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(
                children: [
                  Text(
                    l10n.sendToServerSelectTitle,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  if (widget.requests.length > 1) ...[
                    const SizedBox(width: 8),
                    Chip(
                      label: Text('${widget.requests.length}', style: const TextStyle(fontSize: 12)),
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ],
              ),
            ),
            const Divider(height: 1),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(),
              )
            else if (_sending)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                    const SizedBox(width: 12),
                    Text(l10n.sendToServerSending),
                  ],
                ),
              )
            else if (_servers.isEmpty)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  l10n.sendToServerNoServers,
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.hintColor),
                  textAlign: TextAlign.center,
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _servers.length,
                separatorBuilder: (_, __) => const Divider(height: 0, thickness: 0.3),
                itemBuilder: (context, index) {
                  final s = _servers[index];
                  return ListTile(
                    leading: Icon(Icons.cloud_upload_outlined, color: theme.colorScheme.primary),
                    title: Text(s.name.isEmpty ? s.serverUrl : s.name),
                    subtitle: s.name.isEmpty ? null : Text(s.serverUrl, maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () => _sendTo(s),
                  );
                },
              ),
            const SizedBox(height: 4),
          ],
        ),
      ),
    );
  }
}

/// 弹出服务器选择 sheet 的便捷方法
Future<void> showSendToServerSheet(BuildContext context, List<HttpRequest> requests) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (_) => SendToServerSheet(requests: requests),
  );
}
