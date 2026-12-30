part of 'qolip_samples_screen.dart';

UsbRpsPrintRequest qolipSampleLabel(
    QolipSample row, String printer, String mode) {
  String short(String text) =>
      String.fromCharCodes(text.replaceAll(RegExp(r'\s+'), ' ').runes.take(38));
  return UsbRpsPrintRequest(
      epc: row.qr,
      itemCode: row.qr,
      itemName: row.name,
      warehouse: row.warehouse,
      printer: printer,
      printMode: mode,
      grossQty: 1,
      unit: 'dona',
      labelKind: 'paddon_code',
      paddonLabelLines: [
        'ACCORD QOLIP ANDOZA  #${row.id}',
        short(row.name),
        'Kod: ${short(row.code)}',
        if (row.customer.isNotEmpty) 'Mijoz: ${short(row.customer)}',
        'Qolipchi: ${short(row.actor)}',
        formatUnixSecondsLocalDateTime(row.createdAt),
        row.qr,
      ]);
}

Future<void> _showSample(BuildContext context, QolipSample row,
        {bool fresh = false}) =>
    showSampleQr(context,
        id: row.id,
        qr: row.qr,
        title: row.name,
        canPrint: _allowed,
        fresh: fresh,
        label: (printer, mode) => qolipSampleLabel(row, printer, mode),
        details: [
          RpsQrDetail('Mahsulot kodi', row.code),
          if (row.customer.isNotEmpty) RpsQrDetail('Mijoz', row.customer),
          RpsQrDetail('Ombor', row.warehouse),
          RpsQrDetail('Qolipchi', row.actor),
          RpsQrDetail(
              'Olingan vaqt', formatUnixSecondsLocalDateTime(row.createdAt))
        ]);

class _SampleHistory extends StatefulWidget {
  const _SampleHistory({required this.product, required this.warehouses});
  final QolipSampleProduct product;
  final List<String> warehouses;
  @override
  State<_SampleHistory> createState() => _SampleHistoryState();
}

class _SampleHistoryState extends State<_SampleHistory> {
  final _scope = currentSessionReadScope();
  final _rows = <QolipSample>[];
  bool _busy = false, _loading = false, _more = false;
  String? _error, _writeError;
  ({String warehouse, String id})? _attempt;
  bool get _current =>
      mounted && _scope == currentSessionReadScope() && _allowed();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool append = false}) async {
    if (!_current || _loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await MobileApi.instance.qolipSamples(widget.product.code,
          before: append ? _rows.last.id : '0');
      if (!_current) return;
      if (!append) _rows.clear();
      _rows.addAll(page.samples);
      _more = page.more;
    } catch (e) {
      if (_current) _error = _message(e);
    } finally {
      if (_current) setState(() => _loading = false);
    }
  }

  Future<String?> _warehouse() async {
    final names = widget.warehouses;
    if (names.length == 1) return names.single;
    return showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (context) => M3PickerSheet<String>(
            title: 'Omborni tanlang',
            hintText: 'Ombor',
            items: names,
            itemTitle: (name) => name,
            itemSubtitle: (_) => '',
            matchesQuery: (name, q) =>
                name.toLowerCase().contains(q.toLowerCase()),
            onSelected: (name) => Navigator.pop(context, name)));
  }

  Future<void> _create() async {
    if (!_current || _busy || _loading) return;
    setState(() {
      _busy = true;
      _writeError = null;
    });
    final product = widget.product;
    try {
      if (_attempt == null) {
        final warehouse = await _warehouse();
        if (!mounted || !_current || warehouse == null) return;
        final confirmed = await showM3ConfirmDialog(
            context: context,
            title: 'Andoza olish',
            message: '${product.name} · ${product.code}\n$warehouse',
            cancelLabel: 'Bekor qilish',
            confirmLabel: 'Andoza olish');
        if (!_current || confirmed != true) return;
        _attempt = (warehouse: warehouse, id: newSampleRequestId());
      }
      final row = await MobileApi.instance.createQolipSample(
          code: product.code,
          warehouse: _attempt!.warehouse,
          requestId: _attempt!.id);
      if (!mounted || !_current) return;
      _attempt = null;
      _rows.removeWhere((old) => old.id == row.id);
      _rows.insert(0, row);
      setState(() {});
      await _showSample(context, row, fresh: true);
    } catch (e) {
      if (_current) _writeError = _message(e);
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    return ValueListenableBuilder<int>(
        valueListenable: AppSession.instance.revision,
        builder: (context, _, __) => !_current
            ? const SizedBox.shrink()
            : AppShell(
                title: 'Mahsulot andozalari',
                subtitle: product.code,
                nativeTopBar: true,
                bottom: const QolipDock(activeTab: null),
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppSegmentSurfaceCard(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                            ListTile(
                                title: Text(product.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis),
                                subtitle: Text(
                                    [
                                      product.code,
                                      if (product.customer.isNotEmpty)
                                        product.customer
                                    ].join(' · '),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis)),
                            if (_writeError != null)
                              Text(_writeError!,
                                  style: TextStyle(
                                      color:
                                          Theme.of(context).colorScheme.error)),
                            if (product.canCreate)
                              FilledButton.icon(
                                  style: appFilledActionButtonStyle(),
                                  onPressed: _busy ||
                                          _loading ||
                                          widget.warehouses.isEmpty
                                      ? null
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
                          child: Text('Andozalar tarixi',
                              style: Theme.of(context).textTheme.titleMedium)),
                      Expanded(
                          child: ListView.builder(
                              itemCount: _rows.length + 1,
                              padding: EdgeInsets.only(
                                  bottom:
                                      MediaQuery.viewPaddingOf(context).bottom +
                                          112),
                              itemBuilder: (context, index) {
                                if (index == _rows.length) {
                                  if (_loading) {
                                    return const LinearProgressIndicator();
                                  }
                                  if (_error != null) {
                                    return AppRetryState(
                                        message: _error,
                                        onRetry: () =>
                                            _load(append: _rows.isNotEmpty));
                                  }
                                  if (_more) {
                                    return TextButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _load(append: true),
                                        child: const Text('Yana yuklash'));
                                  }
                                  return _rows.isEmpty
                                      ? const Center(
                                          child: Text('Hali andoza olinmagan'))
                                      : const SizedBox.shrink();
                                }
                                final row = _rows[index];
                                final stamp = formatUnixSecondsLocalDateTime(
                                        row.createdAt)
                                    .split(' ');
                                return HistoryEventRow(
                                    key: ValueKey(row.qr),
                                    slot: M3SegmentedListGeometry
                                        .standaloneListSlotForIndex(
                                            index, _rows.length),
                                    icon: Icons.qr_code_rounded,
                                    title: row.qr,
                                    subtitle:
                                        '${row.actor} · ${row.warehouse} · ${stamp.first}',
                                    timeLabel: stamp.last,
                                    onTap: () {
                                      if (_current && !_busy) {
                                        _showSample(context, row);
                                      }
                                    });
                              })),
                    ])));
  }
}
