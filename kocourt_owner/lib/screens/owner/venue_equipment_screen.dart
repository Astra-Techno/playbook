import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../../widgets/tab_status.dart';
import 'equipment_fields.dart';
import 'owner_copy.dart';

class VenueEquipmentScreen extends StatefulWidget {
  final int courtId;
  const VenueEquipmentScreen({super.key, required this.courtId});

  @override
  State<VenueEquipmentScreen> createState() => _VenueEquipmentScreenState();
}

class _VenueEquipmentScreenState extends State<VenueEquipmentScreen> {
  bool _loading = true;
  bool _acting = false;
  String? _error;
  List<Map<String, dynamic>> _items = const [];

  static final _digits = [FilteringTextInputFormatter.digitsOnly];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    String? error;
    var items = _items;
    try {
      final res = await Api().get('/courts/${widget.courtId}/equipment');
      items = equipmentRows(res.data);
    } catch (caught) {
      error = Api.failureMessage(caught, fallback: 'Could not load equipment.');
    }
    if (!mounted) return;
    setState(() {
      _error = error;
      if (error == null) _items = items;
      _loading = false;
    });
  }

  Future<void> _addItem() async {
    final name = TextEditingController();
    final quantity = TextEditingController(text: '1');
    final deposit = TextEditingController(text: '0');
    final rental = TextEditingController(text: '0');
    final body = await showAppSheet<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => FormSheet(
        title: ot('Add item'),
        subtitle: ot('A rental does not create a booking or a payment.'),
        submitLabel: 'Add item',
        onSubmit: () {
          final body = equipmentBody(name: name.text, quantity: quantity.text, deposit: deposit.text, rental: rental.text);
          if (body == null) {
            ctx.toastError(ot('Add a name, a quantity from 1 to 200, and a deposit.'));
            return;
          }
          Navigator.pop(ctx, body);
        },
        children: [
          AppTextField(controller: name, label: ot('Item name'), hint: 'e.g. Racket', autofocus: true),
          Row(
            children: [
              Expanded(child: AppTextField(controller: quantity, label: ot('Quantity on hand'), keyboardType: TextInputType.number, inputFormatters: _digits)),
              const SizedBox(width: 12),
              Expanded(child: AppTextField(controller: deposit, label: ot('Deposit (₹)'), keyboardType: TextInputType.number, inputFormatters: _digits)),
            ],
          ),
          AppTextField(
            controller: rental,
            label: ot('Rent per booking (₹)'),
            helperText: ot('Above 0: players can add it when booking'),
            keyboardType: TextInputType.number,
            inputFormatters: _digits,
          ),
        ],
      ),
    );
    for (final c in [name, quantity, deposit, rental]) {
      c.dispose();
    }
    if (body == null) return;
    await _run(() => Api().post('/courts/${widget.courtId}/equipment', data: body), 'The item could not be saved.');
  }

  Future<void> _rent(Map item) async {
    final player = TextEditingController();
    final quantity = TextEditingController(text: '1');
    final body = await showAppSheet<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => FormSheet(
        title: 'Rent out ${item['name'] ?? ''}',
        submitLabel: 'Rent out',
        onSubmit: () {
          final body = rentalBody(player.text, quantity.text);
          if (body == null) {
            ctx.toastError(ot('Add the player name and a quantity.'));
            return;
          }
          Navigator.pop(ctx, body);
        },
        children: [
          AppTextField(controller: player, label: ot('Player name'), autofocus: true),
          AppTextField(controller: quantity, label: ot('Quantity'), keyboardType: TextInputType.number, inputFormatters: _digits),
        ],
      ),
    );
    player.dispose();
    quantity.dispose();
    if (body == null) return;
    await _run(() => Api().post('/equipment/${_id(item)}/rentals', data: body), 'The rental could not be saved.');
  }

  Future<void> _return(int rentalId, String depositStatus) async {
    final body = returnBody(depositStatus);
    if (body == null) return;
    final ok = await _run(() => Api().post('/equipment-rentals/$rentalId/return', data: body), 'The return could not be saved.');
    if (ok && mounted) context.toastSuccess(depositStatus == 'kept' ? 'Kit returned. Deposit kept.' : 'Kit returned. Deposit given back.');
  }

  /// One action at a time, then reload the list.
  Future<bool> _run(Future<Object?> Function() call, String fallback) async {
    setState(() => _acting = true);
    try {
      await call();
      await _load();
      return true;
    } catch (caught) {
      if (mounted) context.toastError(Api.failureMessage(caught, fallback: fallback));
      return false;
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  int _id(Map row) => int.tryParse('${row['id']}') ?? 0;

  @override
  Widget build(BuildContext context) {
    final brand = context.brand;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(ot('Equipment'), style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [IconButton(tooltip: ot('Add item'), onPressed: _acting ? null : _addItem, icon: const Icon(AppIcons.plus))],
      ),
      body: _loading
          ? AppLoader()
          : RefreshIndicator(
              onRefresh: _load,
              color: brand.primary,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                children: [
                  if (_error != null) TabErrorBanner(message: _error!, onRetry: _load),
                  if (_error == null && _items.isEmpty)
                    Padding(
                      padding: EdgeInsets.only(top: 80),
                      child: TabEmptyMessage(
                        icon: AppIcons.layoutGrid,
                        title: ot('No equipment yet'),
                        subtitle: ot('Tap + to add an item with a quantity and a deposit'),
                      ),
                    ),
                  for (final item in _items) _itemCard(item),
                ],
              ),
            ),
    );
  }

  Widget _itemCard(Map<String, dynamic> item) {
    final rentals = (item['rentals'] as List? ?? const []).whereType<Map>();
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.md), border: Border.all(color: AppColors.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${item['name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          const SizedBox(height: 2),
          Text(equipmentLine(item), style: TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.3)),
          if (rentals.isNotEmpty) const Divider(height: 20),
          for (final rental in rentals)
            Row(
              children: [
                Expanded(
                  child: Text('${rental['display_name']} · ${rental['quantity']} · Deposit held', style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
                TextButton(onPressed: _acting ? null : () => _return(_id(rental), 'returned'), child: Text(ot('Give deposit back'))),
                TextButton(onPressed: _acting ? null : () => _return(_id(rental), 'kept'), child: Text(ot('Keep deposit'))),
              ],
            ),
          if (item['status'] == 'active')
            TextButton.icon(
              onPressed: _acting ? null : () => _rent(item),
              icon: const Icon(AppIcons.plus, size: 16),
              label: Text(ot('Rent out')),
            ),
        ],
      ),
    );
  }
}
