import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:provider/provider.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../core/localization/language_provider.dart';
import '../../../core/theme/village_theme.dart';
import '../../../core/utils/image_url_helper.dart';
import '../../../shared/widgets/loading_widget.dart';
import '../../../core/services/location_service.dart';
import '../../../shared/widgets/post_filter_bar.dart';
import '../../../core/services/contact_view_service.dart';
import '../services/labour_service.dart';
import '../utils/labour_rate.dart';
import '../widgets/renewal_payment_handler.dart';
import '../widgets/voice_input_button.dart';
import '../widgets/post_images_editor.dart';
import '../../../shared/widgets/location_autocomplete_field.dart';
import 'create_labour_screen.dart';
import 'labour_post_detail_screen.dart';

class LabourScreen extends StatefulWidget {
  const LabourScreen({super.key});

  @override
  State<LabourScreen> createState() => _LabourScreenState();
}

final _nameBlurFilter = ImageFilter.blur(sigmaX: 5, sigmaY: 5);

class _LabourScreenState extends State<LabourScreen> with SingleTickerProviderStateMixin {
  final LabourService _labourService = LabourService();
  List<dynamic> _posts = [];
  bool _isLoading = true;
  String? _selectedCategory;
  int _currentPage = 0;
  bool _hasMore = true;
  final ScrollController _scrollController = ScrollController();
  double? _userLatitude;
  double? _userLongitude;
  double _selectedRadius = PostFilterBar.kUnlimitedRadius;
  String _searchText = '';

  // My Posts tab
  late TabController _tabController;
  List<dynamic> _myPosts = [];
  bool _isLoadingMyPosts = false;
  bool _myPostsLoaded = false;
  Set<int> _selectedForRenewal = {};
  bool _isRenewing = false;

  static const Color _labourBlue = Color(0xFF1565C0);

  static const Map<String, String> _categoryLabels = {
    'All': 'All',
    'PAINTER': 'Painter',
    'CARPENTER': 'Carpenter',
    'ELECTRICIAN': 'Electrician',
    'PLUMBER': 'Plumber',
    'CONTRACTOR': 'Contractor',
    'MASON': 'Mason',
    'DRIVER': 'Driver',
    'WELDER': 'Welder',
    'MECHANIC': 'Mechanic',
    'TAILOR': 'Tailor',
    'AC_TECHNICIAN': 'AC Technician',
    'CLEANER': 'Cleaner',
    'GARDENER': 'Gardener',
    'COOK': 'Cook',
    'CCTV_TECHNICIAN': 'CCTV Technician',
    'COMPUTER_TECHNICIAN': 'Computer Technician',
    'MOBILE_TECHNICIAN': 'Mobile Technician',
    'HELPER': 'Helper',
    'BIKE_REPAIR': 'Bike Repair',
    'CAR_REPAIR': 'Car Repair',
    'TYRE_PUNCTURE': 'Tyre Puncture',
    'GENERAL_LABOUR': 'General Labour',
    'SWEET_MASTER': 'Sweet Master',
    'OTHER': 'Other',
  };

  static const Map<String, String> _categoryTamilMap = {
    'All': 'அனைத்தும்',
    'PAINTER': 'பெயிண்டர்',
    'CARPENTER': 'தச்சர்',
    'ELECTRICIAN': 'எலக்ட்ரீஷியன்',
    'PLUMBER': 'பிளம்பர்',
    'CONTRACTOR': 'கான்ட்ராக்டர்',
    'MASON': 'மேஸ்திரி',
    'DRIVER': 'டிரைவர்',
    'WELDER': 'வெல்டர்',
    'MECHANIC': 'மெக்கானிக்',
    'TAILOR': 'தையல்காரர்',
    'AC_TECHNICIAN': 'ஏசி டெக்னீஷியன்',
    'CLEANER': 'சுத்தம் செய்பவர்',
    'GARDENER': 'தோட்டக்காரர்',
    'COOK': 'சமையல்காரர்',
    'CCTV_TECHNICIAN': 'சிசிடிவி டெக்னீஷியன்',
    'COMPUTER_TECHNICIAN': 'கம்ப்யூட்டர் டெக்னீஷியன்',
    'MOBILE_TECHNICIAN': 'மொபைல் டெக்னீஷியன்',
    'HELPER': 'ஹெல்பர்',
    'BIKE_REPAIR': 'பைக் ரிப்பேர்',
    'CAR_REPAIR': 'கார் ரிப்பேர்',
    'TYRE_PUNCTURE': 'டயர் பஞ்சர்',
    'GENERAL_LABOUR': 'கூலி',
    'SWEET_MASTER': 'ஸ்வீட் மாஸ்டர்',
    'OTHER': 'பிற',
  };

  static const Map<String, IconData> _categoryIcons = {
    'PAINTER': Icons.format_paint,
    'CARPENTER': Icons.carpenter,
    'ELECTRICIAN': Icons.electrical_services,
    'PLUMBER': Icons.plumbing,
    'CONTRACTOR': Icons.engineering,
    'MASON': Icons.construction,
    'DRIVER': Icons.drive_eta,
    'WELDER': Icons.local_fire_department,
    'MECHANIC': Icons.build,
    'TAILOR': Icons.content_cut,
    'AC_TECHNICIAN': Icons.ac_unit,
    'CLEANER': Icons.cleaning_services,
    'GARDENER': Icons.yard,
    'COOK': Icons.restaurant,
    'CCTV_TECHNICIAN': Icons.videocam,
    'COMPUTER_TECHNICIAN': Icons.computer,
    'MOBILE_TECHNICIAN': Icons.phone_android,
    'HELPER': Icons.handyman,
    'BIKE_REPAIR': Icons.two_wheeler,
    'CAR_REPAIR': Icons.directions_car,
    'TYRE_PUNCTURE': Icons.tire_repair,
    'GENERAL_LABOUR': Icons.person,
    'SWEET_MASTER': Icons.cake,
    'OTHER': Icons.work,
  };

  /// Distance options for the first filter chip. Mirrors PostFilterBar's list.
  static const List<MapEntry<double, String>> _radiusOptions = [
    MapEntry(5, '5 km'),
    MapEntry(10, '10 km'),
    MapEntry(25, '25 km'),
    MapEntry(50, '50 km'),
    MapEntry(100, '100 km'),
    MapEntry(PostFilterBar.kUnlimitedRadius, 'Any Distance'),
  ];

  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (_tabController.index == 1 && !_myPostsLoaded) {
        _loadMyPosts();
      }
    });
    _scrollController.addListener(_onScroll);
    // Keeps the clear (x) button in step with what's typed or dictated.
    _searchController.addListener(() {
      if (mounted) setState(() {});
    });
    _loadPosts();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200) {
      if (!_isLoading && _hasMore) {
        _loadMorePosts();
      }
    }
  }

  Future<void> _loadPosts() async {
    setState(() {
      _isLoading = true;
      _currentPage = 0;
    });

    // Fetch GPS in background (don't block the API call)
    if (_userLatitude == null || _userLongitude == null) {
      LocationService.instance.getCurrentPosition().then((position) {
        if (position != null && position.latitude != null && position.longitude != null) {
          _userLatitude = position.latitude;
          _userLongitude = position.longitude;
          // Reload with actual GPS so radius filter applies correctly
          if (mounted) _loadPosts();
        }
      }).catchError((_) {});
    }

    try {
      final response = await _labourService.getApprovedPosts(
        page: 0,
        size: 20,
        category: _selectedCategory,
        latitude: _userLatitude,
        longitude: _userLongitude,
        radiusKm: _selectedRadius == PostFilterBar.kUnlimitedRadius ? null : _selectedRadius,
        search: _searchText.isNotEmpty ? _searchText : null,
      );

      if (mounted) {
        final data = response['data'];
        setState(() {
          _posts = data?['content'] ?? [];
          _hasMore = data?['hasNext'] ?? false;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _loadMorePosts() async {
    _currentPage++;
    try {
      final response = await _labourService.getApprovedPosts(
        page: _currentPage,
        size: 20,
        category: _selectedCategory,
        latitude: _userLatitude,
        longitude: _userLongitude,
        radiusKm: _selectedRadius == PostFilterBar.kUnlimitedRadius ? null : _selectedRadius,
        search: _searchText.isNotEmpty ? _searchText : null,
      );

      if (mounted) {
        final data = response['data'];
        setState(() {
          _posts.addAll(data?['content'] ?? []);
          _hasMore = data?['hasNext'] ?? false;
        });
      }
    } catch (e) {
      _currentPage--;
    }
  }

  Future<void> _loadMyPosts() async {
    setState(() => _isLoadingMyPosts = true);
    try {
      final response = await _labourService.getMyPosts();
      if (mounted) {
        setState(() {
          _myPosts = response['data'] ?? [];
          _myPostsLoaded = true;
          _isLoadingMyPosts = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoadingMyPosts = false);
      }
    }
  }

  String _getCategoryDisplay(String? category) {
    if (category == null) return '';
    return _categoryLabels[category] ?? category;
  }

  /// "Other" posts carry the trade the worker typed; show that instead of "Other".
  String _categoryLabelFor(Map<String, dynamic> post) {
    final category = post['category']?.toString() ?? '';
    final custom = post['customCategory']?.toString().trim() ?? '';
    if (category == 'OTHER' && custom.isNotEmpty) return custom;
    return _getCategoryDisplay(category);
  }

  /// Straight-line distance from the browsing position, or null when either
  /// side has no coordinates. The API already sorts nearest-first; this just
  /// puts the number on the card.
  double? _distanceKm(Map<String, dynamic> post) {
    final lat = double.tryParse(post['latitude']?.toString() ?? '');
    final lng = double.tryParse(post['longitude']?.toString() ?? '');
    final uLat = _userLatitude;
    final uLng = _userLongitude;
    if (lat == null || lng == null || uLat == null || uLng == null) return null;
    const r = 6371.0;
    final dLat = _deg2rad(lat - uLat);
    final dLng = _deg2rad(lng - uLng);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_deg2rad(uLat)) * math.cos(_deg2rad(lat)) * math.sin(dLng / 2) * math.sin(dLng / 2);
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  static double _deg2rad(double d) => d * math.pi / 180;

  static String _formatDistance(double km) {
    if (km < 1) return '${(km * 1000).round()} m away';
    if (km < 10) return '${km.toStringAsFixed(1)} km away';
    return '${km.round()} km away';
  }

  Future<void> _whatsAppOrLogin(Map<String, dynamic> post) async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    if (!authProvider.isAuthenticated) {
      context.go('/register');
      return;
    }
    final phone = (post['phone'] ?? '').toString();
    final clean = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (clean.isEmpty) return;
    ContactViewService.log(
      postType: 'LABOUR',
      postId: post['id'] ?? 0,
      postTitle: post['title'] ?? post['name'] ?? '',
      sellerPhone: phone,
      ownerUserId: post['userId'] != null ? int.tryParse(post['userId'].toString()) : null,
    );
    final whatsappPhone = clean.startsWith('91') && clean.length > 10 ? clean : '91$clean';
    final message = Uri.encodeComponent('Hi, I saw your listing on NammaOoru: ${post['name']} (${_categoryLabelFor(post)})');
    final uri = Uri.parse('https://wa.me/$whatsappPhone?text=$message');
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open WhatsApp')));
      }
    }
  }

  String _getCategoryTamil(String cat, BuildContext context) {
    final lang = Provider.of<LanguageProvider>(context, listen: false);
    final english = _categoryLabels[cat] ?? cat;
    final tamil = _categoryTamilMap[cat] ?? cat;
    return lang.getText(english, tamil);
  }

  void _onCategorySelected(String category) {
    setState(() {
      _selectedCategory = category == 'All' ? null : category;
    });
    _loadPosts();
  }

  void _callOrLogin(Map<String, dynamic> post) {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    if (!authProvider.isAuthenticated) {
      context.go('/register');
      return;
    }
    final phone = post['phone'] ?? '';
    ContactViewService.log(
      postType: 'LABOUR',
      postId: post['id'] ?? 0,
      postTitle: post['title'] ?? post['name'] ?? '',
      sellerPhone: phone,
      ownerUserId: post['userId'] != null ? int.tryParse(post['userId'].toString()) : null,
    );
    _callWorker(phone);
  }

  Future<void> _callWorker(String phone) async {
    final cleanPhone = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (cleanPhone.isEmpty) return;
    final uri = Uri.parse('tel:$cleanPhone');
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open phone dialer')),
        );
      }
    }
  }

  void _showReportDialog(Map<String, dynamic> post) {
    final reasons = [
      'Fake / Incorrect Information',
      'Wrong Contact Number',
      'Scam / Fraud',
      'Inappropriate Content',
      'Not Available Anymore',
      'Other',
    ];
    String? selectedReason;
    final detailsController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Icon(Icons.flag, color: Colors.orange[700], size: 24),
              const SizedBox(width: 8),
              const Text('Report Listing', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Why are you reporting "${post['name']}"?',
                  style: TextStyle(color: Colors.grey[600], fontSize: 14),
                ),
                const SizedBox(height: 12),
                ...reasons.map((reason) => RadioListTile<String>(
                  title: Text(reason, style: const TextStyle(fontSize: 14)),
                  value: reason,
                  groupValue: selectedReason,
                  activeColor: _labourBlue,
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  onChanged: (value) {
                    setDialogState(() {
                      selectedReason = value;
                    });
                  },
                )),
                const SizedBox(height: 8),
                TextField(
                  controller: detailsController,
                  maxLines: 2,
                  decoration: InputDecoration(
                    hintText: 'Additional details (optional)',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.all(10),
                    hintStyle: TextStyle(fontSize: 13, color: Colors.grey[400]),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: selectedReason == null
                  ? null
                  : () async {
                      Navigator.pop(context);
                      await _submitReport(post, selectedReason!, detailsController.text);
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange[700],
                foregroundColor: Colors.white,
                disabledBackgroundColor: Colors.grey[300],
              ),
              child: const Text('Report'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submitReport(Map<String, dynamic> post, String reason, String details) async {
    final postId = post['id'];
    if (postId == null) return;

    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    if (!authProvider.isAuthenticated) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please log in to report listings'), backgroundColor: Colors.orange),
      );
      return;
    }

    final result = await _labourService.reportPost(postId, reason, details: details);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result['message'] ?? (result['success'] == true ? 'Listing reported' : 'Failed to report')),
          backgroundColor: result['success'] == true ? _labourBlue : Colors.red,
        ),
      );
    }
  }

  void _navigateToCreatePost() async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    if (!authProvider.isAuthenticated) {
      context.go('/register');
      return;
    }

    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CreateLabourScreen(initialCategory: _selectedCategory),
      ),
    ).then((_) {
      _loadPosts();
      _myPostsLoaded = false;
      _loadMyPosts();
      _tabController.animateTo(1);
    });
  }

  // ─── Build ───

  @override
  Widget build(BuildContext context) {
    final langProvider = Provider.of<LanguageProvider>(context);
    final areaLabel = LocationService.manualLocationLabel?.trim();
    return Scaffold(
      backgroundColor: Colors.grey[50],
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              langProvider.getText('Find Skilled Labours', 'திறமையான தொழிலாளர்கள்'),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 19),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.location_on, size: 12, color: Colors.white70),
                const SizedBox(width: 3),
                Flexible(
                  child: Text(
                    (areaLabel != null && areaLabel.isNotEmpty)
                        ? areaLabel
                        : langProvider.getText('Near you', 'உங்களுக்கு அருகில்'),
                    style: const TextStyle(fontSize: 12, color: Colors.white70, fontWeight: FontWeight.normal),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ),
        backgroundColor: _labourBlue,
        foregroundColor: Colors.white,
        elevation: 0,
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          unselectedLabelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
          tabs: [
            Tab(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(langProvider.getText('Browse Workers', 'தொழிலாளர்கள்')),
                  if (_posts.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.22),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${_posts.length}${_hasMore ? '+' : ''}',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Tab(text: '${langProvider.getText('My Posts', 'என் பதிவுகள்')}${_myPosts.isNotEmpty ? ' (${_myPosts.length})' : ''}'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildBrowseTab(),
          _buildMyPostsTab(),
        ],
      ),
      floatingActionButton: _posts.isEmpty && _tabController.index == 0
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _navigateToCreatePost(),
              backgroundColor: _labourBlue,
              foregroundColor: Colors.white,
              // The app theme sets CircleBorder for all FABs, which clips an
              // extended one to a circle and cuts the label off ("POST WO").
              shape: const StadiumBorder(),
              icon: const Icon(Icons.add, size: 22),
              label: Text(
                langProvider.getText('POST WORK', 'பதிவு செய்'),
                style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.5),
              ),
            ),
    );
  }

  List<Map<String, dynamic>> _buildCarouselPosts() {
    return _posts
        .whereType<Map<String, dynamic>>()
        .where((post) => post['featured'] == true)
        .take(8)
        .toList();
  }

  // ─── Tab 1: Browse Labours ───

  /// Runs a search from the box or the mic. If the text names a trade — in
  /// English ("painter") or Tamil ("பெயிண்டர்", what Tamil dictation produces)
  /// — that trade becomes the category filter and is dropped from the text, so
  /// "பெயிண்டர் ஆம்பூர்" selects Painter and searches "ஆம்பூர்" instead of
  /// sending a Tamil word the English category column could never match.
  void _submitSearch(String text) {
    var remaining = text.trim();
    String? matchedCategory;
    if (remaining.isNotEmpty) {
      final lower = remaining.toLowerCase();
      for (final cat in _categoryLabels.keys) {
        if (cat == 'All') continue;
        for (final label in [_categoryLabels[cat]!, _categoryTamilMap[cat] ?? '']) {
          if (label.isEmpty) continue;
          final l = label.toLowerCase();
          final idx = lower.indexOf(l);
          if (idx < 0) continue;
          matchedCategory = cat;
          remaining = (remaining.substring(0, idx) + remaining.substring(idx + label.length))
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
          break;
        }
        if (matchedCategory != null) break;
      }
    }

    final categoryChanged = matchedCategory != null && matchedCategory != _selectedCategory;
    if (remaining == _searchText && !categoryChanged) return;
    setState(() {
      _searchText = remaining;
      if (matchedCategory != null) _selectedCategory = matchedCategory;
    });
    if (matchedCategory != null && remaining.isEmpty) {
      // The whole phrase was a trade name: keep the box showing what was said
      // but the real filter is the chip, so don't leave stale text to re-send.
      _searchController.clear();
    }
    _loadPosts();
  }

  /// Search box (name / skill / place, with voice) plus one row of chips:
  /// distance first, then "All" and every trade. Replaces the shared
  /// PostFilterBar so the labour screen can match its own design.
  Widget _buildSearchHeader() {
    final langProvider = Provider.of<LanguageProvider>(context, listen: false);
    const green = VillageTheme.primaryGreen;
    final currentRadius = _radiusOptions.firstWhere(
      (o) => o.key == _selectedRadius,
      orElse: () => _radiusOptions.last,
    );

    return Container(
      color: Colors.white,
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              onSubmitted: _submitSearch,
              style: const TextStyle(fontSize: 14.5),
              decoration: InputDecoration(
                hintText: langProvider.getText(
                    'Search by name, skill (e.g. Painter, Mason)', 'பெயர், தொழில் (எ.கா. பெயிண்டர், மேஸ்திரி)'),
                hintStyle: TextStyle(color: Colors.grey[500], fontSize: 14),
                prefixIcon: Icon(Icons.search, color: Colors.grey[500]),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_searchController.text.isNotEmpty || _searchText.isNotEmpty)
                      IconButton(
                        icon: Icon(Icons.clear, color: Colors.grey[500], size: 18),
                        tooltip: 'Clear',
                        onPressed: () {
                          _searchController.clear();
                          _submitSearch('');
                        },
                      ),
                    VoiceInputButton(controller: _searchController, onResult: _submitSearch),
                    const SizedBox(width: 4),
                  ],
                ),
                filled: true,
                fillColor: Colors.grey[100],
                contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: _labourBlue, width: 1.4),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                // Distance chip (popup menu)
                PopupMenuButton<double>(
                  onSelected: (radius) {
                    setState(() => _selectedRadius = radius);
                    _loadPosts();
                  },
                  offset: const Offset(0, 40),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  itemBuilder: (context) => _radiusOptions.map((o) {
                    return PopupMenuItem<double>(
                      value: o.key,
                      child: Row(
                        children: [
                          if (o.key == _selectedRadius)
                            const Icon(Icons.check, size: 16, color: green)
                          else
                            const SizedBox(width: 16),
                          const SizedBox(width: 8),
                          Text(o.value),
                        ],
                      ),
                    );
                  }).toList(),
                  child: _filterChip(
                    label: currentRadius.value,
                    icon: Icons.my_location,
                    selected: false,
                    color: green,
                    outlined: true,
                  ),
                ),
                const SizedBox(width: 8),
                ..._categoryLabels.keys.map((cat) {
                  final isAll = cat == 'All';
                  final selected = isAll ? _selectedCategory == null : _selectedCategory == cat;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: GestureDetector(
                      onTap: () => _onCategorySelected(cat),
                      child: _filterChip(
                        label: _getCategoryTamil(cat, context),
                        icon: isAll ? (selected ? Icons.check : null) : _categoryIcons[cat],
                        selected: selected,
                        color: isAll ? green : _labourBlue,
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip({
    required String label,
    IconData? icon,
    required bool selected,
    required Color color,
    bool outlined = false,
  }) {
    final bg = selected ? color : (outlined ? color.withOpacity(0.08) : Colors.white);
    final fg = selected ? Colors.white : (outlined ? color : Colors.grey[800]!);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: selected || outlined ? color : Colors.grey.shade300, width: selected ? 0 : 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: selected ? Colors.white : color),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg),
          ),
        ],
      ),
    );
  }

  Widget _buildBrowseTab() {
    return Column(
      children: [
        _buildSearchHeader(),
        // Posts list. The trade-icon grid that used to sit here was removed: it pushed
        // the actual labour listings a full screen down, and the chip row above already
        // offers the same filtering in a fraction of the height.
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadPosts,
            child: SingleChildScrollView(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              child: Column(
                children: [
                  if (_isLoading)
                    const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(child: LoadingWidget()),
                    )
                  else if (_posts.isEmpty)
                    _buildEmptyState()
                  else ...[
                    Builder(builder: (context) {
                      final carouselPosts = _buildCarouselPosts();
                      if (carouselPosts.isEmpty) return const SizedBox.shrink();
                      return _FeaturedBannerCarousel(
                        posts: carouselPosts,
                        onPostTap: (post) => _navigateToDetail(post),
                        accentColor: const Color(0xFF1565C0),
                      );
                    }),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                      child: Column(
                        children: _posts.map((p) => _buildPostCard(p)).toList(),
                      ),
                    ),
                    if (_hasMore)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                    // Clears the floating "Post Work" button so it never
                    // overlaps the last card's Call/WhatsApp row.
                    const SizedBox(height: 96),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    final langProvider = Provider.of<LanguageProvider>(context, listen: false);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.construction_outlined, size: 48, color: Colors.grey[400]),
          const SizedBox(height: 16),
          Text(
            textAlign: TextAlign.center,
            langProvider.getText('No labourers listed yet', 'தொழிலாளர்கள் இன்னும் பதிவிடப்படவில்லை'),
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: Colors.grey[600],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            textAlign: TextAlign.center,
            langProvider.getText('Be the first to post!', 'முதலில் பதிவு செய்யுங்கள்!'),
            style: TextStyle(color: Colors.grey[500]),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: () => _navigateToCreatePost(),
            icon: const Icon(Icons.add),
            label: Text(langProvider.getText('Add Labour', 'தொழிலாளர் சேர்க்க')),
            style: ElevatedButton.styleFrom(
              backgroundColor: _labourBlue,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            ),
          ),
        ],
      ),
    );
  }

  static String? _getFirstImageUrl(Map<String, dynamic> post) {
    final imageUrls = post['imageUrls'];
    if (imageUrls != null && imageUrls.toString().isNotEmpty) {
      final first = imageUrls.toString().split(',').first.trim();
      if (first.isNotEmpty) return ImageUrlHelper.getFullImageUrl(first);
    }
    return null;
  }

  static List<String> _getAllImageUrls(Map<String, dynamic> post) {
    final imageUrls = post['imageUrls'];
    if (imageUrls == null || imageUrls.toString().isEmpty) return [];
    return imageUrls
        .toString()
        .split(',')
        .map((u) => u.trim())
        .where((u) => u.isNotEmpty)
        .map((u) => ImageUrlHelper.getFullImageUrl(u))
        .toList();
  }

  void _navigateToDetail(Map<String, dynamic> post) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => LabourPostDetailScreen(post: post),
      ),
    );
  }

  Widget _infoChip(IconData icon, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: Colors.grey[500]),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            style: TextStyle(fontSize: 12.5, color: Colors.grey[600], fontWeight: FontWeight.w500),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildPostCard(Map<String, dynamic> post) {
    final isUnavailable = post['status'] == 'SOLD';
    final isFeatured = post['featured'] == true;
    final allImageUrls = _getAllImageUrls(post);
    final category = post['category']?.toString() ?? '';
    final categoryIcon = _categoryIcons[category] ?? Icons.work;
    final experience = LabourExperience.short(post['experience']);
    final location = post['location']?.toString().trim() ?? '';
    final distance = _distanceKm(post);
    final rateParts = LabourRate.parts(post);
    final langProvider = Provider.of<LanguageProvider>(context, listen: false);

    return GestureDetector(
      onTap: () => _navigateToDetail(post),
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.grey.shade200),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildAvatar(post, allImageUrls, categoryIcon, isFeatured: isFeatured, isUnavailable: isUnavailable),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Builder(builder: (context) {
                              final isLoggedIn = Provider.of<AuthProvider>(context, listen: false).isAuthenticated;
                              final nameText = Text(
                                post['name'] ?? '',
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: VillageTheme.primaryText,
                                  height: 1.15,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              );
                              return isLoggedIn
                                  ? nameText
                                  : ClipRect(
                                      child: ImageFiltered(imageFilter: _nameBlurFilter, child: nameText),
                                    );
                            }),
                          ),
                          if (isUnavailable)
                            Container(
                              margin: const EdgeInsets.only(left: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(color: Colors.red, borderRadius: BorderRadius.circular(6)),
                              child: const Text('UNAVAILABLE',
                                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 9)),
                            )
                          else if (isFeatured)
                            Container(
                              margin: const EdgeInsets.only(left: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: Colors.amber.shade50,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.star, size: 12, color: Colors.amber.shade700),
                                  const SizedBox(width: 2),
                                  Text('Featured',
                                      style: TextStyle(
                                          fontSize: 10, fontWeight: FontWeight.w700, color: Colors.amber.shade800)),
                                ],
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: _labourBlue.withOpacity(0.08),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(categoryIcon, size: 13, color: _labourBlue),
                                const SizedBox(width: 5),
                                Text(
                                  _categoryLabelFor(post),
                                  style: const TextStyle(fontSize: 12.5, color: _labourBlue, fontWeight: FontWeight.w700),
                                ),
                              ],
                            ),
                          ),
                          if (experience.isNotEmpty) _infoChip(Icons.work_outline, experience),
                        ],
                      ),
                      if (rateParts.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: rateParts
                              .map((r) => Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: VillageTheme.primaryGreen.withOpacity(0.1),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      r,
                                      style: const TextStyle(
                                          fontSize: 12.5, fontWeight: FontWeight.w800, color: VillageTheme.primaryGreen),
                                    ),
                                  ))
                              .toList(),
                        ),
                      ],
                      if (location.isNotEmpty || distance != null) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(Icons.location_on, size: 15, color: Colors.grey[600]),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                location,
                                style: TextStyle(fontSize: 13, color: Colors.grey[800], fontWeight: FontWeight.w600),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (distance != null) ...[
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                child: Text('•', style: TextStyle(color: Colors.grey[400])),
                              ),
                              Text(
                                _formatDistance(distance),
                                style: TextStyle(fontSize: 12.5, color: Colors.grey[600]),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if (!isUnavailable) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: ElevatedButton.icon(
                        onPressed: () => _callOrLogin(post),
                        icon: const Icon(Icons.call, size: 18),
                        label: Text(
                          langProvider.getText('Call Now', 'அழைக்க'),
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _labourBlue,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _squareAction(
                    icon: Icons.chat,
                    color: const Color(0xFF25D366),
                    background: const Color(0xFFE8F8EE),
                    tooltip: 'WhatsApp',
                    onTap: () => _whatsAppOrLogin(post),
                  ),
                  const SizedBox(width: 8),
                  _squareAction(
                    icon: Icons.flag_outlined,
                    color: Colors.grey.shade600,
                    background: Colors.grey.shade100,
                    tooltip: 'Report this listing',
                    onTap: () => _showReportDialog(post),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _squareAction({
    required IconData icon,
    required Color color,
    required Color background,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: color.withOpacity(0.35)),
            ),
            child: Icon(icon, color: color, size: 21),
          ),
        ),
      ),
    );
  }

  /// Round photo (or trade icon) with a small status badge at the corner:
  /// gold star for featured posts, blue tick otherwise.
  Widget _buildAvatar(Map<String, dynamic> post, List<String> allImageUrls, IconData categoryIcon,
      {required bool isFeatured, required bool isUnavailable}) {
    const size = 84.0;
    final ringColor = isFeatured ? Colors.amber.shade600 : _labourBlue.withOpacity(0.25);
    final Widget inner = allImageUrls.isNotEmpty
        ? _SmartThumbnail(
            // Keyed to this post: without it Flutter reuses the State object
            // across posts at the same position and the photo lags one behind.
            key: ValueKey('labour-thumb-${post['id']}'),
            imageUrls: allImageUrls,
            width: size,
            icon: categoryIcon,
            accentColor: _labourBlue,
          )
        : Container(
            color: _labourBlue.withOpacity(0.08),
            child: Icon(categoryIcon, size: 32, color: _labourBlue),
          );

    return SizedBox(
      width: size + 6,
      height: size + 6,
      child: Stack(
        children: [
          Container(
            width: size + 6,
            height: size + 6,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: ringColor, width: 2)),
            child: ClipOval(
              child: Opacity(
                opacity: isUnavailable ? 0.45 : 1,
                child: SizedBox(width: size, height: size, child: inner),
              ),
            ),
          ),
          Positioned(
            right: 0,
            bottom: 2,
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: isFeatured ? Colors.amber.shade600 : _labourBlue,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: Icon(isFeatured ? Icons.star : Icons.check, size: 13, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Tab 2: My Posts ───

  Widget _buildMyPostsTab() {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    if (!authProvider.isAuthenticated) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.lock_outline, size: 60, color: Colors.grey[400]),
            const SizedBox(height: 16),
            Text('Please log in to see your listings', style: TextStyle(color: Colors.grey[600], fontSize: 16)),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => context.push('/login'),
              style: ElevatedButton.styleFrom(backgroundColor: _labourBlue, foregroundColor: Colors.white),
              child: const Text('Log In'),
            ),
          ],
        ),
      );
    }

    if (_isLoadingMyPosts) {
      return const Center(child: LoadingWidget());
    }

    if (_myPosts.isEmpty) {
      final langProvider = Provider.of<LanguageProvider>(context, listen: false);
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.post_add, size: 60, color: Colors.grey[400]),
            const SizedBox(height: 16),
            Text(
              langProvider.getText('You haven\'t posted anything yet', 'நீங்கள் இன்னும் எதுவும் பதிவிடவில்லை'),
              style: TextStyle(color: Colors.grey[600], fontSize: 16),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () => _navigateToCreatePost(),
              icon: const Icon(Icons.add),
              label: Text(langProvider.getText('Add Labour', 'தொழிலாளர் சேர்க்க')),
              style: ElevatedButton.styleFrom(backgroundColor: _labourBlue, foregroundColor: Colors.white),
            ),
          ],
        ),
      );
    }

    // Count expired/expiring posts for bulk selection
    final expiredPostIds = _myPosts.where((p) {
      final vTo = p['validTo'] != null ? DateTime.tryParse(p['validTo'].toString()) : null;
      if (vTo == null) return false;
      final now = DateTime.now();
      return vTo.isBefore(now) || (vTo.isAfter(now) && vTo.difference(now).inDays <= 3);
    }).map((p) => p['id'] as int).toList();

    return RefreshIndicator(
      onRefresh: () async {
        _myPostsLoaded = false;
        setState(() => _selectedForRenewal.clear());
        await _loadMyPosts();
      },
      child: Column(
        children: [
          if (expiredPostIds.isNotEmpty)
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Row(
                children: [
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: Checkbox(
                      value: _selectedForRenewal.length == expiredPostIds.length && expiredPostIds.isNotEmpty,
                      tristate: true,
                      onChanged: (val) {
                        setState(() {
                          if (_selectedForRenewal.length == expiredPostIds.length) {
                            _selectedForRenewal.clear();
                          } else {
                            _selectedForRenewal = expiredPostIds.toSet();
                          }
                        });
                      },
                      activeColor: Colors.green,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _selectedForRenewal.isEmpty
                        ? 'Select expired posts to renew'
                        : '${_selectedForRenewal.length} selected',
                    style: TextStyle(fontSize: 13, color: Colors.grey[700]),
                  ),
                  const Spacer(),
                  if (_selectedForRenewal.isNotEmpty)
                    ElevatedButton.icon(
                      onPressed: _isRenewing ? null : _renewSelectedPosts,
                      icon: _isRenewing
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.refresh, size: 16),
                      label: Text(_isRenewing ? 'Renewing...' : 'Renew All (${_selectedForRenewal.length})'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        textStyle: const TextStyle(fontSize: 13),
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _myPosts.length,
              itemBuilder: (context, index) {
                final post = _myPosts[index];
                return _buildMyPostCard(post);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMyPostCard(Map<String, dynamic> post) {
    final status = post['status'] ?? 'PENDING_APPROVAL';
    final fullImageUrl = _getFirstImageUrl(post);
    final category = post['category']?.toString() ?? '';
    final categoryIcon = _categoryIcons[category] ?? Icons.work;

    Color statusColor;
    String statusText;
    IconData statusIcon;

    switch (status) {
      case 'APPROVED':
        statusColor = Colors.green;
        statusText = 'Approved';
        statusIcon = Icons.check_circle;
        break;
      case 'SOLD':
        statusColor = Colors.blue;
        statusText = 'Unavailable';
        statusIcon = Icons.block;
        break;
      case 'REJECTED':
        statusColor = Colors.red;
        statusText = 'Rejected';
        statusIcon = Icons.cancel;
        break;
      case 'FLAGGED':
        statusColor = const Color(0xFFB71C1C);
        statusText = 'Flagged';
        statusIcon = Icons.flag;
        break;
      case 'HOLD':
        statusColor = Colors.amber.shade700;
        statusText = 'On Hold';
        statusIcon = Icons.pause_circle;
        break;
      case 'HIDDEN':
        statusColor = Colors.grey;
        statusText = 'Hidden';
        statusIcon = Icons.visibility_off;
        break;
      case 'CORRECTION_REQUIRED':
        statusColor = Colors.deepOrange;
        statusText = 'Correction Required';
        statusIcon = Icons.edit;
        break;
      case 'REMOVED':
        statusColor = const Color(0xFFB71C1C);
        statusText = 'Removed';
        statusIcon = Icons.remove_circle;
        break;
      default:
        statusColor = Colors.orange;
        statusText = 'Pending Approval';
        statusIcon = Icons.hourglass_empty;
    }

    // Validity dates and expiry status
    final validFrom = post['validFrom'] != null ? DateTime.tryParse(post['validFrom'].toString()) : null;
    final validTo = post['validTo'] != null ? DateTime.tryParse(post['validTo'].toString()) : null;
    final now = DateTime.now();
    final bool isExpiringSoon = validTo != null && validTo.isAfter(now) && validTo.difference(now).inDays <= 3;
    final bool isExpired = validTo != null && validTo.isBefore(now);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Status banner
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: statusColor.withOpacity(0.1),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
            ),
            child: Row(
              children: [
                Icon(statusIcon, size: 16, color: statusColor),
                const SizedBox(width: 6),
                Text(statusText, style: TextStyle(color: statusColor, fontWeight: FontWeight.w600, fontSize: 13)),
              ],
            ),
          ),
          // Validity & expiry info
          if (validTo != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              color: isExpired ? Colors.red.withOpacity(0.08) : isExpiringSoon ? Colors.orange.withOpacity(0.08) : Colors.grey.withOpacity(0.05),
              child: Row(
                children: [
                  Icon(Icons.calendar_today, size: 13, color: Colors.grey[600]),
                  const SizedBox(width: 4),
                  Text(
                    'Valid: ${validFrom != null ? "${validFrom.day}/${validFrom.month}/${validFrom.year}" : "—"} - ${validTo.day}/${validTo.month}/${validTo.year}',
                    style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                  ),
                  const Spacer(),
                  if (isExpired)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: Colors.red, borderRadius: BorderRadius.circular(4)),
                      child: const Text('EXPIRED', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                    )
                  else if (isExpiringSoon)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: Colors.orange, borderRadius: BorderRadius.circular(4)),
                      child: const Text('EXPIRING SOON', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                    ),
                ],
              ),
            ),
          // Content
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Image or icon
              if (fullImageUrl != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    // At this small thumbnail size a ribbon (used on the
                    // full-width cards in Marketplace/Farmer/Women's Corner)
                    // wouldn't be legible - a greyscale + dim treatment is the
                    // same "unavailable" signal that still reads clearly here.
                    child: ColorFiltered(
                      colorFilter: status == 'SOLD'
                          ? const ColorFilter.matrix(<double>[
                              0.2126, 0.7152, 0.0722, 0, 0,
                              0.2126, 0.7152, 0.0722, 0, 0,
                              0.2126, 0.7152, 0.0722, 0, 0,
                              0, 0, 0, 1, 0,
                            ])
                          : const ColorFilter.mode(Colors.transparent, BlendMode.multiply),
                      child: Opacity(
                        opacity: status == 'SOLD' ? 0.5 : 1.0,
                        child: CachedNetworkImage(
                          imageUrl: fullImageUrl,
                          width: 80,
                          height: 80,
                          fit: BoxFit.cover,
                          placeholder: (context, url) => Container(
                            width: 80, height: 80, color: Colors.grey[200],
                            child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                          ),
                          errorWidget: (context, url, error) => Container(
                            width: 80, height: 80, color: _labourBlue.withOpacity(0.1),
                            child: Icon(categoryIcon, size: 30, color: _labourBlue),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      color: _labourBlue.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(categoryIcon, size: 30, color: _labourBlue),
                  ),
                ),
              // Details
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 12, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        post['name'] ?? '',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _categoryLabelFor(post),
                        style: TextStyle(fontSize: 13, color: _labourBlue, fontWeight: FontWeight.w500),
                      ),
                      if (LabourExperience.text(post['experience']).isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text('${LabourExperience.text(post['experience'])} experience',
                            style: TextStyle(fontSize: 13, color: Colors.grey[600])),
                      ],
                      if (LabourRate.summary(post).isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(LabourRate.summary(post),
                            style: const TextStyle(fontSize: 13, color: VillageTheme.primaryGreen, fontWeight: FontWeight.w700)),
                      ],
                      if (isExpiringSoon || isExpired) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            SizedBox(
                              width: 24,
                              height: 24,
                              child: Checkbox(
                                value: _selectedForRenewal.contains(post['id']),
                                onChanged: (val) {
                                  setState(() {
                                    if (val == true) {
                                      _selectedForRenewal.add(post['id']);
                                    } else {
                                      _selectedForRenewal.remove(post['id']);
                                    }
                                  });
                                },
                                activeColor: Colors.green,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: _isRenewing ? null : () => _renewSinglePost(post['id']),
                                icon: const Icon(Icons.refresh, size: 16),
                                label: const Text('Renew Post'),
                                style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.white),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (status == 'APPROVED' || status == 'CORRECTION_REQUIRED')
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () async {
                                  final result = await _labourService.markAsUnavailable(post['id']);
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(result['message'] ?? ''), backgroundColor: result['success'] == true ? Colors.green : Colors.red),
                                    );
                                    if (result['success'] == true) { _myPostsLoaded = false; _loadMyPosts(); _loadPosts(); }
                                  }
                                },
                                icon: const Icon(Icons.block, size: 16),
                                label: const Text('Unavailable', style: TextStyle(fontSize: 12)),
                              ),
                            ),
                          if (status == 'APPROVED' || status == 'CORRECTION_REQUIRED')
                            const SizedBox(width: 8),
                          IconButton(
                            onPressed: () => _showEditLabourSheet(post),
                            icon: const Icon(Icons.edit_outlined, color: Colors.blue),
                            tooltip: 'Edit',
                          ),
                          IconButton(
                            onPressed: () async {
                              final confirm = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: const Text('Delete Listing?'),
                                  content: const Text('This action cannot be undone.'),
                                  actions: [
                                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                                    TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete', style: TextStyle(color: Colors.red))),
                                  ],
                                ),
                              );
                              if (confirm == true) {
                                final result = await _labourService.deletePost(post['id']);
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(result['message'] ?? ''), backgroundColor: result['success'] == true ? Colors.green : Colors.red),
                                  );
                                  if (result['success'] == true) { _myPostsLoaded = false; _loadMyPosts(); }
                                }
                              }
                            },
                            icon: const Icon(Icons.delete_outline, color: Colors.red),
                            tooltip: 'Delete',
                          ),
                        ],
                      ),
                      if (status == 'SOLD') ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () async {
                                  final result = await _labourService.markAsAvailable(post['id']);
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(result['message'] ?? ''), backgroundColor: result['success'] == true ? Colors.green : Colors.red),
                                    );
                                    if (result['success'] == true) { _myPostsLoaded = false; _loadMyPosts(); _loadPosts(); }
                                  }
                                },
                                icon: const Icon(Icons.check_circle_outline, size: 16),
                                label: const Text('Mark Available', style: TextStyle(fontSize: 12)),
                                style: OutlinedButton.styleFrom(foregroundColor: Colors.green),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              onPressed: () async {
                                final confirm = await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: const Text('Delete Listing?'),
                                    content: const Text('This action cannot be undone.'),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                                      TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete', style: TextStyle(color: Colors.red))),
                                    ],
                                  ),
                                );
                                if (confirm == true) {
                                  final result = await _labourService.deletePost(post['id']);
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(result['message'] ?? ''), backgroundColor: result['success'] == true ? Colors.green : Colors.red),
                                    );
                                    if (result['success'] == true) { _myPostsLoaded = false; _loadMyPosts(); }
                                  }
                                }
                              },
                              icon: const Icon(Icons.delete_outline, color: Colors.red),
                              tooltip: 'Delete',
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showEditLabourSheet(Map<String, dynamic> post) {
    final nameController = TextEditingController(text: post['name'] ?? '');
    final phoneController = TextEditingController(text: post['phone'] ?? '');
    // Old posts may hold "27 years"; the field edits just the number.
    final originalExperience = LabourExperience.years(post['experience'])?.toString() ?? (post['experience'] ?? '').toString();
    final experienceController = TextEditingController(text: originalExperience);
    final locationController = TextEditingController(text: post['location'] ?? '');
    final descController = TextEditingController(text: post['description'] ?? '');
    final isOtherCategory = post['category']?.toString() == 'OTHER';
    final originalCustomCategory = (post['customCategory'] ?? '').toString();
    final customCategoryController = TextEditingController(text: originalCustomCategory);
    String rateText(dynamic v) {
      final d = double.tryParse(v?.toString() ?? '');
      if (d == null || d <= 0) return '';
      return d == d.roundToDouble() ? d.round().toString() : d.toString();
    }
    final originalRatePerDay = rateText(post['ratePerDay']);
    final originalRatePerHour = rateText(post['ratePerHour']);
    final originalRateNote = (post['rateInfo'] ?? '').toString();
    final ratePerDayController = TextEditingController(text: originalRatePerDay);
    final ratePerHourController = TextEditingController(text: originalRatePerHour);
    final rateNoteController = TextEditingController(text: originalRateNote);
    bool isSaving = false;
    final imagesCtrl = PostImagesController.fromPost(post);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(left: 16, right: 16, top: 16, bottom: MediaQuery.of(ctx).viewInsets.bottom + 16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Edit Post', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(controller: nameController, decoration: InputDecoration(labelText: 'Name', border: const OutlineInputBorder(), suffixIcon: VoiceInputButton(controller: nameController))),
                const SizedBox(height: 12),
                PostImagesEditor(controller: imagesCtrl, maxImages: 3, accentColor: Colors.blue.shade700),
                const SizedBox(height: 12),
                TextField(
                  controller: phoneController,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
                  decoration: const InputDecoration(labelText: 'Phone', prefixText: '+91 ', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                if (isOtherCategory) ...[
                  TextField(
                    controller: customCategoryController,
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(
                      labelText: 'Your skill / trade',
                      hintText: 'e.g., Borewell operator, Sweet master',
                      border: const OutlineInputBorder(),
                      suffixIcon: VoiceInputButton(controller: customCategoryController),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: experienceController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)],
                  decoration: const InputDecoration(labelText: 'Experience', suffixText: 'years', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: ratePerDayController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Per day', prefixText: '₹ ', suffixText: '/day', border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: ratePerHourController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Per hour', prefixText: '₹ ', suffixText: '/hr', border: OutlineInputBorder()),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: rateNoteController,
                  decoration: const InputDecoration(labelText: 'Rate note (e.g., Negotiable, ₹2000 per job)', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                LocationAutocompleteField(controller: locationController, labelText: 'Location', accentColor: Colors.blue.shade700),
                const SizedBox(height: 12),
                TextField(controller: descController, decoration: InputDecoration(labelText: 'Description', border: const OutlineInputBorder(), suffixIcon: VoiceInputButton(controller: descController)), maxLines: null, minLines: 3),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: isSaving ? null : () async {
                      setSheetState(() => isSaving = true);
                      final updates = <String, dynamic>{};
                      if (nameController.text != (post['name'] ?? '')) updates['name'] = nameController.text;
                      if (phoneController.text != (post['phone'] ?? '')) updates['phone'] = phoneController.text;
                      if (experienceController.text.trim() != originalExperience) updates['experience'] = experienceController.text.trim();
                      if (isOtherCategory && customCategoryController.text.trim() != originalCustomCategory) {
                        updates['customCategory'] = customCategoryController.text.trim();
                      }
                      if (ratePerDayController.text.trim() != originalRatePerDay) updates['ratePerDay'] = ratePerDayController.text.trim();
                      if (ratePerHourController.text.trim() != originalRatePerHour) updates['ratePerHour'] = ratePerHourController.text.trim();
                      if (rateNoteController.text.trim() != originalRateNote) updates['rateInfo'] = rateNoteController.text.trim();
                      if (locationController.text != (post['location'] ?? '')) updates['location'] = locationController.text;
                      if (descController.text != (post['description'] ?? '')) updates['description'] = descController.text;
                      final imagesChanged = imagesCtrl.hasChanges;
                      if (updates.isEmpty && !imagesChanged) { Navigator.pop(ctx); return; }
                      var result = <String, dynamic>{'success': true, 'message': 'Post updated successfully'};
                      if (updates.isNotEmpty) result = await _labourService.editPost(post['id'], updates);
                      if (result['success'] == true && imagesChanged) {
                        result = await _labourService.updateImages(post['id'],
                            keepImageUrls: imagesCtrl.keepImageUrls, newImagePaths: imagesCtrl.newImagePaths);
                      }
                      if (mounted) {
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(result['message'] ?? ''), backgroundColor: result['success'] == true ? Colors.green : Colors.red),
                        );
                        if (result['success'] == true) { _myPostsLoaded = false; _loadMyPosts(); }
                      }
                    },
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.blue.shade700, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14)),
                    child: isSaving ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Save Changes'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _renewSinglePost(int postId) {
    final handler = RenewalPaymentHandler(context: context, postType: 'LABOURS');
    handler.renewSingle(
      onTokenReceived: (int? paidTokenId) async {
        final result = await _labourService.renewPost(postId, paidTokenId: paidTokenId);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(result['message'] ?? ''), backgroundColor: result['success'] == true ? Colors.green : Colors.red),
          );
          if (result['success'] == true) {
            setState(() { _myPostsLoaded = false; _selectedForRenewal.remove(postId); });
            _loadMyPosts();
          }
        }
        handler.dispose();
      },
      onCancelled: () => handler.dispose(),
    );
  }

  void _renewSelectedPosts() {
    if (_selectedForRenewal.isEmpty) return;
    final selectedIds = _selectedForRenewal.toList();
    final count = selectedIds.length;

    setState(() => _isRenewing = true);
    final handler = RenewalPaymentHandler(context: context, postType: 'LABOURS');
    handler.renewBulk(
      count: count,
      onTokensReceived: (List<int?> paidTokenIds) async {
        int successCount = 0;
        for (int i = 0; i < selectedIds.length && i < paidTokenIds.length; i++) {
          final result = await _labourService.renewPost(selectedIds[i], paidTokenId: paidTokenIds[i]);
          if (result['success'] == true) successCount++;
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('$successCount of $count posts renewed successfully'), backgroundColor: successCount > 0 ? Colors.green : Colors.red),
          );
          setState(() { _isRenewing = false; _selectedForRenewal.clear(); _myPostsLoaded = false; });
          _loadMyPosts();
        }
        handler.dispose();
      },
      onCancelled: () {
        setState(() => _isRenewing = false);
        handler.dispose();
      },
    );
  }
}

// ─── Featured Banner Carousel ───

class _FeaturedBannerCarousel extends StatefulWidget {
  final List<Map<String, dynamic>> posts;
  final Function(Map<String, dynamic>) onPostTap;
  final Color accentColor;

  const _FeaturedBannerCarousel({
    required this.posts,
    required this.onPostTap,
    required this.accentColor,
  });

  @override
  State<_FeaturedBannerCarousel> createState() => _FeaturedBannerCarouselState();
}

class _FeaturedBannerCarouselState extends State<_FeaturedBannerCarousel> {
  late PageController _pageController;
  int _currentPage = 0;
  Timer? _autoSlideTimer;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(viewportFraction: 0.92);
    _startAutoSlide();
  }

  @override
  void dispose() {
    _autoSlideTimer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  void _startAutoSlide() {
    _autoSlideTimer = Timer.periodic(const Duration(seconds: 4), (timer) {
      if (_pageController.hasClients && widget.posts.length > 1) {
        final nextPage = (_currentPage + 1) % widget.posts.length;
        _pageController.animateToPage(
          nextPage,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeInOut,
        );
      }
    });
  }

  List<String> _parseImageUrls(Map<String, dynamic> post) {
    final raw = post['imageUrls'] ?? post['imageUrl'] ?? '';
    if (raw is List) return raw.map((e) => e.toString()).where((s) => s.isNotEmpty).toList();
    return raw.toString().split(',').where((s) => s.trim().isNotEmpty).toList();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.posts.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Icon(Icons.star, color: widget.accentColor, size: 20),
              const SizedBox(width: 6),
              Text(
                'Featured',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: widget.accentColor),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 200,
          child: PageView.builder(
            controller: _pageController,
            onPageChanged: (index) => setState(() => _currentPage = index),
            itemCount: widget.posts.length,
            itemBuilder: (context, index) {
              final post = widget.posts[index];
              final imageUrls = _parseImageUrls(post);

              return GestureDetector(
                onTap: () => widget.onPostTap(post),
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(color: Colors.black.withOpacity(0.1), blurRadius: 8, offset: const Offset(0, 4)),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _AutoSlideImages(imageUrls: imageUrls),
                        // Gradient overlay
                        Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.transparent,
                                Colors.black.withOpacity(0.7),
                              ],
                              stops: const [0.4, 1.0],
                            ),
                          ),
                        ),
                        // Featured badge
                        Positioned(
                          top: 10,
                          left: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: widget.accentColor,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.star, color: Colors.white, size: 14),
                                SizedBox(width: 4),
                                Text('Featured', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ),
                        ),
                        // Price badge
                        if (post['price'] != null)
                          Positioned(
                            top: 10,
                            right: 10,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(20),
                                boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.2), blurRadius: 4)],
                              ),
                              child: Text(
                                '₹${post['price']}',
                                style: TextStyle(color: widget.accentColor, fontSize: 14, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        // Title + Location
                        Positioned(
                          bottom: 12,
                          left: 14,
                          right: 14,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                post['title'] ?? post['name'] ?? post['serviceName'] ?? '',
                                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (post['location'] != null) ...[
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    const Icon(Icons.location_on, color: Colors.white70, size: 14),
                                    const SizedBox(width: 3),
                                    Expanded(
                                      child: Text(
                                        post['location'] ?? '',
                                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        // Dot indicators
        if (widget.posts.length > 1) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(widget.posts.length, (index) {
              return Container(
                width: _currentPage == index ? 16 : 6,
                height: 6,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  color: _currentPage == index ? widget.accentColor : Colors.grey[350],
                  borderRadius: BorderRadius.circular(3),
                ),
              );
            }),
          ),
        ],
        const SizedBox(height: 8),
      ],
    );
  }
}

// A post can mix a real photo with wide flyer/poster graphics. The list card
// thumbnail should show an actual photo (portrait/square) rather than
// whichever image happens to be uploaded first - so this probes each image's
// natural aspect ratio and swaps to the first portrait-ish one found.
class _SmartThumbnail extends StatefulWidget {
  final List<String> imageUrls;
  final double width;
  final IconData icon;
  final Color accentColor;

  const _SmartThumbnail({
    super.key,
    required this.imageUrls,
    required this.width,
    required this.icon,
    required this.accentColor,
  });

  @override
  State<_SmartThumbnail> createState() => _SmartThumbnailState();
}

class _SmartThumbnailState extends State<_SmartThumbnail> {
  late String _chosenUrl;

  /// Identifies which post the current pick belongs to. Flutter reuses a State object
  /// when the same widget type reappears at the same position with a different post, and
  /// initState does NOT run again - so without this the thumbnail kept showing the
  /// previous labourer's photo until you left the screen and came back.
  late List<String> _urlsForPick;

  @override
  void initState() {
    super.initState();
    _applyUrls();
  }

  @override
  void didUpdateWidget(covariant _SmartThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Same State, different post: recompute instead of keeping the old photo.
    if (!listEquals(oldWidget.imageUrls, widget.imageUrls)) {
      _applyUrls();
    }
  }

  void _applyUrls() {
    _urlsForPick = widget.imageUrls;
    _chosenUrl = widget.imageUrls.first;
    if (widget.imageUrls.length > 1) _pickBestPhoto(_urlsForPick);
  }

  Future<void> _pickBestPhoto(List<String> urls) async {
    for (final url in urls.take(4)) {
      final ratio = await _aspectRatio(url);
      if (!mounted) return;
      // The post may have changed while this lookup was in flight. Dropping the result
      // stops a late answer for the previous post overwriting the current photo.
      if (!identical(urls, _urlsForPick)) return;
      if (ratio != null && ratio <= 1.15 && url != _chosenUrl) {
        setState(() => _chosenUrl = url);
        return;
      }
    }
  }

  Future<double?> _aspectRatio(String url) {
    final completer = Completer<double?>();
    final stream = CachedNetworkImageProvider(url).resolve(const ImageConfiguration());
    late ImageStreamListener listener;
    listener = ImageStreamListener((info, _) {
      if (!completer.isCompleted) completer.complete(info.image.width / info.image.height);
      stream.removeListener(listener);
    }, onError: (error, stack) {
      if (!completer.isCompleted) completer.complete(null);
      stream.removeListener(listener);
    });
    stream.addListener(listener);
    return completer.future.timeout(const Duration(seconds: 4), onTimeout: () => null);
  }

  @override
  Widget build(BuildContext context) {
    return CachedNetworkImage(
      key: ValueKey(_chosenUrl),
      imageUrl: _chosenUrl,
      width: widget.width,
      fit: BoxFit.cover,
      placeholder: (context, url) => Container(
        width: widget.width,
        color: Colors.grey[200],
        child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
      ),
      errorWidget: (context, url, error) => Container(
        width: widget.width,
        color: widget.accentColor.withOpacity(0.08),
        child: Icon(widget.icon, size: 36, color: widget.accentColor),
      ),
    );
  }
}

// Auto-slides between a post's own photos (when it has more than one) inside
// a featured banner card - independent of the outer carousel, which slides
// between different featured posts.
class _AutoSlideImages extends StatefulWidget {
  final List<String> imageUrls;

  const _AutoSlideImages({required this.imageUrls});

  @override
  State<_AutoSlideImages> createState() => _AutoSlideImagesState();
}

class _AutoSlideImagesState extends State<_AutoSlideImages> {
  late final PageController _controller;
  int _index = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _controller = PageController();
    if (widget.imageUrls.length > 1) {
      _timer = Timer.periodic(const Duration(milliseconds: 2500), (_) {
        if (!_controller.hasClients) return;
        final next = (_index + 1) % widget.imageUrls.length;
        _controller.animateToPage(
          next,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeInOut,
        );
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.imageUrls.isEmpty) {
      return Container(
        color: Colors.grey[300],
        child: const Icon(Icons.image, size: 40, color: Colors.grey),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        PageView.builder(
          controller: _controller,
          onPageChanged: (i) => setState(() => _index = i),
          itemCount: widget.imageUrls.length,
          itemBuilder: (context, i) => CachedNetworkImage(
            imageUrl: ImageUrlHelper.getFullImageUrl(widget.imageUrls[i]),
            fit: BoxFit.cover,
            placeholder: (context, url) => Container(color: Colors.grey[300]),
            errorWidget: (context, url, error) => Container(
              color: Colors.grey[300],
              child: const Icon(Icons.image, size: 40, color: Colors.grey),
            ),
          ),
        ),
        if (widget.imageUrls.length > 1)
          Positioned(
            top: 10,
            left: 0,
            right: 0,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(widget.imageUrls.length, (i) {
                final active = _index == i;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  width: active ? 12 : 5,
                  height: 5,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(active ? 0.95 : 0.5),
                    borderRadius: BorderRadius.circular(3),
                  ),
                );
              }),
            ),
          ),
      ],
    );
  }
}
