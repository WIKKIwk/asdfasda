part of 'qolip_products_screen.dart';

/// Both catalogs use the same cover cards, scroll spacing and page footer.
class QolipProductList extends StatelessWidget {
  const QolipProductList(
      {super.key,
      required this.listKey,
      required this.controller,
      required this.length,
      required this.hasMore,
      required this.pageError,
      required this.loadMore,
      required this.onRefresh,
      required this.itemBuilder});
  final Key listKey;
  final ScrollController controller;
  final int length;
  final bool hasMore;
  final Object? pageError;
  final Future<void> Function() loadMore;
  final RefreshCallback onRefresh;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView.separated(
          key: listKey,
          controller: controller,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
              4, 8, 4, MediaQuery.viewPaddingOf(context).bottom + 112),
          itemCount: length + (hasMore ? 1 : 0),
          separatorBuilder: (_, __) =>
              const SizedBox(height: M3SegmentedListGeometry.gap),
          itemBuilder: (context, index) {
            if (index < length) return itemBuilder(context, index);
            return pageError != null
                ? AppRetryState(onRetry: loadMore)
                : const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(child: AppLoadingIndicator()));
          },
        ),
      );
}
