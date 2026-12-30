import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../../../app/access/route_access.dart';
import '../../../app/app_routes.dart';
import '../../../core/api/mobile_api.dart';
import '../../../core/formatters/date_time_formatters.dart';
import '../../../core/native_bluetooth_printer.dart' show SamplePaper;
import '../../../core/native_usb_printer.dart';
import '../../../core/navigation/drawer_navigation.dart';
import '../../../core/session/session.dart';
import '../../../core/session/session_read_scope.dart';
import '../../../core/widgets/buttons/app_action_button_styles.dart';
import '../../../core/widgets/feedback/m3_confirm_dialog.dart';
import '../../../core/widgets/feedback/rps_qr_reprint_sheet.dart';
import '../../../core/widgets/forms/app_search_field.dart';
import '../../../core/widgets/lists/app_segment_surface_card.dart';
import '../../../core/widgets/lists/history_event_row.dart';
import '../../../core/widgets/lists/m3_segmented_list.dart';
import '../../../core/widgets/navigation/surface_tab_bar.dart';
import '../../../core/widgets/pickers/m3_picker_sheet.dart';
import '../../../core/widgets/scanner/raw_material_scan_dialog.dart';
import '../../../core/widgets/shell/app_loading_indicator.dart';
import '../../../core/widgets/shell/app_retry_state.dart';
import '../../../core/widgets/shell/app_shell.dart';
import '../../shared/presentation/widgets/order_image_thumb.dart';
import '../../shared/presentation/widgets/sample_qr.dart';
import 'qolip_products_screen.dart';
import 'widgets/qolip_dock.dart';
import 'widgets/qolip_navigation_drawer.dart';

part 'qolip_sample_history.dart';

bool _allowed() => RouteAccess.canOpen(AppRoutes.qolipSamples);
String _message(Object error) =>
    error is MobileApiException && error.message.isNotEmpty
        ? error.message
        : 'Ma’lumotni olib bo‘lmadi. Qayta urinib ko‘ring.';

class QolipSamplesScreen extends StatefulWidget {
  const QolipSamplesScreen({super.key});
  @override
  State<QolipSamplesScreen> createState() => _QolipSamplesScreenState();
}

class _QolipSamplesScreenState extends State<QolipSamplesScreen>
    with SingleTickerProviderStateMixin {
  final _scope = currentSessionReadScope();
  final _focus = FocusNode();
  final _search = TextEditingController();
  final _scroll = ScrollController();
  final _covers = OrderImageThumbCache();
  final _items = <QolipSampleProduct>[];
  List<String> _warehouses = const [];
  late final TabController _tabs;
  Timer? _debounce;
  bool _history = false, _loading = false, _more = false, _scanning = false;
  Object? _error;
  int _version = 0;
  bool get _current =>
      mounted && _scope == currentSessionReadScope() && _allowed();

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this)..addListener(_changeTab);
    _scroll.addListener(_moreIfNeeded);
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _tabs.dispose();
    _focus.dispose();
    _search.dispose();
    _scroll.dispose();
    _covers.clear();
    super.dispose();
  }

  void _changeTab() {
    if (!_current || _history == (_tabs.index == 1)) return;
    _history = _tabs.index == 1;
    _focus.unfocus();
    _load();
  }

  void _searchChanged(String value) {
    _debounce?.cancel();
    _version++;
    setState(() {
      _items.clear();
      _loading = true;
      _error = null;
    });
    _debounce = Timer(const Duration(milliseconds: 250), _load);
  }

  void _moreIfNeeded() {
    if (_scroll.hasClients &&
        _scroll.position.extentAfter < 320 &&
        _more &&
        !_loading &&
        _error == null) {
      _load(append: true);
    }
  }

  Future<void> _load({bool append = false}) async {
    if (!_current || (append && (_loading || !_more))) return;
    _debounce?.cancel();
    final version = ++_version;
    setState(() {
      _loading = true;
      _error = null;
      if (!append) _items.clear();
    });
    try {
      final page = await MobileApi.instance.qolipSampleProducts(
          query: _search.text.trim(), history: _history, offset: _items.length);
      if (!_current || version != _version) return;
      _warehouses = page.warehouses;
      _more = page.more;
      _items.addAll(page.items);
    } catch (e) {
      if (_current && version == _version) _error = e;
    } finally {
      if (_current && version == _version) setState(() => _loading = false);
    }
  }

  Future<void> _open(QolipSampleProduct product) async {
    if (!_current) return;
    _focus.unfocus();
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) =>
            _SampleHistory(product: product, warehouses: _warehouses)));
    if (_current) await _load();
  }

  Future<void> _scan() async {
    if (!_current || _scanning) return;
    setState(() => _scanning = true);
    try {
      final qr = (await showRawMaterialScanDialog(context,
              title: 'Andoza QR', manualLabel: 'QR kodi'))
          ?.trim();
      if (!_current || qr == null || qr.isEmpty) return;
      final sample = await MobileApi.instance.lookupQolipSample(qr);
      if (!mounted || !_current) return;
      await _showSample(context, sample);
    } catch (e) {
      if (mounted && _current) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_message(e))));
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
      valueListenable: AppSession.instance.revision,
      builder: (context, _, __) => !_current
          ? const SizedBox.shrink()
          : AppShell(
              title: 'Andozalar',
              subtitle: '',
              nativeTopBar: true,
              automaticallyImplyNativeLeading: false,
              contentPadding: EdgeInsets.zero,
              profileActionListenable: _focus,
              showProfileActionResolver: () => !_focus.hasFocus,
              titleWidget: AppSearchField(
                  controller: _search,
                  focusNode: _focus,
                  pageTitle: 'Andozalar',
                  hintText: 'Mahsulot, kod yoki mijoz',
                  leadingIcon: Icons.menu_rounded,
                  leadingTooltip:
                      MaterialLocalizations.of(context).openAppDrawerTooltip,
                  onBackWithContext: (ctx) =>
                      AppShellDrawerScope.maybeOf(ctx)?.openDrawer(),
                  onChanged: _searchChanged,
                  onClear: () {
                    _search.clear();
                    _searchChanged('');
                  }),
              drawer: QolipNavigationDrawer(
                  selectedIndex: 0,
                  selectedRouteName: AppRoutes.qolipSamples,
                  onNavigate: (route) =>
                      DrawerNavigation.openRoute(context, route)),
              bottom: const QolipDock(activeTab: null),
              actions: [
                IconButton(
                    tooltip: 'Andoza QR',
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                    onPressed: _scanning ? null : _scan),
                IconButton(
                    tooltip: 'Yangilash',
                    icon: const Icon(Icons.refresh),
                    onPressed: _load)
              ],
              appBarBottomLoading: _scanning,
              child: Column(children: [
                SurfaceTabBar(controller: _tabs, tabs: const [
                  Tab(text: 'Tayyor mahsulotlar'),
                  Tab(text: 'Andozalar')
                ]),
                Expanded(child: _list()),
              ]),
            ));

  Widget _list() {
    if (_items.isEmpty) {
      if (_loading) return const Center(child: AppLoadingIndicator());
      if (_error != null) {
        return AppRetryState(message: _message(_error!), onRetry: _load);
      }
      return Center(
          child: Text(_history ? 'Andoza topilmadi' : 'Mahsulot topilmadi'));
    }
    return QolipProductList(
        listKey: ValueKey('qolip-samples-$_history'),
        controller: _scroll,
        length: _items.length,
        hasMore: _more,
        pageError: _error,
        loadMore: () => _load(append: true),
        onRefresh: _load,
        itemBuilder: (context, index) {
          final item = _items[index];
          final subtitle = [
            item.code,
            if (item.count > 0) '${item.count} ta andoza',
            if (_history) formatUnixSecondsLocalDateTime(item.lastSampleAt),
            if (item.customer.isNotEmpty) item.customer
          ].join(' · ');
          return QolipProductContainerCard(
            key: ValueKey('sample-product-${item.code}'),
            container: QolipProductContainer(
                catalogId: item.code,
                code: item.code,
                name: item.name,
                itemGroup: '',
                children: const []),
            slot: M3SegmentedListGeometry.standaloneListSlotForIndex(
                index, _items.length),
            imageProviderCache: _covers,
            imageUrl: item.cover.isNotEmpty
                ? item.cover
                : item.imageOrderId.isEmpty
                    ? ''
                    : MobileApi.instance
                        .adminProductionMapOrderImageUrl(item.imageOrderId),
            subtitle: Text(subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall),
            trailing: const Icon(Icons.chevron_right_rounded),
            showExpandIcon: false,
            onToggle: () => _open(item),
            expanded: false,
            loading: false,
            errorMessage: null,
            onRetry: _load,
            containerSelectionMode: false,
            qolipSelectionMode: false,
            selectedContainer: false,
            selectedQolipCodes: const {},
            reworkCodes: const {},
            sharing: false,
            onShare: null,
            onLongPress: null,
            onToggleQolip: (_) {},
            onPrintCodeQr: (_) {},
            onCopyCode: (_) {},
            onEditQolip: (_) {},
            onAdd: () {},
          );
        });
  }
}
