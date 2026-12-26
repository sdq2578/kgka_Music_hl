import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/music_models.dart';
import '../../services/comment_models.dart';
import '../../services/comment_sort.dart';
import '../../services/kugou_comment_service.dart';
import '../../services/music_api.dart';
import '../../services/netease_comment_service.dart';

enum _CommentFeed {
  kugouDefault('酷狗默认'),
  kugouHot('酷狗热门'),
  neteaseHot('网易云热门');

  const _CommentFeed(this.label);
  final String label;
}

class CommentPage extends StatefulWidget {
  const CommentPage({
    super.key,
    required this.api,
    required this.mixsongid,
    this.song,
    this.kugouHotService,
    this.neteaseCommentService,
  });

  final MusicApi api;
  final String mixsongid;
  final Song? song;
  final MusicCommentService? kugouHotService;
  final MusicCommentService? neteaseCommentService;

  @override
  State<CommentPage> createState() => _CommentPageState();
}

class _CommentPageState extends State<CommentPage> {
  static const _pageSize = 30;

  final _scrollController = ScrollController();
  final _comments = <MusicCommentItem>[];
  late final MusicCommentService _kugouHotService =
      widget.kugouHotService ?? KugouCommentService();
  late final MusicCommentService _neteaseService =
      widget.neteaseCommentService ?? NeteaseCommentService();

  var _isLoading = true;
  var _isLoadingMore = false;
  var _hasMore = true;
  var _nextPage = 1;
  String? _errorMessage;
  String? _loadMoreError;
  int? _total;
  var _requestVersion = 0;
  var _sort = CommentSort.recommended;
  late _CommentFeed _feed;

  bool get _hasNeteaseSong =>
      widget.song?.source == SongSource.netease &&
      (widget.song?.id.isNotEmpty ?? false);

  bool get _isNeteaseSong => widget.song?.source == SongSource.netease;

  Song _effectiveSong() {
    if (widget.song != null) return widget.song!;
    return Song(
      id: widget.mixsongid,
      hash: widget.mixsongid,
      title: '',
      artist: '',
      duration: Duration.zero,
    );
  }

  MusicCommentItem _fromServiceComment(CommentItem item) {
    return MusicCommentItem(
      id: int.tryParse(item.id) ?? 0,
      userName: item.userName,
      userPic: item.avatar,
      content: item.content,
      addtime: item.time,
      like: CommentLikeInfo(count: item.likedCount, likenum: item.likedCount),
    );
  }

  Future<MusicCommentResponse> _fetchFeedPage(int page) async {
    switch (_feed) {
      case _CommentFeed.kugouDefault:
        return widget.api.musicComments(
          widget.mixsongid,
          page: page,
          pageSize: _pageSize,
        );
      case _CommentFeed.kugouHot:
        final result = await _kugouHotService.fetchComments(
          song: _effectiveSong(),
          kind: CommentKind.hot,
          page: page,
          pageSize: _pageSize,
        );
        return MusicCommentResponse(
          status: 1,
          count: result.total,
          maxPage: result.maxPage,
          list: result.comments.map(_fromServiceComment).toList(),
        );
      case _CommentFeed.neteaseHot:
        final result = await _neteaseService.fetchComments(
          song: widget.song!,
          kind: CommentKind.hot,
          page: page,
          pageSize: _pageSize,
        );
        return MusicCommentResponse(
          status: 1,
          count: result.total,
          maxPage: result.maxPage,
          list: result.comments.map(_fromServiceComment).toList(),
        );
    }
  }

  @override
  void initState() {
    super.initState();
    _feed = _isNeteaseSong
        ? _CommentFeed.neteaseHot
        : _CommentFeed.kugouDefault;
    _scrollController.addListener(_maybeLoadMore);
    _loadInitial();
  }

  @override
  void didUpdateWidget(covariant CommentPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mixsongid != widget.mixsongid ||
        oldWidget.song?.source != widget.song?.source) {
      _feed = _isNeteaseSong
          ? _CommentFeed.neteaseHot
          : _CommentFeed.kugouDefault;
      _loadInitial();
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_maybeLoadMore)
      ..dispose();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    final version = ++_requestVersion;
    setState(() {
      _isLoading = true;
      _isLoadingMore = false;
      _errorMessage = null;
      _loadMoreError = null;
      _total = null;
      _nextPage = 1;
      _hasMore = true;
      _comments.clear();
    });

    try {
      final data = await _fetchFeedPage(1);
      if (!mounted || version != _requestVersion) return;
      final list = data.list ?? const [];
      setState(() {
        final added = _appendComments(list);
        _total = data.count;
        _nextPage = 2;
        _hasMore = _canLoadMore(data, page: 1, added: added);
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted || version != _requestVersion) return;
      setState(() {
        _errorMessage = error.toString();
        _isLoading = false;
      });
    }
  }

  void _maybeLoadMore() {
    // 排序模式手动加载，避免滚动阅读时新增评论重排造成位置跳动。
    if (_sort != CommentSort.recommended ||
        !_scrollController.hasClients ||
        !_hasMore ||
        _isLoading ||
        _isLoadingMore ||
        _loadMoreError != null ||
        _errorMessage != null) {
      return;
    }
    if (_scrollController.position.extentAfter < 320) {
      _loadMore();
    }
  }

  Future<void> _loadMore() async {
    if (_isLoading || _isLoadingMore || !_hasMore || _errorMessage != null) {
      return;
    }
    final version = _requestVersion;
    final page = _nextPage;
    setState(() {
      _isLoadingMore = true;
      _loadMoreError = null;
    });

    try {
      final data = await _fetchFeedPage(page);
      if (!mounted || version != _requestVersion) return;
      final list = data.list ?? const [];
      setState(() {
        final added = _appendComments(list);
        _total = data.count ?? _total;
        _nextPage++;
        _hasMore = _canLoadMore(data, page: page, added: added);
        _isLoadingMore = false;
      });
      if (_sort != CommentSort.recommended && _scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    } catch (error) {
      if (!mounted || version != _requestVersion) return;
      setState(() {
        _isLoadingMore = false;
        _loadMoreError = error.toString();
      });
    }
  }

  String _commentKey(MusicCommentItem comment) => comment.id != 0
      ? '${comment.id}'
      : '${comment.userId}|${comment.addtime}|${comment.content}';

  int _appendComments(List<MusicCommentItem> list) {
    final keys = _comments.map(_commentKey).toSet();
    final before = _comments.length;
    _comments.addAll(list.where((comment) => keys.add(_commentKey(comment))));
    return _comments.length - before;
  }

  bool _canLoadMore(
    MusicCommentResponse data, {
    required int page,
    required int added,
  }) {
    if (added == 0 || (data.count != null && _comments.length >= data.count!)) {
      return false;
    }
    if (data.maxPage != null) return page < data.maxPage!;
    return (data.list?.length ?? 0) == _pageSize;
  }

  void _changeSort(CommentSort sort) {
    if (_sort == sort) return;
    setState(() => _sort = sort);
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  void _changeFeed(_CommentFeed feed) {
    if (_feed == feed) return;
    setState(() {
      _feed = feed;
      _sort = CommentSort.recommended;
    });
    _loadInitial();
  }

  String get _sourceLabel => switch (_feed) {
    _CommentFeed.kugouDefault => '酷狗音乐',
    _CommentFeed.kugouHot => '酷狗热门评论',
    _CommentFeed.neteaseHot => '网易云热门评论',
  };

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      ),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('评论'),
          centerTitle: false,
          actions: [
            IconButton(
              tooltip: '刷新评论',
              onPressed: _isLoading ? null : _loadInitial,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '来源：$_sourceLabel · 已加载 ${_comments.length} 条${_total == null ? '' : ' / 共 $_total 条'}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: Text(_CommentFeed.kugouDefault.label),
                        selected: _feed == _CommentFeed.kugouDefault,
                        onSelected: (_) =>
                            _changeFeed(_CommentFeed.kugouDefault),
                      ),
                      ChoiceChip(
                        label: Text(_CommentFeed.kugouHot.label),
                        selected: _feed == _CommentFeed.kugouHot,
                        onSelected: (_) => _changeFeed(_CommentFeed.kugouHot),
                      ),
                      if (_hasNeteaseSong)
                        ChoiceChip(
                          label: Text(_CommentFeed.neteaseHot.label),
                          selected: _feed == _CommentFeed.neteaseHot,
                          onSelected: (_) =>
                              _changeFeed(_CommentFeed.neteaseHot),
                        ),
                    ],
                  ),
                  if (_feed == _CommentFeed.kugouDefault) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final sort in CommentSort.values)
                          ChoiceChip(
                            label: Text(sort.label),
                            selected: _sort == sort,
                            onSelected: (_) => _changeSort(sort),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _sort == CommentSort.recommended
                          ? '按酷狗返回顺序显示'
                          : '仅对已加载的评论排序，加载更多可扩大范围',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('评论加载失败', style: Theme.of(context).textTheme.bodyLarge),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _loadInitial,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('重试'),
            ),
          ],
        ),
      );
    }

    if (_comments.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.comment_outlined,
              size: 56,
              color: Theme.of(
                context,
              ).colorScheme.onSurfaceVariant.withValues(alpha: .42),
            ),
            const SizedBox(height: 16),
            Text(
              '暂无可显示的评论',
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    final visible = sortLoadedComments(_comments, _sort);
    return ListView.builder(
      controller: _scrollController,
      itemCount: visible.length + (_hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == visible.length) {
          return Padding(
            padding: EdgeInsets.all(16),
            child: Center(
              child: _isLoadingMore
                  ? const CircularProgressIndicator()
                  : Column(
                      children: [
                        if (_loadMoreError != null) const Text('更多评论加载失败'),
                        TextButton(
                          onPressed: _loadMore,
                          child: Text(
                            _loadMoreError != null
                                ? '重试加载更多'
                                : _sort == CommentSort.recommended
                                ? '加载更多'
                                : '加载更多并排序',
                          ),
                        ),
                      ],
                    ),
            ),
          );
        }
        return _CommentRow(
          key: ValueKey(_commentKey(visible[index])),
          comment: visible[index],
        );
      },
    );
  }
}

class _CommentRow extends StatelessWidget {
  const _CommentRow({super.key, required this.comment});

  final MusicCommentItem comment;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 18,
            backgroundImage: comment.userPic != null
                ? NetworkImage(comment.userPic!)
                : null,
            child: comment.userPic == null
                ? Icon(
                    Icons.person_rounded,
                    size: 18,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  )
                : null,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  comment.userName ?? '匿名用户',
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  comment.content ?? '',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.thumb_up_outlined,
                          size: 14,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${commentLikeCount(comment)}',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                    Text(
                      comment.addtime ?? '',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
