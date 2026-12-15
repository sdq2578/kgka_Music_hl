import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../models/app_version.dart';
import '../config/app_config.dart';
import 'music_api.dart';

class AppUpdateService {
  AppUpdateService(MusicApi api, {http.Client? client}) : _client = client;
  final http.Client? _client;

  static bool get isSupportedPlatform {
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  }

  Future<AppVersionInfo?> checkForUpdate() async {
    if (!isSupportedPlatform) {
      return null;
    }

    final client = _client ?? http.Client();
    try {
      final response = await client
          .get(
            Uri.https(
              'api.github.com',
              '/repos/${AppConfig.repository}/releases/latest',
            ),
            headers: {'Accept': 'application/vnd.github+json'},
          )
          .timeout(const Duration(seconds: 12));
      if (response.statusCode == 404) return null;
      if (response.statusCode != 200) {
        throw StateError('项目发布服务暂不可用 (${response.statusCode})');
      }
      final data =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      if (data['draft'] == true || data['prerelease'] == true) return null;
      final tag = data['tag_name']?.toString() ?? '';
      if (!RegExp(r'^v?\d+(?:\.\d+){2,3}$').hasMatch(tag)) return null;
      final assets = (data['assets'] as List? ?? []).whereType<Map>().where((
        asset,
      ) {
        final name = (asset['name']?.toString() ?? '').toLowerCase();
        final url = asset['browser_download_url']?.toString() ?? '';
        return name.endsWith('.apk') &&
            name.contains('arm64') &&
            url.startsWith('${AppConfig.repositoryUrl}/releases/download/');
      });
      if (assets.isEmpty) return null;
      final latest = AppVersionInfo(
        platform: 'android',
        versionName: tag.replaceFirst(RegExp(r'^v'), ''),
        versionCode: 0,
        compareVersionName: true,
        updateContent: data['body']?.toString() ?? '',
        downloadUrl: assets.first['browser_download_url'].toString(),
        forceUpdate: false,
        releaseDate: DateTime.tryParse(data['published_at']?.toString() ?? ''),
      );
      return latest.isNewerThanCurrent ? latest : null;
    } finally {
      if (_client == null) client.close();
    }
  }

  Future<void> downloadAndInstall(AppVersionInfo version) async {
    if (!version.hasDownloadUrl) {
      throw StateError('更新包下载地址为空');
    }

    final uri = Uri.tryParse(version.downloadUrl);
    if (uri == null) {
      throw StateError('更新包下载地址无效');
    }

    final success = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!success) {
      throw StateError('无法在浏览器中打开下载链接');
    }
  }
}
