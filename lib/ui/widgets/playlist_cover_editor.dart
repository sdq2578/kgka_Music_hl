import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../controllers/auth_controller.dart';
import '../../models/music_models.dart';
import 'toast.dart';

Future<void> showPlaylistCoverEditor({
  required BuildContext context,
  required AuthController auth,
  required PlaylistSummary playlist,
}) async {
  final account = auth.session?.userId;
  final action = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('选择歌单封面'),
            subtitle: const Text('自定义封面优先显示，仅保存在此设备'),
            onTap: () => Navigator.pop(context, 'choose'),
          ),
          ListTile(
            leading: const Icon(Icons.restore_rounded),
            title: const Text('恢复自动封面'),
            subtitle: const Text('使用最近加入歌曲的专辑封面'),
            onTap: () => Navigator.pop(context, 'reset'),
          ),
        ],
      ),
    ),
  );
  if (action == null || auth.session?.userId != account) return;
  try {
    String? path;
    if (action == 'choose') {
      final image = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 90,
      );
      if (image == null || auth.session?.userId != account) return;
      path = image.path;
    }
    await auth.setCustomPlaylistCover(playlist, path);
    Toast.success(action == 'reset' ? '已恢复自动封面' : '歌单封面已更新');
  } catch (_) {
    Toast.error('封面保存失败，请重新选择图片');
  }
}
