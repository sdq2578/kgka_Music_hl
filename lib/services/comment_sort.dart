import '../models/music_models.dart';

enum CommentSort {
  recommended('默认'),
  likes('点赞数'),
  newest('最新'),
  oldest('最早');

  const CommentSort(this.label);
  final String label;
}

int commentLikeCount(MusicCommentItem comment) =>
    comment.like?.count ?? comment.like?.likenum ?? 0;

/// 只排序已经获取的评论，不代表平台全量评论的排名。
List<MusicCommentItem> sortLoadedComments(
  List<MusicCommentItem> comments,
  CommentSort sort,
) {
  if (sort == CommentSort.recommended) return List.of(comments);
  final indexed = comments.indexed.toList();
  indexed.sort((a, b) {
    int comparison;
    if (sort == CommentSort.likes) {
      comparison = commentLikeCount(b.$2).compareTo(commentLikeCount(a.$2));
    } else {
      final first = DateTime.tryParse(a.$2.addtime?.trim() ?? '');
      final second = DateTime.tryParse(b.$2.addtime?.trim() ?? '');
      // 没有有效时间的评论始终排在最后。
      if (first == null || second == null) {
        comparison = first == second ? 0 : (first == null ? 1 : -1);
      } else {
        comparison = sort == CommentSort.newest
            ? second.compareTo(first)
            : first.compareTo(second);
      }
    }
    // 点赞数或时间相同时保留接口原顺序，切换回“默认”也不丢失原顺序。
    return comparison == 0 ? a.$1.compareTo(b.$1) : comparison;
  });
  return indexed.map((entry) => entry.$2).toList();
}
