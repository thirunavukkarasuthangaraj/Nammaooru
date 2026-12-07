import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/config/env_config.dart';
import '../../core/services/location_service.dart';

/// A TextFormField with location suggestions as the user types.
///
/// Suggestions come from two sources, queried in parallel:
///  * our own villages table (curated names with Tamil + district), and
///  * Places Autocomplete through the backend proxy, with the free OSM
///    geocoders as fallback (see [LocationService.autocompletePlaces]).
/// The villages table is empty on most installs, so without the second source
/// the dropdown never appeared and people typed whatever spelling they liked.
class LocationAutocompleteField extends StatefulWidget {
  final TextEditingController controller;
  final String? labelText;
  final String? hintText;
  final String? Function(String?)? validator;
  final Color accentColor;

  /// Extra trailing control (voice input, "use my location"). Hidden while a
  /// suggestion lookup is in flight so the spinner can take its place.
  final Widget? suffixIcon;
  final TextInputAction? textInputAction;

  const LocationAutocompleteField({
    super.key,
    required this.controller,
    this.labelText,
    this.hintText,
    this.validator,
    this.accentColor = const Color(0xFF4CAF50),
    this.suffixIcon,
    this.textInputAction,
  });

  @override
  State<LocationAutocompleteField> createState() => _LocationAutocompleteFieldState();
}

class _LocationAutocompleteFieldState extends State<LocationAutocompleteField> {
  List<_VillageSuggestion> _suggestions = [];
  bool _loading = false;
  bool _showDropdown = false;
  Timer? _debounce;
  final _layerLink = LayerLink();
  OverlayEntry? _overlayEntry;
  final _focusNode = FocusNode();

  // One Places billing session per "type → pick" cycle; renewed after a pick.
  String? _sessionToken;
  int _requestSeq = 0;

  static final Random _rng = Random();

  static String _newSessionToken() {
    // RFC-4122-shaped v4 token; Google only requires it to be unique per session.
    String hex(int n) => List.generate(n, (_) => _rng.nextInt(16).toRadixString(16)).join();
    return '${hex(8)}-${hex(4)}-4${hex(3)}-${(8 + _rng.nextInt(4)).toRadixString(16)}${hex(3)}-${hex(12)}';
  }

  static final RegExp _tamil = RegExp('[஀-௿]');

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(() {
      if (!_focusNode.hasFocus) _hideDropdown();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _hideDropdown();
    _focusNode.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    if (value.length < 2) {
      _hideDropdown();
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 400), () => _fetchSuggestions(value));
  }

  Future<void> _fetchSuggestions(String input) async {
    if (!mounted) return;
    final seq = ++_requestSeq;
    setState(() => _loading = true);
    _sessionToken ??= _newSessionToken();
    final languageCode = _tamil.hasMatch(input) ? 'ta' : 'en';

    try {
      final results = await Future.wait([
        _fetchVillages(input),
        LocationService.instance
            .autocompletePlaces(input, sessionToken: _sessionToken, languageCode: languageCode)
            .then(_mapPlaces)
            .catchError((_) => <_VillageSuggestion>[]),
      ]);
      // A newer keystroke superseded this lookup — drop it, or an older, slower
      // response would overwrite fresher suggestions.
      if (!mounted || seq != _requestSeq) return;

      final merged = <_VillageSuggestion>[];
      final seen = <String>{};
      for (final s in [...results[0], ...results[1]]) {
        final key = s.selectionText.toLowerCase();
        if (key.isEmpty || !seen.add(key)) continue;
        merged.add(s);
        if (merged.length >= 8) break;
      }

      setState(() {
        _suggestions = merged;
        _loading = false;
      });
      if (_suggestions.isNotEmpty && _focusNode.hasFocus) {
        _showSuggestions();
      } else {
        _hideDropdown();
      }
    } catch (_) {
      if (mounted && seq == _requestSeq) setState(() => _loading = false);
    }
  }

  Future<List<_VillageSuggestion>> _fetchVillages(String input) async {
    try {
      final uri = Uri.parse('${EnvConfig.baseUrl}/api/villages/search')
          .replace(queryParameters: {'q': input});
      final response = await http.get(uri).timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return [];
      final data = json.decode(response.body);
      final List<dynamic> items = data['data'] ?? [];
      return items
          .map((v) => _VillageSuggestion(
                name: (v['name'] ?? '').toString(),
                nameTamil: (v['nameTamil'] ?? '').toString(),
                district: (v['district'] ?? '').toString(),
              ))
          .where((s) => s.name.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Google/OSM results arrive as one display string ("Mittur, Tirupattur,
  /// Tamil Nadu, India"); split it into a headline and the rest, and drop the
  /// country, which every post shares anyway.
  List<_VillageSuggestion> _mapPlaces(List<Map<String, dynamic>> places) {
    return places.map((p) {
      final full = (p['name'] ?? '').toString().trim();
      if (full.isEmpty) return null;
      final parts = full
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty && s.toLowerCase() != 'india')
          .toList();
      if (parts.isEmpty) return null;
      return _VillageSuggestion(
        name: parts.first,
        nameTamil: '',
        district: parts.skip(1).join(', '),
      );
    }).whereType<_VillageSuggestion>().toList();
  }

  void _showSuggestions() {
    _hideDropdown();
    _overlayEntry = _buildOverlay();
    Overlay.of(context).insert(_overlayEntry!);
    setState(() => _showDropdown = true);
  }

  void _hideDropdown() {
    _overlayEntry?.remove();
    _overlayEntry = null;
    if (mounted) setState(() => _showDropdown = false);
  }

  void _selectSuggestion(_VillageSuggestion s) {
    // Store a clean "Village, District" value so every post carries the same
    // shape instead of whatever the user half-typed.
    widget.controller.text = s.selectionText;
    widget.controller.selection = TextSelection.collapsed(offset: widget.controller.text.length);
    _requestSeq++; // cancel any in-flight lookup for the half-typed text
    _sessionToken = null; // a pick ends the Places billing session
    _hideDropdown();
    _focusNode.unfocus();
  }

  OverlayEntry _buildOverlay() {
    final renderBox = context.findRenderObject() as RenderBox;
    final size = renderBox.size;

    return OverlayEntry(
      builder: (_) => Positioned(
        width: size.width,
        child: CompositedTransformFollower(
          link: _layerLink,
          showWhenUnlinked: false,
          offset: Offset(0, size.height + 2),
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              constraints: const BoxConstraints(maxHeight: 220),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: ListView.separated(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                itemCount: _suggestions.length,
                separatorBuilder: (_, __) => Divider(height: 1, color: Colors.grey.shade100),
                itemBuilder: (_, i) {
                  final s = _suggestions[i];
                  return InkWell(
                    onTap: () => _selectSuggestion(s),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: Row(
                        children: [
                          Icon(Icons.location_on, size: 18, color: widget.accentColor),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  s.nameTamil.isNotEmpty ? '${s.name} · ${s.nameTamil}' : s.name,
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (s.district.isNotEmpty)
                                  Text(
                                    s.district,
                                    style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                              ],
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
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _layerLink,
      child: TextFormField(
        controller: widget.controller,
        focusNode: _focusNode,
        onChanged: _onChanged,
        validator: widget.validator,
        textInputAction: widget.textInputAction,
        decoration: InputDecoration(
          labelText: widget.labelText,
          hintText: widget.hintText ?? 'Type your village / town • ஊர் பெயர்',
          prefixIcon: Icon(Icons.location_on, size: 20, color: widget.accentColor),
          suffixIcon: _loading
              ? Padding(
                  padding: const EdgeInsets.all(12),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: widget.accentColor),
                  ),
                )
              : widget.suffixIcon,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: widget.accentColor, width: 2),
          ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        ),
      ),
    );
  }
}

class _VillageSuggestion {
  final String name;
  final String nameTamil;
  final String district;
  const _VillageSuggestion({required this.name, required this.nameTamil, required this.district});

  /// What lands in the text field when picked.
  String get selectionText => district.isNotEmpty ? '$name, $district' : name;
}
