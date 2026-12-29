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

class _OtkScreenState extends State<OtkScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final _scope = currentSessionReadScope();
  final _search = TextEditingController();
  final _focus = FocusNode();
  final _orders = <ProductionMapSaved>[];
  Map<String, String> _machines = const {};
  Timer? _debounce;
  int _version = 0, _offset = 0, _historyVersion = 0;
  bool _loading = false,
      _more = false,
      _expanded = false,
      _history = false,
      _scanning = false;
  String _filter = '';
  String? _error;
  bool get _current =>
      mounted &&
      currentSessionReadScope() == _scope &&
      RouteAccess.canOpen(AppRoutes.otkHome);

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this)..addListener(_changeTab);
    _load();
  }

  void _changeTab() {
    final history = _tabs.index == 1;
    if (history == _history) return;
    _focus.unfocus();
    setState(() => _history = history);
  }

  @override
  void dispose() {
    _tabs.dispose();
    _debounce?.cancel();
    _search.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _searchChanged(String value) {
    _debounce?.cancel();
    _version++;
    setState(() {
      _orders.clear();
      _more = false;
      _loading = true;
      _error = null;
    });
    _debounce = Timer(const Duration(milliseconds: 300), _load);
  }

  Future<void> _load({bool append = false}) async {
    if (!mounted || !_current) return;
    _debounce?.cancel();
    final version = ++_version;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await MobileApi.instance.otkOrders(
          query: _search.text.trim(),
          apparatus: _filter,
          offset: append ? _offset : 0);
      if (!_current || version != _version) return;
      setState(() {
        if (!append) {
          _orders.clear();
          _machines = page.machines;
          _offset = 0;
        }
        final ids = _orders.map((e) => e.map.id).toSet();
        _orders.addAll(page.orders.where((e) => ids.add(e.map.id)));
        _offset += page.orders.length;
        _more = page.more;
      });
    } catch (e) {
      if (_current && version == _version) setState(() => _error = otkError(e));
    } finally {
      if (_current && version == _version) setState(() => _loading = false);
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
    } else if (_filter.isNotEmpty) {
      final matches = stages.where((s) => s.apparatusId == _filter);
      if (matches.length == 1) selected = matches.single;
    }
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => _OrderSamples(
            order: order,
            stages: stages,
            initial: selected,
            rollQr: qr,
            machines: _machines)));
    if (_current) setState(() => _historyVersion++);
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
        titleWidget: _history
            ? null
            : AppSearchField(
                controller: _search,
                focusNode: _focus,
                showLeading: false,
                hintText: 'Buyurtma, mahsulot yoki mijoz',
                onChanged: _searchChanged,
                onClear: () {
                  _search.clear();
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
              onPressed: () {
                if (_history) {
                  setState(() => _historyVersion++);
                } else {
                  _load();
                }
              }),
        ],
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SurfaceTabBar(controller: _tabs, tabs: const [
            Tab(text: 'Buyurtmalar'),
            Tab(text: 'Andozalar'),
          ]),
          Expanded(
              child: TabBarView(controller: _tabs, children: [
            RefreshIndicator(
                onRefresh: _load,
                child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverToBoxAdapter(
                          child: ExpandableFilterChip<String>(
                              label: 'Uskuna',
                              emptyLabel: 'Barchasi',
                              icon: Icons.precision_manufacturing_outlined,
                              selectedValue: _filter.isEmpty ? null : _filter,
                              options: [
                                const FilterChipOption(
                                    value: '', label: 'Barchasi'),
                                for (final e in _machines.entries)
                                  FilterChipOption(value: e.key, label: e.value)
                              ],
                              expanded: _expanded,
                              onToggle: () =>
                                  setState(() => _expanded = !_expanded),
                              onSelect: (value) {
                                setState(() {
                                  _filter = value == _filter ? '' : value;
                                  _expanded = false;
                                  _orders.clear();
                                  _more = false;
                                });
                                _load();
                              })),
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        sliver: OpenedOrderList(
                          asSliver: true,
                          rowGap: 2,
                          orders: _orders,
                          apparatusCatalog: const [],
                          customerNameByMapId: const {},
                          orderStatusesByOrderId: const {},
                          orderControlsByOrderId: const {},
                          queueStatesByApparatus: const {},
                          stageStatesByOrderId: const {},
                          queueActionControlsByApparatus: const {},
                          visibleOrderIdsByApparatus: const {},
                          onInfoOrder: _open,
                          onLongPressOrder: _open),
                      ),
                      SliverToBoxAdapter(
                          child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: _loading
                                  ? const LinearProgressIndicator()
                                  : _error != null
                                      ? TextButton(
                                          onPressed: _load,
                                          child: Text(_error!))
                                      : _more
                                          ? TextButton(
                                              onPressed: () =>
                                                  _load(append: true),
                                              child: const Text('Yana yuklash'))
                                          : _orders.isEmpty
                                              ? const Center(
                                                  child: Text(
                                                      'Buyurtma topilmadi'))
                                              : const SizedBox.shrink())),
                    ])),
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: OtkHistory(key: ValueKey(_historyVersion), canPrint: true)),
          ])),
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
                  showOrder: false,
                  canPrint: true)),
        ]));
  }
}
