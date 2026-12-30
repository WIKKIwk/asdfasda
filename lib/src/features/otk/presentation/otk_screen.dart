import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app/access/route_access.dart';
import '../../../app/app_routes.dart';
import '../../../core/api/mobile_api.dart';
import '../../../core/session/session_read_scope.dart';
import '../../../core/widgets/buttons/app_action_button_styles.dart';
import '../../../core/widgets/feedback/m3_confirm_dialog.dart';
import '../../../core/widgets/filters/expandable_filter_chip.dart';
import '../../../core/widgets/forms/app_search_field.dart';
import '../../../core/widgets/lists/app_segment_surface_card.dart';
import '../../../core/widgets/navigation/surface_tab_bar.dart';
import '../../../core/widgets/pickers/m3_picker_sheet.dart';
import '../../../core/widgets/scanner/raw_material_scan_dialog.dart';
import '../../../core/widgets/shell/app_shell.dart';
import '../../production/logic/order_identity.dart';
import '../../production/logic/production_map_chain.dart';
import '../../production/models/production_map_models.dart';
import '../../production/presentation/widgets/opened_order_list.dart';
import 'otk_history.dart';
import 'otk_navigation.dart';

class OtkScreen extends StatefulWidget {
  const OtkScreen({super.key});
  @override
  State<OtkScreen> createState() => _OtkScreenState();
}

class _OtkOrdersTab {
  _OtkOrdersTab({required this.withSamples});

  final bool withSamples;
  final search = TextEditingController();
  final orders = <ProductionMapSaved>[];
  final counts = <String, int>{};
  Map<String, String> machines = const {};
  Timer? debounce;
  int version = 0, offset = 0;
  bool loading = false, more = false, expanded = false;
  String filter = '';
  String? error;

  void dispose() {
    debounce?.cancel();
    search.dispose();
  }
}

class _OtkScreenState extends State<OtkScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final _scope = currentSessionReadScope();
  final _focus = FocusNode();
  final _orders = _OtkOrdersTab(withSamples: false);
  final _samples = _OtkOrdersTab(withSamples: true);
  late _OtkOrdersTab _active = _orders;
  bool _scanning = false;

  bool get _current =>
      mounted &&
      currentSessionReadScope() == _scope &&
      RouteAccess.canOpen(AppRoutes.otkHome);

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this)..addListener(_changeTab);
    _load(_orders);
  }

  void _changeTab() {
    final next = _tabs.index == 1 ? _samples : _orders;
    if (next == _active) return;
    _focus.unfocus();
    setState(() => _active = next);
    if (next == _samples) _load(next);
  }

  @override
  void dispose() {
    _tabs.dispose();
    _orders.dispose();
    _samples.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _searchChanged(String value) {
    final tab = _active;
    tab.debounce?.cancel();
    tab.version++;
    setState(() {
      tab.orders.clear();
      tab.more = false;
      tab.loading = true;
      tab.error = null;
    });
    tab.debounce = Timer(const Duration(milliseconds: 300), () => _load(tab));
  }

  Future<void> _load(_OtkOrdersTab tab, {bool append = false}) async {
    if (!mounted || !_current) return;
    tab.debounce?.cancel();
    final version = ++tab.version;
    setState(() {
      tab.loading = true;
      tab.error = null;
    });
    try {
      final page = await MobileApi.instance.otkOrders(
          withSamples: tab.withSamples,
          query: tab.search.text.trim(),
          apparatus: tab.filter,
          offset: append ? tab.offset : 0);
      if (!_current || version != tab.version) return;
      setState(() {
        if (!append) {
          tab.orders.clear();
          tab.counts.clear();
          tab.machines = page.machines;
          tab.offset = 0;
        }
        final ids = tab.orders.map((e) => e.map.id).toSet();
        tab.orders.addAll(page.orders.where((e) => ids.add(e.map.id)));
        tab.counts.addAll(page.sampleCounts);
        tab.offset += page.orders.length;
        tab.more = page.more;
      });
    } catch (e) {
      if (_current && version == tab.version) {
        setState(() => tab.error = otkError(e));
      }
    } finally {
      if (_current && version == tab.version) {
        setState(() => tab.loading = false);
      }
    }
  }

  Future<void> _open(ProductionMapSaved order,
      {String qr = '', String stageId = '', String apparatus = ''}) async {
    if (!mounted || !_current) return;
    _focus.unfocus();
    final stages = productionMapLinearWorkStages(order.map)
        .where((s) => s.isApparatus)
        .toList();
    ProductionMapChainStage? selected;
    if (qr.isNotEmpty) {
      selected = stages
          .where((s) => s.nodeId == stageId && s.apparatusId == apparatus)
          .firstOrNull;
      if (selected == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Rulon bosqichi aniqlanmadi. Buyurtmadan tanlang.')));
        return;
      }
    } else if (_orders.filter.isNotEmpty) {
      final matches = stages.where((s) => s.apparatusId == _orders.filter);
      if (matches.length == 1) selected = matches.single;
    }
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => _OrderSamples(
            order: order,
            stages: stages,
            initial: selected,
            rollQr: qr,
            machines: _orders.machines)));
    if (_current && _active == _samples) await _load(_samples);
  }

  Future<void> _openHistory(ProductionMapSaved order) async {
    if (!_current) return;
    _focus.unfocus();
    final number = order.documentOrderNumber.isNotEmpty
        ? order.documentOrderNumber
        : openedOrderDisplayCode(order.map);
    await showOtkHistory(context, order.map.id,
        map: order.map,
        canPrint: true,
        orderLabel: '№$number · ${order.map.title}');
  }

  Future<void> _scan() async {
    if (!_current || _scanning) return;
    setState(() => _scanning = true);
    try {
      final qr = (await showRawMaterialScanDialog(context,
                  title: 'Andoza yoki rulon QR', manualLabel: 'QR kodi'))
              ?.trim() ??
          '';
      if (!_current || qr.isEmpty) return;
      final result = await MobileApi.instance.otkLookup(qr);
      if (!mounted || !_current) return;
      if (result.sample case final sample?) {
        await showOtkSample(context, sample, canPrint: true);
      } else {
        await _open(result.order!,
            qr: qr, stageId: result.stageId, apparatus: result.apparatus);
      }
    } catch (e) {
      if (mounted && _current) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(otkError(e))));
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    return AppShell(
        title: 'OTK',
        subtitle: 'Sifat nazorati',
        nativeTopBar: true,
        automaticallyImplyNativeLeading: false,
        profileActionListenable: _focus,
        showProfileActionResolver: () => !_focus.hasFocus,
        titleWidget: AppSearchField(
            controller: _active.search,
            focusNode: _focus,
            showLeading: false,
            hintText: 'Buyurtma, mahsulot yoki mijoz',
            onChanged: _searchChanged,
            onClear: () {
              _active.search.clear();
              _searchChanged('');
            }),
        contentPadding: EdgeInsets.zero,
        bottom: const OtkDock(),
        appBarBottomLoading: _scanning,
        actions: [
          IconButton(
              tooltip: 'QR skaner',
              icon: const Icon(Icons.qr_code_scanner),
              onPressed: _scanning ? null : _scan),
          IconButton(
              tooltip: 'Yangilash',
              icon: const Icon(Icons.refresh),
              onPressed: () => _load(_active)),
        ],
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SurfaceTabBar(controller: _tabs, tabs: const [
            Tab(text: 'Buyurtmalar'),
            Tab(text: 'Andozalar'),
          ]),
          Expanded(
              child: TabBarView(controller: _tabs, children: [
            _orderList(_orders),
            _orderList(_samples),
          ])),
        ]));
  }

  Widget _orderList(_OtkOrdersTab tab) {
    final open = tab.withSamples ? _openHistory : _open;
    return RefreshIndicator(
        onRefresh: () => _load(tab),
        child: CustomScrollView(
            key: PageStorageKey(tab.withSamples),
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                  child: ExpandableFilterChip<String>(
                      label: 'Uskuna',
                      emptyLabel: 'Barchasi',
                      icon: Icons.precision_manufacturing_outlined,
                      selectedValue: tab.filter.isEmpty ? null : tab.filter,
                      options: [
                        const FilterChipOption(value: '', label: 'Barchasi'),
                        for (final e in tab.machines.entries)
                          FilterChipOption(value: e.key, label: e.value)
                      ],
                      expanded: tab.expanded,
                      onToggle: () =>
                          setState(() => tab.expanded = !tab.expanded),
                      onSelect: (value) {
                        setState(() {
                          tab.filter = value == tab.filter ? '' : value;
                          tab.expanded = false;
                          tab.orders.clear();
                          tab.more = false;
                        });
                        _load(tab);
                      })),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                sliver: OpenedOrderList(
                    asSliver: true,
                    rowGap: 2,
                    orders: tab.orders,
                    countLabel: tab.withSamples
                        ? (order) => '${tab.counts[order.map.id]!} ta andoza'
                        : null,
                    apparatusCatalog: const [],
                    customerNameByMapId: const {},
                    orderStatusesByOrderId: const {},
                    orderControlsByOrderId: const {},
                    queueStatesByApparatus: const {},
                    stageStatesByOrderId: const {},
                    queueActionControlsByApparatus: const {},
                    visibleOrderIdsByApparatus: const {},
                    onInfoOrder: open,
                    onLongPressOrder: open),
              ),
              SliverToBoxAdapter(
                  child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: tab.loading
                          ? const LinearProgressIndicator()
                          : tab.error != null
                              ? TextButton(
                                  onPressed: () => _load(tab),
                                  child: Text(tab.error!))
                              : tab.more
                                  ? TextButton(
                                      onPressed: () => _load(tab, append: true),
                                      child: const Text('Yana yuklash'))
                                  : tab.orders.isEmpty
                                      ? Center(
                                          child: Text(tab.withSamples
                                              ? 'Andoza topilmadi'
                                              : 'Buyurtma topilmadi'))
                                      : const SizedBox.shrink())),
            ]));
  }
}

class _OrderSamples extends StatefulWidget {
  const _OrderSamples(
      {required this.order,
      required this.stages,
      required this.initial,
      required this.rollQr,
      required this.machines});
  final ProductionMapSaved order;
  final List<ProductionMapChainStage> stages;
  final ProductionMapChainStage? initial;
  final String rollQr;
  final Map<String, String> machines;
  @override
  State<_OrderSamples> createState() => _OrderSamplesState();
}

class _OrderSamplesState extends State<_OrderSamples> {
  final _scope = currentSessionReadScope();
  late ProductionMapChainStage? _stage = widget.initial;
  String? _attempt, _error;
  bool _busy = false;
  int _version = 0;
  bool get _current =>
      mounted &&
      _scope == currentSessionReadScope() &&
      RouteAccess.canOpen(AppRoutes.otkHome);
  String get _number => widget.order.documentOrderNumber.isNotEmpty
      ? widget.order.documentOrderNumber
      : openedOrderDisplayCode(widget.order.map);
  String _title(ProductionMapChainStage s) =>
      '${widget.stages.indexOf(s) + 1}. ${s.displayTitle}';
  String _machineSubtitle(ProductionMapChainStage s) {
    final name = widget.machines[s.apparatusId]?.trim() ?? '';
    return name.toLowerCase() == s.displayTitle.trim().toLowerCase()
        ? ''
        : name;
  }

  Future<void> _choose() async {
    if (!_current || _busy || widget.rollQr.isNotEmpty) return;
    final stage = await showModalBottomSheet<ProductionMapChainStage>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.32),
        sheetAnimationStyle: kM3PickerSheetAnimation,
        builder: (context) => M3PickerSheet<ProductionMapChainStage>(
            title: 'Bosqichni tanlang',
            hintText: 'Bosqich yoki uskuna',
            items: widget.stages,
            itemTitle: _title,
            itemSubtitle: _machineSubtitle,
            matchesQuery: (item, q) =>
                '${_title(item)} ${_machineSubtitle(item)}'
                    .toLowerCase()
                    .contains(q.toLowerCase()),
            onSelected: (item) => Navigator.pop(context, item)));
    if (_current && stage != null && stage != _stage) {
      setState(() {
        _stage = stage;
        _attempt = null;
        _error = null;
      });
    }
  }

  Future<void> _create() async {
    final stage = _stage;
    if (stage == null || _busy || !_current) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_attempt == null) {
        final machine = _machineSubtitle(stage);
        final stageLabel =
            [_title(stage), if (machine.isNotEmpty) machine].join(' · ');
        final confirmed = await showM3ConfirmDialog(
            context: context,
            title: 'Andoza olish',
            message: '№$_number · ${widget.order.map.title}\n$stageLabel',
            cancelLabel: 'Bekor qilish',
            confirmLabel: 'Andoza olish');
        if (!_current || confirmed != true) return;
        _attempt = newOtkRequestId();
      }
      final sample = await MobileApi.instance.createOtkSample(
          requestId: _attempt!,
          orderId: widget.order.map.id,
          stageId: stage.nodeId,
          apparatus: stage.apparatusId!,
          rollQr: widget.rollQr);
      if (!mounted || !_current) return;
      setState(() {
        _version++;
        _attempt = null;
      });
      await showOtkSample(context, sample, canPrint: true, fresh: true);
    } catch (e) {
      if (_current) setState(() => _error = otkError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final stage = _stage;
    final subtitle = stage == null
        ? ''
        : widget.rollQr.isNotEmpty
            ? widget.rollQr
            : _machineSubtitle(stage);
    return AppShell(
        title: 'Buyurtma №$_number',
        subtitle: 'OTK',
        nativeTopBar: true,
        bottom: const OtkDock(),
        contentPadding: const EdgeInsets.symmetric(horizontal: 2),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AppSegmentSurfaceCard(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                ListTile(
                    title: Text(widget.order.map.title,
                        maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text(widget.order.map.customerName)),
                ListTile(
                    leading: const Icon(Icons.account_tree_outlined),
                    title: Text(
                        stage == null ? 'Bosqichni tanlang' : _title(stage)),
                    subtitle: subtitle.isEmpty
                        ? null
                        : Text(subtitle,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: widget.rollQr.isEmpty
                        ? const Icon(Icons.expand_more)
                        : const Icon(Icons.qr_code),
                    onTap: _busy || widget.rollQr.isNotEmpty ? null : _choose),
                if (_error != null)
                  Text(_error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                FilledButton.icon(
                    style: appFilledActionButtonStyle(),
                    onPressed: _busy
                        ? null
                        : stage == null
                            ? _choose
                            : _create,
                    icon: const Icon(Icons.add_rounded),
                    label: Text(_busy
                        ? 'Kutilmoqda…'
                        : _attempt == null
                            ? 'Andoza olish'
                            : 'Qayta urinish')),
              ])),
          Padding(
              padding: const EdgeInsets.all(12),
              child: Text('Buyurtma andozalari',
                  style: Theme.of(context).textTheme.titleMedium)),
          Expanded(
              child: OtkHistory(
                  key: ValueKey(_version),
                  orderId: widget.order.map.id,
                  map: widget.order.map,
                  canPrint: true)),
        ]));
  }
}
