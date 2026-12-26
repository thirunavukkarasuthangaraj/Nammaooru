import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../core/localization/language_provider.dart';
import '../models/food_order_models.dart';
import '../services/food_order_service.dart';

/// Bulk food ordering for one shop: ready packs for a small group, or a
/// per-guest meal plan for a function. Veg only.
///
/// Two modes share one screen because the bottom half - when, where, notes,
/// total - is the same for both. Only the "what" differs.
class FoodOrderScreen extends StatefulWidget {
  final int shopId;
  final String shopName;

  /// The menu, when the caller has already loaded it. Saves a second request.
  final FoodMenu? initialMenu;

  /// Replaced in tests and in the developer preview.
  final FoodOrderService? service;

  const FoodOrderScreen({
    super.key,
    required this.shopId,
    required this.shopName,
    this.initialMenu,
    this.service,
  });

  @override
  State<FoodOrderScreen> createState() => _FoodOrderScreenState();
}

enum _Mode { pack, function }

class _C {
  static const deep = Color(0xFF14532D);
  static const green = Color(0xFF1F8A4C);
  static const greenSoft = Color(0xFFE8F5EC);
  static const amber = Color(0xFFF59E0B);
  static const amberSoft = Color(0xFFFFF4DC);
  static const bg = Color(0xFFF4F6F5);
  static const ink = Color(0xFF16201A);
  static const muted = Color(0xFF6B7770);
  static const line = Color(0xFFE3E8E5);
}

class _FoodOrderScreenState extends State<FoodOrderScreen> {
  late final FoodOrderService _service = widget.service ?? FoodOrderService();
  final _money = NumberFormat.decimalPattern('en_IN');
  final _addressCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  late Future<FoodMenu> _menuFuture;
  FoodMenu? _menu;

  _Mode _mode = _Mode.pack;

  // Pack mode
  final Map<String, int> _packQty = {};
  String _category = 'all';

  // Function mode
  /// A real plan id, or [_custom] when the customer builds their own menu.
  String? _planId;
  static const _custom = '__custom__';
  final Set<String> _dishes = {};
  int _guests = 50;
  final Set<String> _addOns = {};
  String _eventType = 'Wedding';

  // Shared
  DateTime? _date;
  TimeOfDay? _time;
  bool _delivery = true;

  bool _ta = false;

  static const _eventTypes = [
    ['Wedding', 'திருமணம்', '💍'],
    ['Engagement', 'நிச்சயதார்த்தம்', '💐'],
    ['House warming', 'கிரகப்பிரவேசம்', '🏠'],
    ['Ear piercing', 'காது குத்து', '✨'],
    ['Birthday', 'பிறந்தநாள்', '🎂'],
    ['Other', 'மற்றவை', '🎊'],
  ];

  static const _categories = [
    ['all', 'All', 'அனைத்தும்'],
    ['rice', 'Rice', 'சாதம்'],
    ['mix', 'Mix packs', 'மிக்ஸ்'],
    ['tiffin', 'Tiffin', 'டிபன்'],
    ['sweet', 'Sweets', 'இனிப்பு'],
  ];

  @override
  void initState() {
    super.initState();
    _menuFuture = _load();
  }

  @override
  void dispose() {
    _addressCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<FoodMenu> _load() async {
    final menu = widget.initialMenu ?? await _service.getMenu(widget.shopId);
    if (!mounted) return menu;
    setState(() {
      _menu = menu;
      _guests = menu.minFunctionGuests;
      // Start on the plan the shop marks popular, so the total is never blank.
      if (menu.plans.isNotEmpty) {
        _planId = menu.plans
            .firstWhere((p) => p.popular, orElse: () => menu.plans.first)
            .id;
      }
      if (menu.packs.isEmpty && menu.plans.isNotEmpty) _mode = _Mode.function;
    });
    return menu;
  }

  String _t(String en, String ta) => _ta ? ta : en;

  String _rs(num value) => '₹${_money.format(value.round())}';

  String _fmtPct(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

  // --------------------------------------------------------------------------
  // Totals
  // --------------------------------------------------------------------------

  MealPlan? get _plan {
    final menu = _menu;
    if (menu == null || _planId == null) return null;
    for (final p in menu.plans) {
      if (p.id == _planId) return p;
    }
    return null;
  }

  int get _packPeople {
    final menu = _menu;
    if (menu == null) return 0;
    var people = 0;
    for (final p in menu.packs) {
      people += p.serves * (_packQty[p.id] ?? 0);
    }
    return people;
  }

  int get _packDishes => _packQty.values.where((q) => q > 0).length;

  double get _packTotal {
    final menu = _menu;
    if (menu == null) return 0;
    var total = 0.0;
    for (final p in menu.packs) {
      total += p.price * (_packQty[p.id] ?? 0);
    }
    return total;
  }

  bool get _isCustom => _planId == _custom;

  /// Per-guest price before any head-count discount.
  double get _basePerHead {
    final menu = _menu;
    if (menu == null) return 0;
    var head = 0.0;
    if (_isCustom) {
      for (final d in menu.dishes) {
        if (_dishes.contains(d.id)) head += d.pricePerHead;
      }
    } else {
      head = _plan?.pricePerHead ?? 0;
    }
    // Extras alone are not a meal.
    if (head == 0) return 0;
    for (final a in menu.addOns) {
      if (_addOns.contains(a.id)) head += a.pricePerHead;
    }
    return head;
  }

  /// The head-count discount this many guests has earned, from the shop's config.
  double get _percentOff => _menu?.percentOffFor(_guests) ?? 0;

  double _discounted(double price) => price * (1 - _percentOff / 100);

  /// Per-guest price the customer actually pays.
  double get _perHead => _discounted(_basePerHead);

  double get _total => _mode == _Mode.pack ? _packTotal : _perHead * _guests;

  int get _noticeHours => _mode == _Mode.pack
      ? (_menu?.packNoticeHours ?? 6)
      : (_menu?.functionNoticeHours ?? 72);

  DateTime? get _neededAt {
    if (_date == null || _time == null) return null;
    return DateTime(
        _date!.year, _date!.month, _date!.day, _time!.hour, _time!.minute);
  }

  String _noticeLabel() {
    final h = _noticeHours;
    if (h >= 48 && h % 24 == 0) {
      final d = h ~/ 24;
      return _t('Order at least $d days before',
          'குறைந்தது $d நாட்களுக்கு முன் ஆர்டர் செய்யவும்');
    }
    return _t('Order at least $h hours before',
        'குறைந்தது $h மணி நேரத்திற்கு முன் ஆர்டர் செய்யவும்');
  }

  // --------------------------------------------------------------------------
  // Actions
  // --------------------------------------------------------------------------

  void _changePack(FoodPack pack, int delta) {
    HapticFeedback.selectionClick();
    setState(() {
      final next = ((_packQty[pack.id] ?? 0) + delta).clamp(0, 99);
      if (next == 0) {
        _packQty.remove(pack.id);
      } else {
        _packQty[pack.id] = next;
      }
    });
  }

  void _setGuests(int value) {
    final min = _menu?.minFunctionGuests ?? 50;
    setState(() => _guests = value.clamp(min, 5000));
  }

  Future<void> _typeGuests() async {
    final min = _menu?.minFunctionGuests ?? 50;
    final ctrl = TextEditingController(text: _guests.toString());
    final value = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(_t('How many guests?', 'எத்தனை விருந்தினர்கள்?')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(4),
          ],
          decoration: InputDecoration(
            helperText: _t('Minimum $min', 'குறைந்தபட்சம் $min'),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(_t('Cancel', 'ரத்து')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _C.green),
            onPressed: () => Navigator.pop(ctx, int.tryParse(ctrl.text)),
            child: Text(_t('Done', 'சரி')),
          ),
        ],
      ),
    );
    if (value != null) _setGuests(value);
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final first = now.add(Duration(hours: _noticeHours));
    final firstDay = DateTime(first.year, first.month, first.day);
    final last = now.add(Duration(days: _menu?.maxDaysAhead ?? 60));
    final initial =
        (_date != null && !_date!.isBefore(firstDay)) ? _date! : firstDay;

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDay,
      lastDate: last.isBefore(firstDay) ? firstDay : last,
      builder: _pickerTheme,
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _time ?? const TimeOfDay(hour: 12, minute: 30),
      builder: _pickerTheme,
    );
    if (picked != null) setState(() => _time = picked);
  }

  Widget _pickerTheme(BuildContext context, Widget? child) {
    return Theme(
      data: Theme.of(context).copyWith(
        colorScheme: Theme.of(context).colorScheme.copyWith(
              primary: _C.green,
              onPrimary: Colors.white,
            ),
      ),
      child: child!,
    );
  }

  /// The one thing still missing before the order can be reviewed, or null.
  String? _problem() {
    if (_mode == _Mode.pack && _packTotal <= 0) {
      return _t('Add at least one pack', 'குறைந்தது ஒரு பேக் சேர்க்கவும்');
    }
    if (_mode == _Mode.function && _isCustom && _dishes.isEmpty) {
      return _t(
          'Choose at least one dish', 'குறைந்தது ஒரு உணவைத் தேர்வு செய்யவும்');
    }
    if (_mode == _Mode.function && !_isCustom && _plan == null) {
      return _t('Choose a menu', 'ஒரு மெனுவைத் தேர்வு செய்யவும்');
    }
    final at = _neededAt;
    if (at == null) {
      return _t('Choose the date and time', 'தேதி, நேரம் தேர்வு செய்யவும்');
    }
    if (at.isBefore(DateTime.now().add(Duration(hours: _noticeHours)))) {
      return _noticeLabel();
    }
    if (_delivery && _addressCtrl.text.trim().length < 8) {
      return _t('Enter the delivery address', 'டெலிவரி முகவரியை உள்ளிடவும்');
    }
    return null;
  }

  void _review() {
    FocusScope.of(context).unfocus();
    final problem = _problem();
    if (problem != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(problem),
          behavior: SnackBarBehavior.floating,
          backgroundColor: _C.ink,
        ));
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ReviewSheet(
        ta: _ta,
        rows: _summaryRows(),
        total: _rs(_total),
        onConfirm: _submit,
      ),
    );
  }

  List<List<String>> _summaryRows() {
    final menu = _menu!;
    final rows = <List<String>>[];
    if (_mode == _Mode.pack) {
      for (final p in menu.packs) {
        final q = _packQty[p.id] ?? 0;
        if (q == 0) continue;
        rows.add([
          '${_name(p.name, p.nameTamil)}  ×$q',
          _rs(p.price * q),
          _t('${p.serves * q} people', '${p.serves * q} பேர்'),
        ]);
      }
    } else {
      if (_isCustom) {
        for (final d in menu.dishes) {
          if (!_dishes.contains(d.id)) continue;
          rows.add([
            _name(d.name, d.nameTamil),
            _rs(d.pricePerHead * _guests),
            '${_rs(d.pricePerHead)} × $_guests',
          ]);
        }
      } else {
        final plan = _plan!;
        rows.add([
          _name(plan.name, plan.nameTamil),
          _rs(plan.pricePerHead * _guests),
          '${_rs(plan.pricePerHead)} × $_guests',
        ]);
      }
      for (final a in menu.addOns) {
        if (!_addOns.contains(a.id)) continue;
        rows.add([
          _name(a.name, a.nameTamil),
          _rs(a.pricePerHead * _guests),
          '${_rs(a.pricePerHead)} × $_guests',
        ]);
      }
      if (_percentOff > 0) {
        rows.add([
          _t('Head-count discount', 'எண்ணிக்கை தள்ளுபடி'),
          '− ${_rs(_basePerHead * _guests - _total)}',
          _t('${_fmtPct(_percentOff)}% off for $_guests guests',
              '$_guests பேருக்கு ${_fmtPct(_percentOff)}% தள்ளுபடி'),
        ]);
      }
    }
    final at = _neededAt!;
    rows.add([
      _t('Needed on', 'தேவைப்படும் நாள்'),
      DateFormat('EEE, d MMM · h:mm a').format(at),
      '',
    ]);
    rows.add([
      _delivery
          ? _t('Delivery to', 'டெலிவரி முகவரி')
          : _t('Pickup', 'நேரில் பெறுதல்'),
      _delivery ? _addressCtrl.text.trim() : widget.shopName,
      '',
    ]);
    return rows;
  }

  Future<FoodOrderResult> _submit() async {
    final request = FoodOrderRequest(
      shopId: widget.shopId,
      mode: _mode == _Mode.pack ? 'PACK' : 'FUNCTION',
      packLines: _mode == _Mode.pack ? Map.of(_packQty) : const {},
      planId: _mode == _Mode.function && !_isCustom ? _planId : null,
      dishIds:
          _mode == _Mode.function && _isCustom ? _dishes.toList() : const [],
      guests: _mode == _Mode.function ? _guests : null,
      addOnIds: _mode == _Mode.function ? _addOns.toList() : const [],
      eventType: _mode == _Mode.function ? _eventType : null,
      neededAt: _neededAt!,
      deliveryType: _delivery ? 'HOME_DELIVERY' : 'SELF_PICKUP',
      address: _delivery ? _addressCtrl.text.trim() : null,
      notes: _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
      estimatedTotal: _total,
    );
    final result = await _service.placeOrder(request);
    if (!mounted) return result;
    if (result.success) {
      Navigator.of(context).pop(); // the review sheet
      await _showSuccess(result);
      if (mounted) Navigator.of(context).pop(); // back to the shop
    }
    return result;
  }

  Future<void> _showSuccess(FoodOrderResult result) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.4, end: 1),
                duration: const Duration(milliseconds: 450),
                curve: Curves.easeOutBack,
                builder: (_, v, child) =>
                    Transform.scale(scale: v, child: child),
                child: Container(
                  width: 76,
                  height: 76,
                  decoration: const BoxDecoration(
                      color: _C.greenSoft, shape: BoxShape.circle),
                  child: const Icon(Icons.check_rounded,
                      color: _C.green, size: 44),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                _t('Order request sent', 'ஆர்டர் கோரிக்கை அனுப்பப்பட்டது'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 19, fontWeight: FontWeight.w800, color: _C.ink),
              ),
              const SizedBox(height: 8),
              Text(
                // No reference means the order never reached a shop (the
                // developer preview); say what happened instead.
                result.reference == null
                    ? result.message
                    : _t('${widget.shopName} will call you to confirm.',
                        '${widget.shopName} உங்களை அழைத்து உறுதி செய்வார்கள்.'),
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 14, height: 1.4, color: _C.muted),
              ),
              if (result.reference != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: _C.bg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text('# ${result.reference}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, color: _C.ink)),
                ),
              ],
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: _C.green,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(_t('Done', 'சரி'),
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _name(String en, String? ta) =>
      _ta && ta != null && ta.isNotEmpty ? ta : en;

  // --------------------------------------------------------------------------
  // Build
  // --------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    _ta = context.watch<LanguageProvider>().currentLanguage == 'ta';

    return Scaffold(
      backgroundColor: _C.bg,
      body: FutureBuilder<FoodMenu>(
        future: _menuFuture,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(
                child: CircularProgressIndicator(color: _C.green));
          }
          if (snap.hasError || _menu == null) return _buildError();
          return _buildContent(_menu!);
        },
      ),
      bottomNavigationBar: _menu == null ? null : _buildBottomBar(),
    );
  }

  Widget _buildError() {
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.restaurant_menu, size: 56, color: _C.muted),
              const SizedBox(height: 16),
              Text(
                _t('Could not load the menu', 'மெனுவை ஏற்ற முடியவில்லை'),
                style: const TextStyle(
                    fontSize: 17, fontWeight: FontWeight.w700, color: _C.ink),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: Text(_t('Back', 'பின்செல்')),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: _C.green),
                    onPressed: () => setState(() => _menuFuture = _load()),
                    child: Text(_t('Try again', 'மீண்டும் முயற்சி')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContent(FoodMenu menu) {
    final hasBoth = menu.packs.isNotEmpty && menu.plans.isNotEmpty;
    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: CustomScrollView(
        slivers: [
          _buildHeader(),
          if (hasBoth) SliverToBoxAdapter(child: _buildModeSwitch()),
          if (_mode == _Mode.pack) ..._buildPackSlivers(menu),
          if (_mode == _Mode.function) ..._buildFunctionSlivers(menu),
          SliverToBoxAdapter(child: _buildWhen()),
          SliverToBoxAdapter(child: _buildWhere()),
          SliverToBoxAdapter(child: _buildNotes()),
          const SliverToBoxAdapter(child: SizedBox(height: 28)),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return SliverAppBar(
      pinned: true,
      expandedHeight: 236,
      backgroundColor: _C.deep,
      foregroundColor: Colors.white,
      elevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      title: Text(
        widget.shopName,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        overflow: TextOverflow.ellipsis,
      ),
      flexibleSpace: FlexibleSpaceBar(
        collapseMode: CollapseMode.parallax,
        background: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [_C.deep, Color(0xFF1B6B3A), Color(0xFF2E9B57)],
            ),
          ),
          child: Stack(
            children: [
              // Soft banana-leaf shapes, purely decorative.
              Positioned(
                right: -36,
                top: 20,
                child: _leaf(170, 0.07),
              ),
              Positioned(
                right: 46,
                bottom: -60,
                child: _leaf(130, 0.06),
              ),
              const Positioned(
                right: 22,
                bottom: 22,
                child: Text('🍛', style: TextStyle(fontSize: 56)),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 62, 96, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const _VegMark(size: 13),
                            const SizedBox(width: 6),
                            Text(
                              _t('PURE VEG', 'சுத்த சைவம்'),
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                                color: _C.deep,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        _t('Bulk & function orders', 'மொத்த & விசேஷ ஆர்டர்கள்'),
                        maxLines: 2,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          height: 1.15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _t('Freshly cooked for your family and guests',
                            'உங்கள் குடும்பம், விருந்தினர்களுக்கு புதிதாக சமைத்தது'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.86),
                          fontSize: 13.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _leaf(double size, double opacity) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: opacity),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(size),
          bottomRight: Radius.circular(size),
        ),
      ),
    );
  }

  Widget _buildModeSwitch() {
    Widget option(_Mode mode, String emoji, String title, String sub) {
      final on = _mode == mode;
      return Expanded(
        child: GestureDetector(
          onTap: () {
            if (_mode == mode) return;
            HapticFeedback.selectionClick();
            setState(() {
              _mode = mode;
              // The earliest allowed date differs per mode, so a date picked
              // in the other mode may no longer be valid.
              _date = null;
            });
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              color: on ? _C.green : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Text(emoji, style: const TextStyle(fontSize: 24)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: on ? Colors.white : _C.ink,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: on
                              ? Colors.white.withValues(alpha: 0.88)
                              : _C.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final min = _menu?.minFunctionGuests ?? 50;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: _C.line),
        ),
        child: Row(
          children: [
            option(_Mode.pack, '🍱', _t('Food pack', 'உணவு பேக்'),
                _t('For 10 people or more', '10 பேர் முதல்')),
            const SizedBox(width: 4),
            option(_Mode.function, '🎉', _t('Function', 'விசேஷம்'),
                _t('$min guests or more', '$min பேர் முதல்')),
          ],
        ),
      ),
    );
  }

  /// A section heading. [step] numbers it, so the screen reads as one path:
  /// choose the food, say how many people, say when and where, place the order.
  Widget _sectionTitle(String title, {String? sub, int? step}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (step != null) ...[
            Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration:
                  const BoxDecoration(color: _C.green, shape: BoxShape.circle),
              child: Text(
                '$step',
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: Colors.white),
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: _C.ink)),
                if (sub != null) ...[
                  const SizedBox(height: 3),
                  Text(sub,
                      style: const TextStyle(fontSize: 13, color: _C.muted)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _card({required Widget child, EdgeInsets? padding}) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: padding ?? const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _C.line),
      ),
      child: child,
    );
  }

  // ------------------------------ Pack mode --------------------------------

  List<Widget> _buildPackSlivers(FoodMenu menu) {
    final present = menu.packs.map((p) => p.category).toSet();
    final cats = _categories
        .where((c) => c[0] == 'all' || present.contains(c[0]))
        .toList();
    final packs = _category == 'all'
        ? menu.packs
        : menu.packs.where((p) => p.category == _category).toList();

    return [
      SliverToBoxAdapter(
        child: _sectionTitle(
          _t('Choose your dishes', 'உணவுகளைத் தேர்வு செய்யுங்கள்'),
          step: 1,
          sub: _t(
              'Add more than one dish to mix. Add a pack twice for 20 people.',
              'பல உணவுகளை கலந்து தேர்வு செய்யலாம். 20 பேருக்கு இரண்டு பேக் சேர்க்கவும்.'),
        ),
      ),
      if (cats.length > 2)
        SliverToBoxAdapter(
          child: SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: cats.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final c = cats[i];
                final on = _category == c[0];
                return GestureDetector(
                  onTap: () => setState(() => _category = c[0]),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: on ? _C.ink : Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: on ? _C.ink : _C.line),
                    ),
                    child: Text(
                      _t(c[1], c[2]),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: on ? Colors.white : _C.ink,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      const SliverToBoxAdapter(child: SizedBox(height: 12)),
      SliverList(
        delegate: SliverChildBuilderDelegate(
          (_, i) => _buildPackCard(packs[i]),
          childCount: packs.length,
        ),
      ),
    ];
  }

  Widget _buildPackCard(FoodPack pack) {
    final qty = _packQty[pack.id] ?? 0;
    final on = qty > 0;
    final secondary = _ta ? pack.name : pack.nameTamil;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: on ? _C.green : _C.line, width: on ? 1.6 : 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Thumb(
            emoji: pack.emoji,
            imageUrl: pack.imageUrl,
            seed: pack.id,
            size: 84,
            radius: 16,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const _VegMark(size: 14),
                    if (pack.isMix) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: _C.amberSoft,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          _t('MIX', 'மிக்ஸ்'),
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                            color: Color(0xFF9A6200),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  _name(pack.name, pack.nameTamil),
                  style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: _C.ink),
                ),
                if (secondary != null && secondary.isNotEmpty)
                  Text(secondary,
                      style: const TextStyle(fontSize: 12.5, color: _C.muted)),
                const SizedBox(height: 4),
                Text(
                  pack.items.isNotEmpty
                      ? pack.items.join(' · ')
                      : (pack.description ?? ''),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 12.5, height: 1.3, color: _C.muted),
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _rs(pack.price),
                            style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: _C.ink),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _t('Serves ${pack.serves} · ${_rs(pack.pricePerPerson)} each',
                                '${pack.serves} பேருக்கு · ஒருவருக்கு ${_rs(pack.pricePerPerson)}'),
                            style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: _C.green),
                          ),
                        ],
                      ),
                    ),
                    _buildStepper(pack, qty),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepper(FoodPack pack, int qty) {
    if (qty == 0) {
      return OutlinedButton(
        onPressed: () => _changePack(pack, 1),
        style: OutlinedButton.styleFrom(
          foregroundColor: _C.green,
          side: const BorderSide(color: _C.green, width: 1.4),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 9),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: Text(
          _t('ADD', 'சேர்'),
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
        ),
      );
    }

    Widget btn(IconData icon, int delta) => InkWell(
          onTap: () => _changePack(pack, delta),
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(icon, size: 18, color: Colors.white),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Container(
          decoration: BoxDecoration(
            color: _C.green,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              btn(Icons.remove_rounded, -1),
              SizedBox(
                width: 24,
                child: Text(
                  '$qty',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w800),
                ),
              ),
              btn(Icons.add_rounded, 1),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _t('${pack.serves * qty} people', '${pack.serves * qty} பேர்'),
          style: const TextStyle(
              fontSize: 11.5, fontWeight: FontWeight.w700, color: _C.muted),
        ),
      ],
    );
  }

  // ---------------------------- Function mode ------------------------------

  List<Widget> _buildFunctionSlivers(FoodMenu menu) {
    return [
      SliverToBoxAdapter(
        child: _sectionTitle(
          _t('Choose the menu', 'மெனுவைத் தேர்வு செய்யுங்கள்'),
          sub: _t('Price is for each guest', 'விலை ஒரு நபருக்கு'),
          step: 1,
        ),
      ),
      SliverList(
        delegate: SliverChildBuilderDelegate(
          (_, i) => _buildPlanCard(menu.plans[i]),
          childCount: menu.plans.length,
        ),
      ),
      if (menu.dishes.isNotEmpty)
        SliverToBoxAdapter(child: _buildCustomCard(menu)),
      if (menu.addOns.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: _sectionTitle(
            _t('Add extras', 'கூடுதலாக சேர்க்க'),
            sub: _t('Mix in anything you like', 'விரும்பியதை சேர்க்கலாம்'),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: menu.addOns.map(_buildAddOn).toList(),
            ),
          ),
        ),
      ],
      SliverToBoxAdapter(
        child: _sectionTitle(
          _t('How many people?', 'எத்தனை பேர்?'),
          sub: _t('The price changes with the head count',
              'எண்ணிக்கைக்கு ஏற்ப விலை மாறும்'),
          step: 2,
        ),
      ),
      SliverToBoxAdapter(child: _buildGuests(menu)),
      SliverToBoxAdapter(
          child: _sectionTitle(_t('What is the function?', 'என்ன விசேஷம்?'),
              step: 3)),
      SliverToBoxAdapter(
        child: SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _eventTypes.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final e = _eventTypes[i];
              final on = _eventType == e[0];
              return GestureDetector(
                onTap: () => setState(() => _eventType = e[0]),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: on ? _C.greenSoft : Colors.white,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                        color: on ? _C.green : _C.line, width: on ? 1.5 : 1),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(e[2], style: const TextStyle(fontSize: 16)),
                      const SizedBox(width: 6),
                      Text(
                        _t(e[0], e[1]),
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: on ? _C.deep : _C.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ];
  }

  Widget _buildGuests(FoodMenu menu) {
    final min = menu.minFunctionGuests;
    final quick = <int>{min, 100, 150, 200, 300, 500}
        .where((n) => n >= min)
        .toList()
      ..sort();

    Widget round(IconData icon, VoidCallback? onTap) => Material(
          color: onTap == null ? _C.bg : _C.greenSoft,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Icon(icon,
                  size: 22, color: onTap == null ? _C.muted : _C.green),
            ),
          ),
        );

    return _card(
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              round(Icons.remove_rounded,
                  _guests > min ? () => _setGuests(_guests - 10) : null),
              GestureDetector(
                onTap: _typeGuests,
                behavior: HitTestBehavior.opaque,
                child: Column(
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 160),
                          child: Text(
                            '$_guests',
                            key: ValueKey(_guests),
                            style: const TextStyle(
                              fontSize: 40,
                              height: 1,
                              fontWeight: FontWeight.w800,
                              color: _C.ink,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Padding(
                          padding: EdgeInsets.only(bottom: 5),
                          child: Icon(Icons.edit_outlined,
                              size: 16, color: _C.muted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(_t('guests', 'விருந்தினர்கள்'),
                        style: const TextStyle(fontSize: 13, color: _C.muted)),
                  ],
                ),
              ),
              round(Icons.add_rounded, () => _setGuests(_guests + 10)),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 34,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: quick.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final n = quick[i];
                final on = _guests == n;
                return GestureDetector(
                  onTap: () => _setGuests(n),
                  child: Container(
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: on ? _C.green : _C.bg,
                      borderRadius: BorderRadius.circular(17),
                    ),
                    child: Text(
                      '$n',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: on ? Colors.white : _C.ink,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (menu.priceTiers.isNotEmpty) ...[
            const SizedBox(height: 14),
            _buildTiers(menu),
          ],
        ],
      ),
    );
  }

  /// More guests, lower price per guest. Shows every step and the one in force.
  Widget _buildTiers(FoodMenu menu) {
    final tiers = [...menu.priceTiers]
      ..sort((a, b) => a.minGuests.compareTo(b.minGuests));
    final next = menu.nextTierAfter(_guests);
    final activeMin = tiers
        .where((t) => _guests >= t.minGuests)
        .fold<int>(-1, (m, t) => t.minGuests > m ? t.minGuests : m);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _C.amberSoft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.local_offer_rounded,
                  size: 16, color: Color(0xFF9A6200)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _percentOff > 0
                      ? _t(
                          'You get ${_fmtPct(_percentOff)}% off for $_guests guests',
                          '$_guests பேருக்கு ${_fmtPct(_percentOff)}% தள்ளுபடி கிடைக்கிறது')
                      : _t('More guests, lower price per guest',
                          'அதிக பேர், ஒருவருக்கு குறைந்த விலை'),
                  style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF7A4E00)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (var i = 0; i < tiers.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: GestureDetector(
                    onTap: () => _setGuests(tiers[i].minGuests),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      decoration: BoxDecoration(
                        color: tiers[i].minGuests == activeMin
                            ? _C.amber
                            : Colors.white,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        children: [
                          Text(
                            '${tiers[i].minGuests}+',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: tiers[i].minGuests == activeMin
                                  ? Colors.white
                                  : _C.ink,
                            ),
                          ),
                          Text(
                            _t('${_fmtPct(tiers[i].percentOff)}% off',
                                '${_fmtPct(tiers[i].percentOff)}% குறைவு'),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: tiers[i].minGuests == activeMin
                                  ? Colors.white
                                  : _C.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (next != null) ...[
            const SizedBox(height: 8),
            Text(
              _t('Add ${next.minGuests - _guests} more guests to get ${_fmtPct(next.percentOff)}% off',
                  'இன்னும் ${next.minGuests - _guests} பேர் சேர்த்தால் ${_fmtPct(next.percentOff)}% தள்ளுபடி'),
              style: const TextStyle(fontSize: 12, color: Color(0xFF7A4E00)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPlanCard(MealPlan plan) {
    final on = _planId == plan.id;
    final secondary = _ta ? plan.name : plan.nameTamil;

    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _planId = plan.id);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: on ? const Color(0xFFF6FBF7) : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border:
              Border.all(color: on ? _C.green : _C.line, width: on ? 1.8 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 46,
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _C.greenSoft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(plan.emoji, style: const TextStyle(fontSize: 24)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (plan.popular)
                        Container(
                          margin: const EdgeInsets.only(bottom: 4),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: _C.amber,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            _t('MOST ORDERED', 'அதிகம் ஆர்டர்'),
                            style: const TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      Text(
                        _name(plan.name, plan.nameTamil),
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: _C.ink),
                      ),
                      if (secondary != null && secondary.isNotEmpty)
                        Text(secondary,
                            style: const TextStyle(
                                fontSize: 12.5, color: _C.muted)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (_percentOff > 0)
                      Text(
                        _rs(plan.pricePerHead),
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: _C.muted,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                    Text(
                      _rs(_discounted(plan.pricePerHead)),
                      style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: _C.ink),
                    ),
                    Text(_t('per guest', 'ஒருவருக்கு'),
                        style:
                            const TextStyle(fontSize: 11.5, color: _C.muted)),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: plan.items
                  .map((item) => Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: on ? Colors.white : _C.bg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: on ? _C.line : Colors.transparent),
                        ),
                        child: Text(item,
                            style:
                                const TextStyle(fontSize: 12, color: _C.ink)),
                      ))
                  .toList(),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  on
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  size: 20,
                  color: on ? _C.green : _C.muted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    on
                        ? _t(
                            '${_rs(_discounted(plan.pricePerHead) * _guests)} for $_guests guests',
                            '$_guests பேருக்கு ${_rs(_discounted(plan.pricePerHead) * _guests)}')
                        : (plan.tagline ?? ''),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                      color: on ? _C.green : _C.muted,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// "Make your own menu": pick dishes one by one, each priced per guest.
  Widget _buildCustomCard(FoodMenu menu) {
    final on = _isCustom;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      decoration: BoxDecoration(
        color: on ? const Color(0xFFF6FBF7) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: on ? _C.green : _C.line, width: on ? 1.8 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _planId = _custom);
            },
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _C.amberSoft,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Text('🧺', style: TextStyle(fontSize: 24)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _t('Make your own menu', 'உங்கள் சொந்த மெனு'),
                          style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: _C.ink),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          on && _dishes.isNotEmpty
                              ? _t(
                                  '${_dishes.length} dishes · ${_rs(_perHead)} per guest',
                                  '${_dishes.length} உணவுகள் · ஒருவருக்கு ${_rs(_perHead)}')
                              : _t('Pick only the dishes you want',
                                  'வேண்டிய உணவுகளை மட்டும் தேர்வு செய்யுங்கள்'),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                            color: on ? _C.green : _C.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    on
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_off_rounded,
                    size: 22,
                    color: on ? _C.green : _C.muted,
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: !on
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: LayoutBuilder(
                      builder: (_, box) {
                        final w = (box.maxWidth - 16) / 3;
                        return Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: menu.dishes
                              .map((d) => _buildDishTile(d, w))
                              .toList(),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildDishTile(FoodAddOn dish, double width) {
    final on = _dishes.contains(dish.id);
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => on ? _dishes.remove(dish.id) : _dishes.add(dish.id));
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: width,
        padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border:
              Border.all(color: on ? _C.green : _C.line, width: on ? 1.6 : 1),
        ),
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                _Thumb(
                  emoji: dish.emoji,
                  imageUrl: dish.imageUrl,
                  seed: dish.id,
                  size: width - 28 > 72 ? 72 : width - 28,
                  radius: 14,
                ),
                Positioned(
                  right: -6,
                  top: -6,
                  child: AnimatedScale(
                    scale: on ? 1 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: Container(
                      decoration: const BoxDecoration(
                          color: Colors.white, shape: BoxShape.circle),
                      child: const Icon(Icons.check_circle_rounded,
                          size: 22, color: _C.green),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              _name(dish.name, dish.nameTamil),
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  color: _C.ink),
            ),
            const SizedBox(height: 2),
            Text(
              '+${_rs(dish.pricePerHead)}',
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: on ? _C.green : _C.muted),
            ),
          ],
        ),
      ),
    );
  }

  // --------------------------- Live combo strip ----------------------------

  /// Everything the current choice includes, in the order it is served. Feeds
  /// the strip above the total, so it changes the moment a choice changes.
  List<_ComboItem> _comboItems() {
    final menu = _menu;
    if (menu == null) return const [];
    final out = <_ComboItem>[];

    if (_mode == _Mode.pack) {
      for (final p in menu.packs) {
        final q = _packQty[p.id] ?? 0;
        if (q == 0) continue;
        out.add(_ComboItem(_name(p.name, p.nameTamil), p.emoji, p.imageUrl,
            p.id, q > 1 ? '×$q' : null));
      }
      return out;
    }

    if (_isCustom) {
      for (final d in menu.dishes) {
        if (_dishes.contains(d.id)) {
          out.add(_ComboItem(
              _name(d.name, d.nameTamil), d.emoji, d.imageUrl, d.id, null));
        }
      }
    } else {
      for (final item in _plan?.items ?? const <String>[]) {
        // A plan lists its dishes by name; borrow the picture from the
        // matching single dish when the shop has one.
        final key = item.toLowerCase();
        FoodAddOn? match;
        for (final d in menu.dishes) {
          final n = d.name.toLowerCase();
          if (key.contains(n) || n.contains(key)) {
            match = d;
            break;
          }
        }
        out.add(_ComboItem(
            item, match?.emoji ?? '🍽️', match?.imageUrl, item, null));
      }
    }
    if (out.isEmpty) return out;
    for (final a in menu.addOns) {
      if (_addOns.contains(a.id)) {
        out.add(_ComboItem(
            _name(a.name, a.nameTamil), a.emoji, a.imageUrl, a.id, null));
      }
    }
    return out;
  }

  Widget _buildComboStrip(List<_ComboItem> items) {
    return InkWell(
      onTap: () => _showIncluded(items),
      child: Container(
        height: 52,
        padding: const EdgeInsets.only(left: 20, right: 10),
        decoration: const BoxDecoration(
          color: Color(0xFFF6FBF7),
          border: Border(bottom: BorderSide(color: _C.line)),
        ),
        child: Row(
          children: [
            Text(
              _t('Includes', 'அடங்கியவை'),
              style: const TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w800, color: _C.deep),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final it = items[i];
                  return TweenAnimationBuilder<double>(
                    key: ValueKey(it.key),
                    tween: Tween(begin: 0.6, end: 1),
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutBack,
                    builder: (_, v, child) =>
                        Transform.scale(scale: v, child: child),
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(3, 3, 10, 3),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: _C.line),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _Thumb(
                              emoji: it.emoji,
                              imageUrl: it.imageUrl,
                              seed: it.key,
                              size: 28,
                              radius: 14,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              it.badge == null
                                  ? it.name
                                  : '${it.name} ${it.badge}',
                              style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: _C.ink),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const Icon(Icons.keyboard_arrow_up_rounded, color: _C.muted),
          ],
        ),
      ),
    );
  }

  void _showIncluded(List<_ComboItem> items) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 10),
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: _C.line,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 16, 22, 4),
                child: Text(
                  _t("What's included", 'இதில் அடங்கியவை'),
                  style: const TextStyle(
                      fontSize: 19, fontWeight: FontWeight.w800, color: _C.ink),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Text(
                  _t('${items.length} items · all veg',
                      '${items.length} உணவுகள் · அனைத்தும் சைவம்'),
                  style: const TextStyle(fontSize: 13, color: _C.muted),
                ),
              ),
              Flexible(
                child: GridView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 8,
                    childAspectRatio: 0.68,
                  ),
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final it = items[i];
                    return Column(
                      children: [
                        _Thumb(
                          emoji: it.emoji,
                          imageUrl: it.imageUrl,
                          seed: it.key,
                          size: 64,
                          radius: 18,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          it.badge == null ? it.name : '${it.name} ${it.badge}',
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12,
                              height: 1.2,
                              fontWeight: FontWeight.w600,
                              color: _C.ink),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAddOn(FoodAddOn addOn) {
    final on = _addOns.contains(addOn.id);
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => on ? _addOns.remove(addOn.id) : _addOns.add(addOn.id));
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: on ? _C.greenSoft : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border:
              Border.all(color: on ? _C.green : _C.line, width: on ? 1.5 : 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(addOn.emoji, style: const TextStyle(fontSize: 18)),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _name(addOn.name, addOn.nameTamil),
                  style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: _C.ink),
                ),
                Text(
                  _t('+${_rs(addOn.pricePerHead)} per guest',
                      'ஒருவருக்கு +${_rs(addOn.pricePerHead)}'),
                  style: const TextStyle(fontSize: 11.5, color: _C.muted),
                ),
              ],
            ),
            const SizedBox(width: 10),
            Icon(
              on
                  ? Icons.check_circle_rounded
                  : Icons.add_circle_outline_rounded,
              size: 20,
              color: on ? _C.green : _C.muted,
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------- Shared ----------------------------------

  Widget _buildWhen() {
    Widget tile(
        IconData icon, String label, String? value, VoidCallback onTap) {
      return Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              color: value == null ? _C.bg : _C.greenSoft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                  color: value == null ? Colors.transparent : _C.green),
            ),
            child: Row(
              children: [
                Icon(icon, size: 20, color: _C.green),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label,
                          style:
                              const TextStyle(fontSize: 11.5, color: _C.muted)),
                      const SizedBox(height: 2),
                      Text(
                        value ?? _t('Select', 'தேர்வு செய்க'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: _C.ink),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(_t('When do you need it?', 'எப்போது தேவை?'),
            step: _mode == _Mode.pack ? 2 : 4),
        _card(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  tile(
                    Icons.calendar_month_rounded,
                    _t('Date', 'தேதி'),
                    _date == null
                        ? null
                        : DateFormat('EEE, d MMM').format(_date!),
                    _pickDate,
                  ),
                  const SizedBox(width: 10),
                  tile(
                    Icons.schedule_rounded,
                    _t('Time', 'நேரம்'),
                    _time?.format(context),
                    _pickTime,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(Icons.info_outline_rounded,
                      size: 15, color: _C.muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(_noticeLabel(),
                        style:
                            const TextStyle(fontSize: 12.5, color: _C.muted)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildWhere() {
    Widget option(bool delivery, IconData icon, String label) {
      final on = _delivery == delivery;
      return Expanded(
        child: GestureDetector(
          onTap: () => setState(() => _delivery = delivery),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: on ? _C.greenSoft : _C.bg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: on ? _C.green : Colors.transparent),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 20, color: on ? _C.green : _C.muted),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: on ? _C.deep : _C.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(_t('How will you get it?', 'எப்படி பெறுவீர்கள்?'),
            step: _mode == _Mode.pack ? 3 : 5),
        _card(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Row(
                children: [
                  option(true, Icons.delivery_dining_rounded,
                      _t('Delivery', 'டெலிவரி')),
                  const SizedBox(width: 10),
                  option(false, Icons.storefront_rounded,
                      _t('Pickup', 'நேரில் பெறுதல்')),
                ],
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 200),
                alignment: Alignment.topCenter,
                child: !_delivery
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: TextField(
                          controller: _addressCtrl,
                          minLines: 2,
                          maxLines: 3,
                          maxLength: 250,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: _input(
                            _t('Address or hall name, with landmark',
                                'முகவரி அல்லது மண்டபம் பெயர், அடையாளத்துடன்'),
                            Icons.location_on_outlined,
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildNotes() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(_t(
            'Anything to tell the shop?', 'கடைக்கு ஏதேனும் சொல்ல வேண்டுமா?')),
        _card(
          padding: const EdgeInsets.all(12),
          child: TextField(
            controller: _notesCtrl,
            minLines: 2,
            maxLines: 4,
            maxLength: 300,
            textCapitalization: TextCapitalization.sentences,
            decoration: _input(
              _t('Less spicy, no onion, need plates…',
                  'காரம் குறைவு, வெங்காயம் வேண்டாம், தட்டுகள் தேவை…'),
              Icons.edit_note_rounded,
            ),
          ),
        ),
      ],
    );
  }

  InputDecoration _input(String hint, IconData icon) {
    OutlineInputBorder border(Color c) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c),
        );
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 13.5, color: _C.muted),
      prefixIcon: Icon(icon, color: _C.muted, size: 20),
      filled: true,
      fillColor: _C.bg,
      counterText: '',
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: border(Colors.transparent),
      enabledBorder: border(Colors.transparent),
      focusedBorder: border(_C.green),
    );
  }

  Widget _buildBottomBar() {
    final total = _total;
    final ready = total > 0;
    final combo = _comboItems();
    final String line;
    if (_mode == _Mode.pack) {
      line = ready
          ? _t(
              '$_packPeople people · $_packDishes ${_packDishes == 1 ? 'dish' : 'dishes'}',
              '$_packPeople பேர் · $_packDishes உணவு')
          : _t('No packs added yet', 'இன்னும் பேக் சேர்க்கவில்லை');
    } else {
      line = ready
          ? _t('$_guests guests · ${_rs(_perHead)} each',
              '$_guests பேர் · ஒருவருக்கு ${_rs(_perHead)}')
          : _t('$_guests guests · choose dishes',
              '$_guests பேர் · உணவு தேர்வு செய்க');
    }

    return Container(
      // Lifts the bar above the keyboard so the total stays visible while typing.
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              alignment: Alignment.bottomCenter,
              child: combo.isEmpty
                  ? const SizedBox(width: double.infinity)
                  : _buildComboStrip(combo),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(line,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12.5, color: _C.muted)),
                        const SizedBox(height: 2),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 160),
                          child: Text(
                            _rs(total),
                            key: ValueKey(total),
                            style: const TextStyle(
                                fontSize: 24,
                                height: 1.1,
                                fontWeight: FontWeight.w800,
                                color: _C.ink),
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton(
                    onPressed: _review,
                    style: FilledButton.styleFrom(
                      backgroundColor:
                          ready ? _C.green : const Color(0xFFB7C2BB),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 22, vertical: 15),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _t('Place order', 'ஆர்டர் செய்'),
                          style: const TextStyle(
                              fontSize: 15.5, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(width: 6),
                        const Icon(Icons.arrow_forward_rounded, size: 19),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One entry in the live "includes" strip.
class _ComboItem {
  final String name;
  final String emoji;
  final String? imageUrl;

  /// Stable identity, so an item animates in once and not on every rebuild.
  final String key;

  /// "×2" for a pack added twice.
  final String? badge;

  const _ComboItem(this.name, this.emoji, this.imageUrl, this.key, this.badge);
}

/// The square-with-a-dot mark every Indian food pack carries for veg.
class _VegMark extends StatelessWidget {
  final double size;
  const _VegMark({this.size = 14});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border.all(color: _C.green, width: 1.4),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Container(
        width: size * 0.46,
        height: size * 0.46,
        decoration:
            const BoxDecoration(color: _C.green, shape: BoxShape.circle),
      ),
    );
  }
}

/// A dish photo, or a soft tile with its emoji when the shop has no photo yet.
class _Thumb extends StatelessWidget {
  final String emoji;
  final String? imageUrl;

  /// Picks the tile colour, so the same dish always gets the same one.
  final String seed;
  final double size;
  final double radius;

  const _Thumb({
    required this.emoji,
    required this.imageUrl,
    required this.seed,
    required this.size,
    required this.radius,
  });

  static const _tints = [
    Color(0xFFFFF1D6),
    Color(0xFFE8F5EC),
    Color(0xFFFFE9E2),
    Color(0xFFEAF1FF),
  ];

  @override
  Widget build(BuildContext context) {
    final tint = _tints[seed.hashCode.abs() % _tints.length];
    final fallback = Container(
      color: tint,
      alignment: Alignment.center,
      child: Text(emoji, style: TextStyle(fontSize: size * 0.46)),
    );
    final url = imageUrl;

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: (url == null || url.isEmpty)
            ? fallback
            : CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                placeholder: (_, __) => fallback,
                errorWidget: (_, __, ___) => fallback,
              ),
      ),
    );
  }
}

/// The last look before sending: what, when, where and the total.
class _ReviewSheet extends StatefulWidget {
  final bool ta;

  /// Each row is [label, value, small note under the label].
  final List<List<String>> rows;
  final String total;
  final Future<FoodOrderResult> Function() onConfirm;

  const _ReviewSheet({
    required this.ta,
    required this.rows,
    required this.total,
    required this.onConfirm,
  });

  @override
  State<_ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<_ReviewSheet> {
  bool _sending = false;
  String? _error;

  String _t(String en, String ta) => widget.ta ? ta : en;

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final result = await widget.onConfirm();
    // On success the parent has already closed this sheet.
    if (!mounted || result.success) return;
    setState(() {
      _sending = false;
      _error = result.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.82),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: _C.line,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 16, 22, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _t('Check your order', 'உங்கள் ஆர்டரை சரிபார்க்கவும்'),
                      style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: _C.ink),
                    ),
                  ),
                  const _VegMark(size: 16),
                ],
              ),
            ),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(22, 8, 22, 8),
                itemCount: widget.rows.length,
                separatorBuilder: (_, __) =>
                    const Divider(height: 22, color: _C.line),
                itemBuilder: (_, i) {
                  final r = widget.rows[i];
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 5,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(r[0],
                                style: const TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                    color: _C.ink)),
                            if (r[2].isNotEmpty)
                              Text(r[2],
                                  style: const TextStyle(
                                      fontSize: 12, color: _C.muted)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 5,
                        child: Text(
                          r[1],
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: _C.ink),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            Container(
              margin: const EdgeInsets.fromLTRB(22, 6, 22, 0),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: _C.greenSoft,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(_t('Total', 'மொத்தம்'),
                        style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: _C.deep)),
                  ),
                  Text(widget.total,
                      style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: _C.deep)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 10, 22, 0),
              child: Text(
                _error ??
                    _t('The shop will call you to confirm the order and the final price.',
                        'ஆர்டர் மற்றும் இறுதி விலையை உறுதி செய்ய கடை உங்களை அழைக்கும்.'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: _error != null ? const Color(0xFFC62828) : _C.muted,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 14, 22, 14),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _sending ? null : _send,
                  style: FilledButton.styleFrom(
                    backgroundColor: _C.green,
                    disabledBackgroundColor: _C.green.withValues(alpha: 0.6),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                  child: _sending
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                              strokeWidth: 2.4, color: Colors.white),
                        )
                      : Text(
                          _t('Send order request', 'ஆர்டர் கோரிக்கை அனுப்பு'),
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w800),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
