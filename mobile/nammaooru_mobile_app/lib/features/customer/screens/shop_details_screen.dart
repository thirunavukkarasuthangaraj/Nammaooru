import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import '../../../services/shop_api_service.dart';
import '../../../services/voice_search_service.dart';
import '../../../shared/widgets/loading_widget.dart';
import '../../../shared/providers/cart_provider.dart';
import '../../../shared/providers/feature_config_provider.dart';
import '../../../shared/models/product_model.dart';
import '../../../core/theme/village_theme.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/localization/language_provider.dart';
import '../../../core/utils/helpers.dart';
import '../../../core/utils/image_url_helper.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../../core/config/api_config.dart';
import '../../../core/services/promo_code_service.dart';
import '../models/combo_model.dart';
import '../services/combo_service.dart';
import '../widgets/combo_banner_widget.dart';
import 'cart_screen.dart';
import 'food_order_screen.dart';
import '../models/food_order_models.dart';
import '../services/food_order_service.dart';
import 'shop_products_screen.dart';
import 'shop_website_screen.dart';
import 'package:showcaseview/showcaseview.dart';
import 'package:shared_preferences/shared_preferences.dart';


/// The size line under a product name: "1 kg", "500 g".
///
/// A food pack is sold with the unit "people" - a pack that feeds ten is size 10,
/// unit people - and reads "Serves 10 people" rather than "10.0 people".
String productSizeLabel(dynamic baseWeight, String baseUnit) {
  if (baseUnit.toLowerCase().trim() == 'people') {
    final n = double.tryParse(baseWeight.toString());
    if (n != null && n > 0) {
      final count = n == n.roundToDouble() ? n.toInt().toString() : n.toString();
      return n == 1 ? 'Serves 1 person' : 'Serves $count people';
    }
  }
  return '$baseWeight $baseUnit';
}

class ShopDetailsScreen extends StatefulWidget {
  final int shopId;
  final Map<String, dynamic>? shop;

  const ShopDetailsScreen({
    super.key,
    required this.shopId,
    this.shop,
  });

  @override
  State<ShopDetailsScreen> createState() => _ShopDetailsScreenState();
}

class _ShopDetailsScreenState extends State<ShopDetailsScreen> {
  final ShopApiService _shopApi = ShopApiService();
  final VoiceSearchService _voiceSearch = VoiceSearchService();
  final PromoCodeService _promoService = PromoCodeService();
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final PageController _couponPageController = PageController();

  Timer? _couponAutoSlideTimer;
  int _currentCouponPage = 0;

  Map<String, dynamic>? _shop;
  List<dynamic> _products = [];
  List<dynamic> _allProducts =
      []; // Store all products for client-side filtering
  List<dynamic> _categories = [];
  List<PromoCode> _promotions = []; // Store promotions from API
  List<CustomerCombo> _combos = []; // Store combos from API
  String? _selectedCategory;
  String? _selectedCategoryName; // Store category name for filtering
  // Subgroups per rail category (parent id -> children from the API's
  // parentId links). Selecting a subgroup chip narrows the parent's products;
  // null subgroup selection = "All" = parent's own + every subgroup's.
  Map<String, List<Map<String, dynamic>>> _subcategoriesByParent = {};
  String? _selectedSubcategoryId;
  String? _selectedSubcategoryName;
  // Home tab shows just the category grid (screen 1); tapping a category
  // switches to the product listing for it (screen 2), like a real navigation
  // even though it's implemented as one continuous screen.
  bool _showCategoryDetail = false;
  // Customer's chosen density for the category grid: 3 photos per row,
  // 2 (bigger photos), or a compact list. Kept in memory only - resets to
  // the 2-column default each time the shop screen is reopened.
  int _categoryColumns = 2; // 3, 2, or 0 for list view
  bool _isLoadingShop = false;
  // Starts true so the spinner shows from the first frame until the (slow)
  // products query returns — never a flash of "No Products Found"
  bool _isLoadingProducts = true;
  bool _isLoadingCategories = false;
  bool _isLoadingPromotions = false;
  bool _isVoiceSearching = false;
  bool _hasError = false;
  String? _errorMessage;

  // Marks where the pinned search/tabs bar starts, so tapping a tile in the
  // grouped category section above can scroll straight to the filtered
  // products instead of leaving the user to scroll manually.
  final GlobalKey _productsAnchorKey = GlobalKey();

  // Check if shop is currently open
  bool get _isShopOpen {
    if (_shop == null) return true; // Default to open if no data
    return _shop!['isOpenNow'] ?? _shop!['isActive'] ?? true;
  }

  @override
  void initState() {
    super.initState();
    _shop = widget.shop;
    // Opened from a list we already know which kind of shop this is; opened
    // by id alone (offer, notification) it is recorded once the details load.
    if (_shop != null) _recordVisit();
    // A shop listed as a link to its own website has no catalogue with us, so
    // none of the product, category or offer calls below apply.
    if (shopWebsiteUrl(_shop) != null) return;
    _loadShopDetails();
    _loadFoodMenu();
    _loadCategories();
    _loadProducts();
    _loadPromotions();
    _loadCombos();
    _searchController.addListener(_onSearchChanged);
    _startCouponAutoSlide();
  }

  @override
  void dispose() {
    _voiceSearch.stopListening();
    _searchController.dispose();
    _scrollController.dispose();
    _couponPageController.dispose();
    _couponAutoSlideTimer?.cancel();
    super.dispose();
  }

  void _startCouponAutoSlide() {
    _scheduleNextSlide();
  }

  void _scheduleNextSlide() {
    _couponAutoSlideTimer?.cancel();
    final totalItems = _combos.length + _promotions.length;
    if (totalItems == 0) return;

    // Determine duration: combos (30 sec) vs promos (10 sec)
    final isCombo = _currentCouponPage < _combos.length;
    final duration =
        isCombo ? const Duration(seconds: 30) : const Duration(seconds: 10);

    _couponAutoSlideTimer = Timer(duration, () {
      if (_couponPageController.hasClients && totalItems > 0) {
        final nextPage = (_currentCouponPage + 1) % totalItems;
        _couponPageController.animateToPage(
          nextPage,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeInOut,
        );
      }
    });
  }

  Future<void> _loadPromotions() async {
    setState(() {
      _isLoadingPromotions = true;
    });

    try {
      final promos = await _promoService.getActivePromotions(
        shopId: widget.shopId.toString(),
      );

      if (mounted) {
        setState(() {
          _promotions = promos;
          _isLoadingPromotions = false;
        });
      }
    } catch (e) {
      print('Error loading promotions: $e');
      if (mounted) {
        setState(() {
          _promotions = [];
          _isLoadingPromotions = false;
        });
      }
    }
  }

  Future<void> _loadCombos() async {
    try {
      final combos = await CustomerComboService.getActiveCombos(widget.shopId);
      if (mounted) {
        setState(() {
          _combos = combos;
        });
      }
    } catch (e) {
      print('Error loading combos: $e');
    }
  }

  Future<void> _loadCategories() async {
    setState(() {
      _isLoadingCategories = true;
    });

    try {
      final response = await _shopApi.getShopCategories(widget.shopId);

      if (mounted &&
          response['statusCode'] == '0000' &&
          response['data'] != null) {
        final categoryList = response['data'] as List;

        // Flat API list -> hierarchy: roots go in the rail/grid, subgroups go
        // in a chip bar under their parent. A subgroup whose parent has no
        // directly-assigned products still needs its parent visible, so
        // synthesize that entry from the subgroup's parentId/parentName.
        final roots = <Map<String, dynamic>>[];
        final rootIds = <String>{};
        final childrenByParent = <String, List<Map<String, dynamic>>>{};

        for (final raw in categoryList) {
          final cat = Map<String, dynamic>.from(raw as Map);
          final parentId = cat['parentId']?.toString();
          if (parentId == null || parentId.isEmpty) {
            roots.add(cat);
            rootIds.add(cat['id'].toString());
          } else {
            childrenByParent.putIfAbsent(parentId, () => []).add(cat);
          }
        }

        for (final entry in childrenByParent.entries) {
          if (!rootIds.contains(entry.key)) {
            final parentName =
                entry.value.first['parentName']?.toString() ?? 'Category';
            roots.add({
              'id': entry.key,
              'name': parentName,
              'displayName': parentName,
            });
            rootIds.add(entry.key);
          }
        }

        setState(() {
          _subcategoriesByParent = childrenByParent;
          // Add "All Items" as first category
          _categories = [
            {
              'id': null,
              'name': 'All Items',
              'displayName': 'All Items',
              'icon': 'shopping_cart',
              'imageUrl': null,
              'color': '#4CAF50',
            },
            ...roots,
          ];
          // Default to the maligai (essentials) category when the shop has
          // one; otherwise start on "All Items"
          Map<String, dynamic>? essentials;
          for (final c in roots) {
            if (_categoryPriority(c['name']?.toString()) == 0) {
              essentials = c;
              break;
            }
          }
          _selectedCategory = essentials?['id']?.toString();
          _selectedCategoryName = essentials?['name']?.toString();
          _selectedSubcategoryId = null;
          _selectedSubcategoryName = null;
          _isLoadingCategories = false;
        });
        // Re-filter in case products finished loading before categories
        _filterProducts();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingCategories = false;
        });
        // Continue with empty categories - not critical
      }
    }
  }

  bool _visitRecorded = false;

  /// One history row per time this screen is opened, marked with whether the
  /// customer was sent to the shop's own website.
  void _recordVisit() {
    if (_visitRecorded) return;
    _visitRecorded = true;
    _shopApi.recordShopVisit(
      widget.shopId,
      website: shopWebsiteUrl(_shop) != null,
    );
  }

  /// The shop's bulk food menu, when it offers one. Null hides the banner.
  FoodMenu? _foodMenu;

  /// Asks whether this shop takes bulk food orders. Any failure simply leaves
  /// the banner hidden: the shop's ordinary products must never depend on it.
  Future<void> _loadFoodMenu() async {
    try {
      final menu = await FoodOrderService().getMenu(widget.shopId);
      if (mounted && menu.hasAnything) setState(() => _foodMenu = menu);
    } catch (_) {}
  }

  Future<void> _loadShopDetails() async {
    if (_shop != null) {
      // Update cart provider with shop's free delivery threshold
      _updateCartFreeDelivery(_shop);
      return;
    }

    setState(() {
      _isLoadingShop = true;
      _hasError = false;
    });

    try {
      final response = await _shopApi.getShopById(widget.shopId);

      if (mounted &&
          response['statusCode'] == '0000' &&
          response['data'] != null) {
        setState(() {
          _shop = response['data'];
          _isLoadingShop = false;
        });
        _recordVisit();
        // Update cart provider with shop's free delivery threshold
        _updateCartFreeDelivery(_shop);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _hasError = true;
          _errorMessage = e.toString();
          _isLoadingShop = false;
        });
        Helpers.showSnackBar(context, 'Failed to load shop details',
            isError: true);
      }
    }
  }

  void _updateCartFreeDelivery(Map<String, dynamic>? shop) {
    if (shop == null) return;
    final freeDeliveryAbove = (shop['freeDeliveryAbove'] ?? 0).toDouble();
    // Defer to after the frame: this runs from the initState/load path while
    // the tree may still be building, and CartProvider.notifyListeners()
    // during build throws "setState() called during build".
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final cartProvider = Provider.of<CartProvider>(context, listen: false);
      if (freeDeliveryAbove > 0) {
        cartProvider.setFreeDeliveryAbove(freeDeliveryAbove);
      }
      // Set this as soon as shop data loads, not only on the specific
      // "Add" buttons that happen to call setShopStatus — several quick-add
      // buttons in this screen skip that call entirely, leaving
      // minOrderAmount null and checkout falling back to its ₹100 default.
      cartProvider.setShopStatus(
        isOpen: _isShopOpen,
        shopName: shop['name'],
        minOrderAmount: (shop['minOrderAmount'] as num?)?.toDouble(),
        onlinePaymentEnabled: shop['onlinePaymentEnabled'] as bool? ?? true,
      );
    });
  }

  // False while background pages are still streaming in — searches during
  // that window show a loader instead of a wrong "No Products Found"
  bool _catalogFullyLoaded = false;

  Future<void> _loadProducts() async {
    setState(() {
      _isLoadingProducts = true;
      _catalogFullyLoaded = false;
      _hasError = false;
    });

    try {
      final searchQuery = _searchController.text.trim();

      // Progressive load: fetch the first page fast so the screen renders in
      // ~1s, then pull the remaining pages in the background and append them.
      // All filtering stays client-side (backend category IDs don't match
      // product category IDs), so search/chips behave exactly as before.
      const pageSize = 150;
      final response = await _shopApi.getShopProducts(
        shopId: widget.shopId.toString(),
        page: 0,
        size: pageSize,
      );

      if (mounted &&
          response['statusCode'] == '0000' &&
          response['data'] != null) {
        final firstPage = response['data']['content'] ?? [];
        final totalPages =
            int.tryParse(response['data']['totalPages']?.toString() ?? '1') ??
                1;

        setState(() {
          _allProducts = List.of(firstPage);
          // Apply client-side filtering for both search and category
          _filterProducts();
          _isLoadingProducts = false;
        });

        // Fetch the FULL catalog in one background request (the same query
        // that always returned complete results) and REPLACE the list when it
        // arrives — idempotent, so a retry/second call can never duplicate.
        if (totalPages > 1) {
          try {
            final full = await _shopApi.getShopProducts(
              shopId: widget.shopId.toString(),
              page: 0,
              size: 2000,
            );
            if (!mounted) return;
            if (full['statusCode'] == '0000' && full['data'] != null) {
              final all = full['data']['content'] ?? [];
              if (all.length >= _allProducts.length) {
                setState(() {
                  _allProducts = List.of(all);
                });
              }
            }
          } catch (_) {
            // Keep the first page — screen stays usable with partial catalog
          }
        }
        if (mounted) {
          setState(() {
            _catalogFullyLoaded = true;
            _filterProducts();
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _hasError = true;
          _errorMessage = e.toString();
          _isLoadingProducts = false;
        });
        Helpers.showSnackBar(context, 'Failed to load products', isError: true);
      }
    }
  }

  void _filterProducts() {
    final searchQuery = _searchController.text.trim().toLowerCase();

    // Start with all products
    List<dynamic> filteredProducts = _allProducts;

    // Apply search filter if search query exists
    if (searchQuery.isNotEmpty) {
      filteredProducts = filteredProducts.where((product) {
        final productName =
            (product['displayName'] ?? product['customName'] ?? '')
                .toString()
                .toLowerCase();
        final productDescription =
            (product['displayDescription'] ?? '').toString().toLowerCase();
        return productName.contains(searchQuery) ||
            productDescription.contains(searchQuery);
      }).toList();
    }

    // Apply category filter if category is selected (and no search query)
    else if (_selectedCategoryName != null &&
        _selectedCategoryName!.isNotEmpty) {
      // Names this selection covers: a chosen subgroup narrows to just that
      // subgroup; otherwise the parent plus all its subgroups, so products
      // assigned to "Rice Bag" still show under "Rice".
      final Set<String> matchNames;
      if (_selectedSubcategoryName != null) {
        matchNames = {_selectedSubcategoryName!.toLowerCase()};
      } else {
        matchNames = {
          _selectedCategoryName!.toLowerCase(),
          ...(_subcategoriesByParent[_selectedCategory] ?? [])
              .map((sub) => (sub['name']?.toString() ?? '').toLowerCase()),
        };
      }
      filteredProducts = filteredProducts.where((product) {
        final productCategoryName = product['masterProduct']?['category']
                ?['name']
            ?.toString()
            .toLowerCase();
        return productCategoryName != null &&
            matchNames.contains(productCategoryName);
      }).toList();
    }

    // "All Items": daily-essential categories (maligai) come first instead of
    // the server's plain alphabetical order
    else {
      filteredProducts = List.of(filteredProducts)
        ..sort((a, b) {
          final pa = _categoryPriority(
              a['masterProduct']?['category']?['name']?.toString());
          final pb = _categoryPriority(
              b['masterProduct']?['category']?['name']?.toString());
          if (pa != pb) return pa - pb;
          final na = (a['displayName'] ?? '').toString().toLowerCase();
          final nb = (b['displayName'] ?? '').toString().toLowerCase();
          return na.compareTo(nb);
        });
    }

    setState(() {
      _products = filteredProducts;
    });
  }

  // Lower number = shown earlier in "All Items". Essentials (maligai) first,
  // occasional-use goods (electronics, medicine) last.
  int _categoryPriority(String? categoryName) {
    final c = (categoryName ?? '').toLowerCase();
    if (c.contains('maligai') ||
        c.contains('மளிகை') ||
        c.contains('grocery') ||
        c.contains('provision') ||
        c.contains('essential')) return 0;
    if (c.contains('vegetable') ||
        c.contains('fruit') ||
        c.contains('rice') ||
        c.contains('oil') ||
        c.contains('dairy') ||
        c.contains('milk') ||
        c.contains('egg')) return 1;
    if (c.contains('snack') ||
        c.contains('food') ||
        c.contains('beverage') ||
        c.contains('drink') ||
        c.contains('tea') ||
        c.contains('coffee')) return 2;
    if (c.contains('household') || c.contains('cleaning')) return 3;
    if (c.contains('medicine') || c.contains('health')) return 5;
    if (c.contains('electronic')) return 6;
    return 4; // anything else sits between household and medicine
  }

  void _onSearchChanged() {
    // Just filter the already loaded products
    _filterProducts();
  }

  // One-time tour: search → voice order → card/list toggle
  final GlobalKey _tourSearchKey = GlobalKey();
  final GlobalKey _tourVoiceKey = GlobalKey();
  final GlobalKey _tourCategoriesKey = GlobalKey();
  final GlobalKey _tourToggleKey = GlobalKey();
  final GlobalKey _tourAddKey = GlobalKey();
  bool _shopTourChecked = false;
  BuildContext? _shopShowcaseCtx;

  Future<void> _startShopTourIfNeeded(BuildContext showcaseCtx) async {
    _shopShowcaseCtx = showcaseCtx;
    if (_shopTourChecked) return;
    _shopTourChecked = true;
    final prefs = await SharedPreferences.getInstance();
    final shown = prefs.getBool('shop_screen_tour_shown') ?? false;
    if (shown || !mounted) return;
    await prefs.setBool('shop_screen_tour_shown', true);
    // Wait until the first products are on screen so the ADD button step has
    // a target; give up waiting after ~6s and run the tour without it
    int attempts = 0;
    Timer.periodic(const Duration(milliseconds: 800), (timer) {
      attempts++;
      // A shop opened without its details (offer, notification) can turn out
      // to be a website shop once they load; the tour's widgets are gone then.
      if (!mounted ||
          _shopShowcaseCtx == null ||
          shopWebsiteUrl(_shop) != null) {
        timer.cancel();
        return;
      }
      final addReady =
          !_isLoadingProducts && _products.isNotEmpty && !_isListView;
      if (addReady || attempts >= 8) {
        timer.cancel();
        if (!mounted) return;
        // Never draw the tour over another screen
        if (ModalRoute.of(context)?.isCurrent != true) return;
        ShowCaseWidget.of(_shopShowcaseCtx!).startShowCase([
          _tourSearchKey,
          _tourVoiceKey,
          if (_categories.isNotEmpty) _tourCategoriesKey,
          _tourToggleKey,
          if (addReady) _tourAddKey,
        ]);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;

    // Every way into a shop (list, home, offers, notifications, deep links)
    // lands here, so this one check sends all of them to the shop's own
    // website when it has one.
    final websiteUrl = shopWebsiteUrl(_shop);
    if (websiteUrl != null) {
      return ShopWebsiteScreen(
        url: websiteUrl,
        shopName: _shop?['name']?.toString() ?? 'Shop',
      );
    }

    return ShowCaseWidget(
      builder: (showcaseCtx) {
        WidgetsBinding.instance
            .addPostFrameCallback((_) => _startShopTourIfNeeded(showcaseCtx));
        // System/browser back from the product list returns to the category
        // grid (screen 1) instead of leaving the shop - mirrors the toolbar
        // back arrow's behavior.
        return WillPopScope(
          onWillPop: () async {
            if (_showCategoryDetail) {
              setState(() => _showCategoryDetail = false);
              return false;
            }
            return true;
          },
          child: Scaffold(
            backgroundColor: isDarkMode ? Colors.black : Colors.white,
            body: _isLoadingShop
                ? const Center(child: LoadingWidget())
                : _hasError
                    ? _buildErrorState()
                    : Column(
                        children: [
                          // Toolbar/AppBar area
                          Container(
                            height: 64,
                            color: VillageTheme.primaryGreen,
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Row(
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.arrow_back,
                                      color: Colors.white, size: 24),
                                  onPressed: () {
                                    if (_showCategoryDetail) {
                                      setState(
                                          () => _showCategoryDetail = false);
                                      return;
                                    }
                                    // Leaving mid-tour lets the showcase overlay
                                    // try to find a target that's no longer in the
                                    // tree ("inactive element" crash) — dismiss
                                    // first.
                                    try {
                                      ShowCaseWidget.of(context).dismiss();
                                    } catch (_) {}
                                    if (context.canPop()) {
                                      context.pop();
                                    } else if (Navigator.of(context).canPop()) {
                                      Navigator.of(context).pop();
                                    }
                                  },
                                  tooltip: 'Back',
                                ),
                                Expanded(
                                  child: Text(
                                    _showCategoryDetail
                                        ? (_selectedCategoryName ??
                                            _shop?['name']?.toString() ??
                                            'Products')
                                        : _shop?['name']?.toString() ?? 'Shop',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 20,
                                      fontWeight: FontWeight.bold,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],
                            ),
                          ),
                          // Content area below toolbar
                          Expanded(
                            child: _buildShopDetailsContent(),
                          ),
                        ],
                      ),
            floatingActionButton: Consumer<CartProvider>(
              builder: (context, cartProvider, child) {
                if (cartProvider.isEmpty) return const SizedBox.shrink();
                return Container(
                  margin: const EdgeInsets.only(bottom: 16),
                  child: Material(
                    elevation: 8,
                    borderRadius: BorderRadius.circular(28),
                    child: InkWell(
                      onTap: () {
                        context.push('/customer/cart');
                      },
                      borderRadius: BorderRadius.circular(28),
                      child: Container(
                        height: 56,
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              VillageTheme.primaryGreen,
                              VillageTheme.primaryGreen.withBlue(150),
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(28),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                const Icon(
                                  Icons.shopping_cart,
                                  color: Colors.white,
                                  size: 24,
                                ),
                                Positioned(
                                  right: -8,
                                  top: -8,
                                  child: Container(
                                    padding: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      color: Colors.red,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Colors.white,
                                        width: 2,
                                      ),
                                    ),
                                    constraints: const BoxConstraints(
                                      minWidth: 20,
                                      minHeight: 20,
                                    ),
                                    child: Text(
                                      '${cartProvider.productCount}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(width: 12),
                            Text(
                              'View Cart',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.25),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '₹${cartProvider.total.toStringAsFixed(0)}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            floatingActionButtonLocation: const _RightFloatingButtonLocation(),
          ),
        );
      },
    );
  }

  // "All Items" first, then essentials (maligai) before the rest - shared by
  // the sidebar so its order matches what shoppers expect.
  List<dynamic> _sortedCategoriesForBrowse() {
    return List<dynamic>.of(_categories)
      ..sort((a, b) {
        final aAll = a['id'] == null ? 0 : 1;
        final bAll = b['id'] == null ? 0 : 1;
        if (aAll != bAll) return aAll - bAll;
        return _categoryPriority(a['name']?.toString()) -
            _categoryPriority(b['name']?.toString());
      });
  }

  void _selectCategory(String? categoryId, String? categoryName,
      {bool scrollToProducts = false}) {
    setState(() {
      _selectedCategory = categoryId;
      _selectedCategoryName = categoryId == null ? null : categoryName;
      _selectedSubcategoryId = null;
      _selectedSubcategoryName = null;
      _filterProducts();
    });
    if (scrollToProducts) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final anchorContext = _productsAnchorKey.currentContext;
        if (anchorContext != null) {
          Scrollable.ensureVisible(
            anchorContext,
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  // A pleasant rotating palette for category tiles that have no shop-uploaded
  // photo - keeps the grid from looking like one flat wall of grey squares
  // without needing a large keyword-to-icon lookup table.
  static const List<Color> _tilePalette = [
    Color(0xFFEF6C00),
    Color(0xFF43A047),
    Color(0xFF1E88E5),
    Color(0xFFD81B60),
    Color(0xFF00897B),
    Color(0xFF8E24AA),
    Color(0xFF6D4C41),
    Color(0xFF546E7A),
  ];

  // DB category names arrive in mixed shouting-case ("DRY FRUITS", "Grocery",
  // "VEGETABLES") - normalize to Title Case so the rail reads as one set.
  // Tamil labels are left untouched.
  String _titleCaseLabel(String value) {
    if (value.trim().isEmpty) return value;
    return value
        .split(' ')
        .map((word) => word.isEmpty
            ? word
            : word.length == 1
                ? word.toUpperCase()
                : '${word[0].toUpperCase()}${word.substring(1).toLowerCase()}')
        .join(' ');
  }

  // Left rail of category tiles with images (like the reference design) -
  // the shopper can switch categories without going back; the selected one
  // gets a white background and green edge, and its name becomes the
  // toolbar title.
  Widget _buildCategoryRail() {
    final lang = Provider.of<LanguageProvider>(context);
    final isTamil = lang.currentLanguage == 'ta';

    if (_isLoadingCategories) {
      return const SizedBox(
        width: 72,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    if (_categories.isEmpty) {
      return const SizedBox.shrink();
    }

    final sortedCategories = _sortedCategoriesForBrowse();

    return Showcase(
      key: _tourCategoriesKey,
      title: lang.getText('Categories', 'வகைகள்'),
      description: lang.getText(
          'Tap a category to see only those products. Maligai opens first.',
          'ஒரு வகையைத் தட்டினால் அந்தப் பொருட்கள் மட்டும் தெரியும். மளிகை முதலில் திறக்கும்.'),
      tooltipBackgroundColor: Colors.white,
      textColor: Colors.grey.shade800,
      titleTextStyle: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.bold,
        color: VillageTheme.primaryGreen,
      ),
      descTextStyle: const TextStyle(fontSize: 12, height: 1.5),
      child: SizedBox(
        width: 72,
        child: DecoratedBox(
          decoration: const BoxDecoration(color: Color(0xFFF7F8F7)),
          child: ListView.builder(
            padding: const EdgeInsets.only(top: 8, bottom: 90),
            itemCount: sortedCategories.length,
            itemBuilder: (context, index) {
              final category = sortedCategories[index] as Map<String, dynamic>;
              final categoryId = category['id']?.toString();
              final categoryName = category['name']?.toString();
              final isSelected = _selectedCategory == categoryId;
              final englishName = _titleCaseLabel(
                  category['displayName']?.toString() ??
                      categoryName ??
                      'Category');
              final tamilName = category['displayNameTamil']?.toString();
              final displayName =
                  isTamil && tamilName != null && tamilName.isNotEmpty
                      ? tamilName
                      : englishName;
              final imageUrl = category['imageUrl']?.toString();
              final hasImage = imageUrl != null && imageUrl.trim().isNotEmpty;

              return GestureDetector(
                onTap: () => _selectCategory(categoryId, categoryName),
                child: Container(
                  margin:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  // Single highlight only: the image tile carries the green
                  // border, so the wrapper stays a plain soft card - no
                  // double ring around the selected item.
                  decoration: BoxDecoration(
                    color: isSelected ? Colors.white : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F4F2),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSelected
                                ? VillageTheme.primaryGreen
                                : const Color(0xFFE2E7E4),
                            width: isSelected ? 2 : 1,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(11),
                          child: hasImage
                              ? Image.network(
                                  ImageUrlHelper.getFullImageUrl(imageUrl),
                                  fit: BoxFit.cover,
                                  errorBuilder: (context, error, stackTrace) =>
                                      _buildRailImageFallback(
                                          category, isSelected),
                                )
                              : _buildRailImageFallback(category, isSelected),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Text(
                          displayName,
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight:
                                isSelected ? FontWeight.w700 : FontWeight.w600,
                            color: isSelected
                                ? VillageTheme.primaryGreen
                                : const Color(0xFF41473F),
                            height: 1.15,
                          ),
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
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
    );
  }

  Widget _buildRailImageFallback(
      Map<String, dynamic> category, bool isSelected) {
    return ColoredBox(
      color: isSelected ? const Color(0xFFE8F5E9) : const Color(0xFFF1F4F2),
      child: Center(
        child: Icon(
          category['id'] == null
              ? Icons.storefront_rounded
              : Icons.category_rounded,
          size: 26,
          color: isSelected ? VillageTheme.primaryGreen : Colors.grey[500],
        ),
      ),
    );
  }

  // Horizontal subgroup chips for the selected category (All | Rice Bag |
  // Millets ...) - only rendered when the category actually has subgroups.
  Widget _buildSubcategoryChipRow() {
    final subs = _subcategoriesByParent[_selectedCategory];
    if (subs == null || subs.isEmpty) return const SizedBox.shrink();

    final lang = Provider.of<LanguageProvider>(context);
    final isTamil = lang.currentLanguage == 'ta';

    final chips = <Map<String, String?>>[
      {'id': null, 'name': null, 'label': isTamil ? 'அனைத்தும்' : 'All'},
      ...subs.map((sub) {
        final english = _titleCaseLabel(
            sub['displayName']?.toString() ?? sub['name']?.toString() ?? '');
        final tamil = sub['displayNameTamil']?.toString();
        return {
          'id': sub['id']?.toString(),
          'name': sub['name']?.toString(),
          'label':
              isTamil && tamil != null && tamil.isNotEmpty ? tamil : english,
        };
      }),
    ];

    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        itemCount: chips.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final chip = chips[index];
          final isSelected = _selectedSubcategoryId == chip['id'];
          return GestureDetector(
            onTap: () {
              setState(() {
                _selectedSubcategoryId = chip['id'];
                _selectedSubcategoryName = chip['name'];
                _filterProducts();
              });
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isSelected
                    ? VillageTheme.primaryGreen
                    : const Color(0xFFF1F4F2),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(
                  color: isSelected
                      ? VillageTheme.primaryGreen
                      : const Color(0xFFE2E7E4),
                ),
              ),
              child: Text(
                chip['label'] ?? '',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: isSelected ? Colors.white : const Color(0xFF41473F),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text('😞', style: TextStyle(fontSize: 60)),
            const SizedBox(height: 16),
            const Text(
              'Oops! Something went wrong',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Color(0xFF424242),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _errorMessage ?? 'Failed to load shop details',
              style: TextStyle(
                fontSize: 16,
                color: Colors.grey[600],
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () {
                _loadShopDetails();
                _loadProducts();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: VillageTheme.primaryGreen,
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              ),
              child: const Text('Try Again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildShopDetails() {
    if (_shop == null) {
      return const Center(child: LoadingWidget());
    }

    final shopName = _shop!['name']?.toString() ?? 'Shop';
    final businessType = _shop!['businessType']?.toString() ?? 'Store';
    final rating =
        double.tryParse(_shop!['averageRating']?.toString() ?? '0.0') ?? 0.0;
    final isActive = _shop!['isActive'] ?? true;
    final address = _shop!['addressLine1']?.toString() ?? '';
    final city = _shop!['city']?.toString() ?? '';
    final fullAddress = city.isNotEmpty ? '$address, $city' : address;
    final minOrder = _shop!['minOrderAmount']?.toString() ?? '';
    final deliveryFee = _shop!['deliveryFee']?.toString() ?? '';

    return CustomScrollView(
      controller: _scrollController,
      slivers: [
        _buildSliverAppBar(shopName, businessType, rating, isActive),
        // Address info removed as requested
        // SliverToBoxAdapter(child: _buildShopInfo(fullAddress, minOrder, deliveryFee)),
        SliverToBoxAdapter(child: _buildSearchBar()),
        _buildProductGrid(),
      ],
    );
  }

  Widget _buildShopDetailsContent() {
    if (_shop == null) {
      return const Center(child: LoadingWidget());
    }
    return _showCategoryDetail
        ? _buildCategoryProductsView()
        : _buildCategoryBrowseView();
  }

  // Screen 1: the shop's home tab - active offers and the category grid.
  // No product list here, so search is hidden on this screen (it has
  // nowhere to show results) and comes back once the shopper is in a
  // category's product view.
  Widget _buildCategoryBrowseView() {
    return CustomScrollView(
      key: const PageStorageKey('shop-browse'),
      controller: _scrollController,
      slivers: [
        if (!_isShopOpen) SliverToBoxAdapter(child: _buildShopClosedBanner()),
        if (_offersFoodOrders)
          SliverToBoxAdapter(child: _buildFoodOrderBanner()),
        SliverToBoxAdapter(child: _buildUnifiedOffersCarousel()),
        SliverToBoxAdapter(child: _buildCategoryGridHeader()),
        _buildCategoryGridSliver(),
        // Extra clearance so the last grid row can scroll clear of the
        // floating "View Cart" pill instead of sitting permanently under it.
        const SliverToBoxAdapter(child: SizedBox(height: 90)),
      ],
    );
  }

  bool get _offersFoodOrders => _foodMenu != null;

  Widget _buildFoodOrderBanner() {
    final isTamil =
        Provider.of<LanguageProvider>(context).currentLanguage == 'ta';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => FoodOrderScreen(
                shopId: widget.shopId,
                shopName: _shop?['name']?.toString() ?? 'Shop',
                initialMenu: _foodMenu,
              ),
            ),
          ),
          child: Ink(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF14532D), Color(0xFF2E9B57)],
              ),
            ),
            child: Row(
              children: [
                const Text('🍛', style: TextStyle(fontSize: 38)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isTamil
                            ? 'உணவு ஆர்டர் செய்யுங்கள்'
                            : 'Order food',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        isTamil
                            ? '10 பேர் பேக் முதல் 500 பேர் விருந்து வரை · சைவம்'
                            : 'Packs for 10 people to a feast for 500 · Pure veg',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12.5,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.arrow_forward_rounded,
                      size: 18, color: Color(0xFF14532D)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Screen 2: products for whichever category was tapped - category rail with
  // images down the left (so the shopper can still switch categories without
  // going back), subgroup chips across the top, and the product grid.
  Widget _buildCategoryProductsView() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildCategoryRail(),
        const VerticalDivider(width: 1, thickness: 1, color: Color(0xFFE6E9E7)),
        Expanded(
          child: CustomScrollView(
            key: const PageStorageKey('shop-category-products'),
            controller: _scrollController,
            slivers: [
              SliverAppBar(
                pinned: true,
                primary: false,
                automaticallyImplyLeading: false,
                elevation: 0,
                scrolledUnderElevation: 0,
                backgroundColor: Theme.of(context).brightness == Brightness.dark
                    ? Colors.black
                    : Colors.white,
                toolbarHeight: 72,
                titleSpacing: 0,
                title: _buildSearchBar(),
              ),
              if (_selectedCategory != null &&
                  (_subcategoriesByParent[_selectedCategory]?.isNotEmpty ??
                      false))
                SliverAppBar(
                  pinned: true,
                  primary: false,
                  automaticallyImplyLeading: false,
                  elevation: 0,
                  scrolledUnderElevation: 0,
                  backgroundColor:
                      Theme.of(context).brightness == Brightness.dark
                          ? Colors.black
                          : Colors.white,
                  toolbarHeight: 36,
                  titleSpacing: 0,
                  title: _buildSubcategoryChipRow(),
                ),
              SliverToBoxAdapter(child: _buildBrowseFilterRow()),
              _buildProductGrid(),
            ],
          ),
        ),
      ],
    );
  }

  // Hero banner for the shop's best active offer - a promo code takes
  // priority (it's the shop's deliberate headline offer); if there isn't
  // one, falls back to the top combo so the banner never sits empty just
  // because the owner used combos instead of promo codes.
  Widget _buildHeroOfferBanner() {
    final promo = _promotions.isNotEmpty ? _promotions.first : null;
    final combo = _combos.isNotEmpty ? _combos.first : null;
    if (promo == null && combo == null) return const SizedBox.shrink();
    final lang = Provider.of<LanguageProvider>(context);

    final String title;
    final String? subtitle;
    final String discountLabel;
    final bool isLimited;
    if (promo != null) {
      title = promo.title;
      subtitle = promo.description;
      final isPercentage = promo.type.toUpperCase() == 'PERCENTAGE';
      discountLabel = isPercentage
          ? 'Up to ${promo.discountValue.toStringAsFixed(0)}% OFF'
          : '₹${promo.discountValue.toStringAsFixed(0)} OFF';
      isLimited = (promo.usageLimitPerCustomer ?? 0) > 0;
    } else {
      title = combo!.displayName;
      subtitle =
          combo.displayDescription.isNotEmpty ? combo.displayDescription : null;
      discountLabel = combo.discountPercentage > 0
          ? 'Up to ${combo.discountPercentage.toStringAsFixed(0)}% OFF'
          : 'Save ₹${combo.savings.toStringAsFixed(0)}';
      isLimited = combo.endDate.difference(DateTime.now()).inDays <= 3;
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFFB45309), Color(0xFF7C2D12)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              right: -12,
              top: -12,
              child: Icon(Icons.shopping_basket_rounded,
                  size: 90, color: Colors.white.withOpacity(0.12)),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.local_fire_department,
                        color: Colors.amberAccent, size: 16),
                    const SizedBox(width: 6),
                    Text(
                      lang.getText("Today's Special", 'இன்றைய சிறப்பு சலுகை'),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null && subtitle.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        discountLabel,
                        style: const TextStyle(
                          color: Color(0xFF7C2D12),
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (isLimited)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.25),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Text(
                          'LIMITED',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 11,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // Section header above the category photo grid: title, live aisle count,
  // and a short explainer line - mirrors the shop's grocery-aisle framing.
  Widget _buildCategoryGridHeader() {
    // Previously this returned nothing at all while loading, so on a slow
    // connection the screen showed just the banner with a big blank gap
    // below it for as long as the categories call took - looking frozen
    // instead of working. A spinner at least proves something is happening.
    if (_isLoadingCategories) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(
            child: CircularProgressIndicator(
                strokeWidth: 2, color: Color(0xFF2E7D32))),
      );
    }
    if (_categories.isEmpty) {
      return const SizedBox.shrink();
    }
    final lang = Provider.of<LanguageProvider>(context);
    final aisleCount = _browsableCategories().length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 6,
              children: [
                Text(
                  lang.getText('Shop by Category', 'பொருட்களின் வகைகள்'),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF212121),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: VillageTheme.primaryGreen.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$aisleCount ${lang.getText('Aisles', 'வகைகள்')}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: VillageTheme.primaryGreen,
                    ),
                  ),
                ),
              ],
            ),
          ),
          _buildCategoryViewToggle(),
        ],
      ),
    );
  }

  // Lets the customer pick how the category grid is shown: 3-per-row photos,
  // 2-per-row (bigger photos), or a compact list.
  Widget _buildCategoryViewToggle() {
    Widget button(IconData icon, int value) {
      final selected = _categoryColumns == value;
      return InkWell(
        onTap: () => setState(() => _categoryColumns = value),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: selected ? VillageTheme.primaryGreen : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon,
              size: 18,
              color: selected ? Colors.white : Colors.grey.shade600),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xFFF3F8F1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE5EBE4)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        button(Icons.grid_on_rounded, 4),
        button(Icons.grid_view_rounded, 3),
        button(Icons.apps_rounded, 2),
        button(Icons.view_list_rounded, 0),
      ]),
    );
  }

  // Real categories only - the synthetic "All Items" entry has no photo and
  // stays reachable via the tab row lower down instead.
  List<dynamic> _browsableCategories() {
    final categories = _categories
        .where(
            (c) => (c['name']?.toString() ?? '').toLowerCase() != 'all items')
        .toList();
    return [
      ...categories.where(
          (c) => _categoryPriority(c['name']?.toString()) == 0),
      ...categories.where(
          (c) => _categoryPriority(c['name']?.toString()) != 0),
    ];
  }

  // 2-column photo grid of aisles, replacing the old slim icon strip so each
  // category reads as a real destination (photo + name) rather than a tiny
  // icon you have to guess at.
  Widget _buildCategoryGridSliver() {
    if (_isLoadingCategories || _categories.isEmpty) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    final categories = _browsableCategories();
    if (categories.isEmpty) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }

    // Keying each layout by its column mode forces Flutter to build a fresh
    // sliver subtree on every toggle tap instead of trying to reuse/diff the
    // previous grid's RenderObject against a different crossAxisCount - that
    // mismatch was why switching views sometimes needed a second or third
    // tap before it actually rendered.
    if (_categoryColumns == 0) {
      return SliverPadding(
        key: const ValueKey('category-view-list'),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        sliver: SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, index) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _buildCategoryListTile(categories[index]),
            ),
            childCount: categories.length,
          ),
        ),
      );
    }

    final columns = _categoryColumns;
    final imageHeight = switch (columns) { 4 => 56.0, 3 => 78.0, _ => 118.0 };
    final fontSize = switch (columns) { 4 => 10.0, 3 => 12.0, _ => 14.0 };
    final baseExtent = switch (columns) { 4 => 84.0, 3 => 108.0, _ => 150.0 };

    return SliverPadding(
      key: ValueKey('category-view-grid-$columns'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: columns == 4 ? 8 : 12,
          crossAxisSpacing: columns == 4 ? 8 : 12,
          mainAxisExtent: baseExtent +
              MediaQuery.textScalerOf(context).scale(fontSize) * 2.6,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, index) => _buildCategoryGridCard(
            categories[index],
            imageHeight: imageHeight,
            fontSize: fontSize,
          ),
          childCount: categories.length,
        ),
      ),
    );
  }

  // Compact horizontal row used by the list-view toggle: small square
  // thumbnail, name, chevron - one category per line instead of a grid tile.
  Widget _buildCategoryListTile(Map<String, dynamic> category) {
    final lang = Provider.of<LanguageProvider>(context);
    final categoryName = category['name']?.toString() ?? '';
    final tamilName = (category['displayNameTamil'] ?? category['nameTamil'])
        ?.toString()
        .trim();
    final englishName =
        _titleCaseLabel(category['displayName']?.toString() ?? categoryName);
    final name = lang.currentLanguage == 'ta' &&
            tamilName != null &&
            tamilName.isNotEmpty
        ? tamilName
        : englishName;
    final imageUrl = category['imageUrl']?.toString();
    final categoryId = category['id']?.toString();
    final selected = _selectedCategory == categoryId;
    final icon = _categoryIcon('$categoryName $englishName');
    final fallback = Icon(icon, color: VillageTheme.primaryGreen, size: 24);

    return Material(
      color: selected ? const Color(0xFFEAF6E9) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
            color:
                selected ? VillageTheme.primaryGreen : const Color(0xFFE5EBE4)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          _selectCategory(categoryId, categoryName);
          setState(() => _showCategoryDetail = true);
        },
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            Container(
              height: 48,
              width: 48,
              decoration: BoxDecoration(
                  color: const Color(0xFFF3F8F1),
                  borderRadius: BorderRadius.circular(10)),
              clipBehavior: Clip.antiAlias,
              child: imageUrl != null && imageUrl.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: ImageUrlHelper.getFullImageUrl(imageUrl),
                      width: double.infinity,
                      height: double.infinity,
                      // contain, not cover - these photos have labels baked
                      // in at unpredictable positions that cover would crop.
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.medium,
                      placeholder: (_, __) => const SizedBox.shrink(),
                      errorWidget: (_, __, ___) => fallback,
                    )
                  : fallback,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF212121))),
            ),
            Icon(Icons.chevron_right, color: Colors.grey.shade400),
          ]),
        ),
      ),
    );
  }

  IconData _categoryIcon(String name) {
    final key = name.toLowerCase();
    const icons = <String, IconData>{
      'ghee': Icons.water_drop_outlined,
      'oil': Icons.water_drop_outlined,
      'ready': Icons.microwave_outlined,
      'bakery': Icons.bakery_dining_outlined,
      'bread': Icons.bakery_dining_outlined,
      'baby': Icons.child_care_outlined,
      'rice': Icons.rice_bowl_outlined,
      'biryani': Icons.rice_bowl_outlined,
      'tiffin': Icons.breakfast_dining_outlined,
      'chicken': Icons.kebab_dining_outlined,
      'meat': Icons.restaurant_outlined,
      'mutton': Icons.restaurant_outlined,
      'fish': Icons.set_meal_outlined,
      'vegetable': Icons.eco_outlined,
      'fruit': Icons.spa_outlined,
      'milk': Icons.local_drink_outlined,
      'dairy': Icons.local_drink_outlined,
      'drink': Icons.local_cafe_outlined,
      'beverage': Icons.local_cafe_outlined,
      'chocolate': Icons.cookie_outlined,
      'snack': Icons.cookie_outlined,
      'sweet': Icons.cake_outlined,
      'clean': Icons.cleaning_services_outlined,
      'care': Icons.face_retouching_natural,
      'spice': Icons.grain_outlined,
      'dal': Icons.grain_outlined,
      'pulse': Icons.grain_outlined,
      'flour': Icons.grain_outlined,
      'egg': Icons.egg_outlined,
      'tea': Icons.emoji_food_beverage_outlined,
      'coffee': Icons.coffee_outlined,
    };
    for (final entry in icons.entries) {
      if (key.contains(entry.key)) return entry.value;
    }
    return Icons.shopping_basket_outlined;
  }

  Widget _buildCategoryGridCard(
    Map<String, dynamic> category, {
    required double imageHeight,
    required double fontSize,
  }) {
    final lang = Provider.of<LanguageProvider>(context);
    final categoryName = category['name']?.toString() ?? '';
    final tamilName = (category['displayNameTamil'] ?? category['nameTamil'])
        ?.toString()
        .trim();
    final englishName =
        _titleCaseLabel(category['displayName']?.toString() ?? categoryName);
    final name = lang.currentLanguage == 'ta' &&
            tamilName != null &&
            tamilName.isNotEmpty
        ? tamilName
        : englishName;
    final imageUrl = category['imageUrl']?.toString();
    final categoryId = category['id']?.toString();
    final selected = _selectedCategory == categoryId;
    final icon = _categoryIcon('$categoryName $englishName');
    final fallback = Icon(icon,
        color: VillageTheme.primaryGreen,
        size: switch (imageHeight) { 56.0 => 20.0, 78.0 => 28.0, _ => 44.0 });
    return Material(
      color: selected ? const Color(0xFFEAF6E9) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
            color:
                selected ? VillageTheme.primaryGreen : const Color(0xFFE5EBE4)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          _selectCategory(categoryId, categoryName);
          setState(() => _showCategoryDetail = true);
        },
        child: Padding(
          padding: EdgeInsets.all(imageHeight == 56 ? 6 : 10),
          child: Column(children: [
            Container(
              height: imageHeight,
              width: double.infinity,
              decoration: BoxDecoration(
                  color: const Color(0xFFF3F8F1),
                  borderRadius: BorderRadius.circular(14)),
              clipBehavior: Clip.antiAlias,
              child: imageUrl != null && imageUrl.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: ImageUrlHelper.getFullImageUrl(imageUrl),
                      width: double.infinity,
                      height: double.infinity,
                      // Many category photos have their label baked into the
                      // image itself, at unpredictable positions - cover
                      // crops some of them (e.g. "Dry Fruits", "Dairy &
                      // Eggs") regardless of tile size. contain is the only
                      // fit that never cuts that text off.
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.medium,
                      // The backend takes ~0.5s just to start streaming each
                      // category photo (server-side, not a bandwidth issue -
                      // confirmed by curl showing the same latency for
                      // repeated direct requests). Caching to disk means that
                      // cost is only ever paid once per image per device,
                      // not on every visit to this shop.
                      placeholder: (_, __) => const SizedBox.shrink(),
                      errorWidget: (_, __, ___) => fallback,
                    )
                  : fallback,
            ),
            const SizedBox(height: 10),
            Expanded(
                child: Center(
                    child: Text(name,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: fontSize,
                            height: 1.3,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF212121))))),
          ]),
        ),
      ),
    );
  }

  // Lightweight row above the product grid: item count + grid/list toggle.
  Widget _buildBrowseFilterRow() {
    final count = _products.length;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      color: Colors.white,
      child: Row(
        children: [
          const Spacer(),
          if (!_isLoadingProducts)
            Text(
              '$count item${count == 1 ? '' : 's'}',
              style: TextStyle(fontSize: 12, color: Colors.grey[600]),
            ),
          const SizedBox(width: 10),
          Builder(builder: (context) {
            final lang = Provider.of<LanguageProvider>(context);
            return Showcase(
              key: _tourToggleKey,
              title: lang.getText('Card / List View', 'கார்டு / பட்டியல்'),
              description: lang.getText(
                  'Tap to switch how products are shown — big cards or a compact list.',
                  'பொருட்களை கார்டு அல்லது பட்டியல் வடிவில் மாற்றிப் பார்க்க தட்டவும்.'),
              tooltipBackgroundColor: Colors.white,
              textColor: Colors.grey.shade800,
              titleTextStyle: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: VillageTheme.primaryGreen,
              ),
              descTextStyle: const TextStyle(fontSize: 12, height: 1.5),
              onTargetClick: () => setState(() => _isListView = !_isListView),
              disposeOnTap: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _isListView = !_isListView),
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F2F4),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    _isListView
                        ? Icons.grid_view_rounded
                        : Icons.view_list_rounded,
                    size: 18,
                    color: const Color(0xFF424242),
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildAiOrderButton() {
    return GestureDetector(
      onTap: () {
        context.push('/customer/voice-assistant', extra: {
          'shopId': widget.shopId,
          'shopName': _shop?['name'] ?? _shop?['shopName'] ?? '',
        });
      },
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF4CAF50), Color(0xFF66BB6A)],
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            const Icon(Icons.assistant, color: Colors.white, size: 20),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Talk & Order / பேசி ஆர்டர் செய்',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600),
              ),
            ),
            const Icon(Icons.arrow_forward_ios,
                color: Colors.white70, size: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildShopClosedBanner() {
    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      // Soft amber notice — informative, not alarming (customers can still
      // browse and add to cart; only ordering is blocked).
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8E1),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.access_time, color: Colors.orange.shade800, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.loc?.translate('shop_closed') ?? 'Shop Closed',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Colors.orange.shade900,
                  ),
                ),
                const SizedBox(height: 2),
                // No longer "come back later": a closed shop can still take an order
                // for a delivery window the customer books at checkout.
                Text(
                  'Add what you need and choose a delivery time at checkout.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.orange.shade800,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildShopBanner() {
    // Get banner image from shop images
    final images = _shop?['images'] as List<dynamic>?;
    if (images == null || images.isEmpty) return const SizedBox.shrink();

    // Find banner image or primary image
    String? bannerUrl;
    for (final img in images) {
      final imageType = img['imageType']?.toString()?.toUpperCase();
      if (imageType == 'BANNER') {
        bannerUrl = img['imageUrl']?.toString();
        break;
      }
    }

    // If no banner, try to find primary image
    if (bannerUrl == null) {
      for (final img in images) {
        if (img['isPrimary'] == true) {
          bannerUrl = img['imageUrl']?.toString();
          break;
        }
      }
    }

    // If still no image, use first image
    if (bannerUrl == null && images.isNotEmpty) {
      bannerUrl = images.first['imageUrl']?.toString();
    }

    if (bannerUrl == null || bannerUrl.isEmpty) return const SizedBox.shrink();

    final fullUrl = ImageUrlHelper.getFullImageUrl(bannerUrl);
    print('🖼️ Shop banner URL: $fullUrl');

    // Use FutureBuilder-like approach with Image - wrap entire widget
    // so error state properly hides the container
    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 16, top: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.network(
          fullUrl,
          width: double.infinity,
          height: 120,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) {
            print('🖼️ Banner error: $error');
            // Return zero-height widget on error
            return const SizedBox(height: 0, width: 0);
          },
          loadingBuilder: (context, child, loadingProgress) {
            if (loadingProgress == null) return child;
            // Show loading skeleton with fixed height
            return Container(
              height: 120,
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.grey[200],
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    value: loadingProgress.expectedTotalBytes != null
                        ? loadingProgress.cumulativeBytesLoaded /
                            loadingProgress.expectedTotalBytes!
                        : null,
                    color: VillageTheme.primaryGreen,
                    strokeWidth: 2,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildFreeDeliveryBanner() {
    final freeDeliveryAbove = (_shop?['freeDeliveryAbove'] ?? 0).toDouble();
    if (freeDeliveryAbove <= 0) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF2E7D32),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.local_shipping, color: Colors.white, size: 18),
          const SizedBox(width: 8),
          Text(
            'Free Delivery above ₹${freeDeliveryAbove.toStringAsFixed(0)}',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSliverAppBar(
      String shopName, String businessType, double rating, bool isActive) {
    return SliverAppBar(
      expandedHeight: 70,
      pinned: true,
      backgroundColor: VillageTheme.primaryGreen,
      elevation: 4,
      automaticallyImplyLeading: true,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_ios, color: Colors.white, size: 22),
        onPressed: () => Navigator.of(context).pop(),
        tooltip: 'Back',
      ),
      title: Text(
        shopName,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 22,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
        ),
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.auto_awesome, color: Colors.white, size: 26),
          onPressed: () {
            context.push('/customer/smart-order', extra: {
              'shopId': widget.shopId,
              'shopName': _shop?['name'] ?? _shop?['shopName'] ?? '',
            });
          },
          tooltip: 'AI Order',
        ),
        IconButton(
          icon: const Icon(Icons.search, color: Colors.white, size: 28),
          onPressed: () {
            // Scroll to search bar
            _scrollController.animateTo(
              0,
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOut,
            );
          },
          tooltip: 'Search',
        ),
      ],
    );
  }

  Widget _buildShopInfo(String address, String minOrder, String deliveryFee) {
    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.1),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        children: [
          if (address.isNotEmpty)
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: VillageTheme.primaryGreen.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.location_on,
                      color: VillageTheme.primaryGreen, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    address,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF424242),
                    ),
                  ),
                ),
              ],
            ),
          if (address.isNotEmpty) const SizedBox(height: 12),
          Row(
            children: [
              if (minOrder.isNotEmpty)
                Expanded(
                  child: _buildInfoChip('🛍️', 'Min Order', '₹$minOrder'),
                ),
              if (minOrder.isNotEmpty && deliveryFee.isNotEmpty)
                const SizedBox(width: 12),
              if (deliveryFee.isNotEmpty)
                Expanded(
                  child: _buildInfoChip('🚚', 'Delivery', '₹$deliveryFee'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInfoChip(String emoji, String label, String value) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: VillageTheme.primaryGreen.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(emoji, style: const TextStyle(fontSize: 20)),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFF757575),
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: VillageTheme.primaryGreen,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    final lang = Provider.of<LanguageProvider>(context);
    return Showcase(
      key: _tourSearchKey,
      title: lang.getText('Search Products', 'பொருட்களைத் தேடுங்கள்'),
      description: lang.getText(
          'Type here to instantly find any product in this shop.',
          'இந்தக் கடையில் எந்தப் பொருளையும் இங்கே உடனே தேடலாம்.'),
      tooltipBackgroundColor: Colors.white,
      textColor: Colors.grey.shade800,
      titleTextStyle: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.bold,
        color: VillageTheme.primaryGreen,
      ),
      descTextStyle: const TextStyle(fontSize: 12, height: 1.5),
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        // White field with a hairline border, like the reference design.
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFC9CDD1)),
        ),
        child: TextField(
          controller: _searchController,
          decoration: InputDecoration(
            hintText: 'பொருட்களைத் தேடுங்கள்',
            hintStyle: TextStyle(color: Colors.grey[600]),
            prefixIcon: const Icon(Icons.search, color: Colors.grey),
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_searchController.text.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.clear, color: Colors.grey),
                    onPressed: () {
                      _searchController.clear();
                      _onSearchChanged();
                    },
                  ),
                Showcase(
                  key: _tourVoiceKey,
                  title: lang.getText('Voice Order', 'பேசி ஆர்டர்'),
                  description: lang.getText(
                      'Tap and just say what you need — the app finds and adds it.',
                      'தட்டி தேவையானதைச் சொல்லுங்கள் — ஆப் தேடிச் சேர்க்கும்.'),
                  tooltipBackgroundColor: Colors.white,
                  textColor: Colors.grey.shade800,
                  titleTextStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: VillageTheme.primaryGreen,
                  ),
                  descTextStyle: const TextStyle(fontSize: 12, height: 1.5),
                  child: Container(
                    margin: const EdgeInsets.only(right: 8),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFF4CAF50), Color(0xFF66BB6A)],
                      ),
                      shape: BoxShape.circle,
                    ),
                    child: IconButton(
                      icon: const Icon(Icons.assistant,
                          color: Colors.white, size: 20),
                      onPressed: () {
                        context.push('/customer/voice-assistant', extra: {
                          'shopId': widget.shopId,
                          'shopName':
                              _shop?['name'] ?? _shop?['shopName'] ?? '',
                        });
                      },
                      tooltip: 'Talk & Order',
                    ),
                  ),
                ),
              ],
            ),
            border: InputBorder.none,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          ),
        ),
      ),
    );
  }

  Widget _buildUnifiedOffersCarousel() {
    // Calculate total items: combos + promos
    final totalItems = _combos.length + _promotions.length;

    if (totalItems == 0) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.green[50],
                  borderRadius: BorderRadius.circular(8),
                ),
                child:
                    Icon(Icons.local_offer, color: Colors.green[700], size: 20),
              ),
              const SizedBox(width: 12),
              Text(
                'Special Offers',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.grey[800],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.green,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$totalItems',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
        // Unified carousel
        SizedBox(
          height: 200,
          child: PageView.builder(
            controller: _couponPageController,
            onPageChanged: (index) {
              setState(() {
                _currentCouponPage = index;
              });
              _scheduleNextSlide(); // Schedule next slide with appropriate duration
            },
            itemCount: totalItems,
            itemBuilder: (context, index) {
              // First show combos, then promos
              if (index < _combos.length) {
                return _buildComboCard(_combos[index]);
              } else {
                return _buildPromoCard(_promotions[index - _combos.length]);
              }
            },
          ),
        ),
        // Page indicators
        if (totalItems > 1)
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                totalItems,
                (index) => Container(
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: _currentCouponPage == index ? 16 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    color: _currentCouponPage == index
                        ? Colors.green[700]
                        : Colors.grey.withOpacity(0.3),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildComboCard(CustomerCombo combo) {
    return _ComboCardWithSlideshow(
      combo: combo,
      onTap: () => _showComboDetail(combo),
    );
  }

  Widget _buildPromoCard(PromoCode promo) {
    final code = promo.code;
    final discountType = promo.type;
    final discountValue = promo.discountValue;
    final minOrderAmount = promo.minimumOrderAmount ?? 0;

    String offerText;
    if (discountType == 'PERCENTAGE') {
      offerText = '${discountValue.toStringAsFixed(0)}% OFF';
    } else if (discountType == 'FIXED_AMOUNT') {
      offerText = '₹${discountValue.toStringAsFixed(0)} OFF';
    } else if (discountType == 'FREE_SHIPPING') {
      offerText = 'Free Delivery';
    } else {
      offerText = promo.description ?? 'Special Offer';
    }

    void copyCode() {
      Clipboard.setData(ClipboardData(text: code));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Code "$code" copied!'),
          backgroundColor: const Color(0xFF2E7D32),
          duration: const Duration(seconds: 2),
        ),
      );
    }

    final hasImage = promo.imageUrl != null && promo.imageUrl!.trim().isNotEmpty;

    // Same treatment as the Home screen: a fully-designed banner image reads
    // far better as the whole card than text over a gradient - and even the
    // no-image fallback now matches Home's green-gradient card instead of
    // this screen's old separate orange design.
    if (hasImage) {
      return GestureDetector(
        onTap: copyCode,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.1),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: CachedNetworkImage(
              imageUrl: ImageUrlHelper.getFullImageUrl(promo.imageUrl),
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              fadeInDuration: const Duration(milliseconds: 150),
              placeholder: (_, __) => Container(
                color: VillageTheme.primaryGreen.withOpacity(0.08),
                alignment: Alignment.center,
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2, color: VillageTheme.primaryGreen.withOpacity(0.5)),
                ),
              ),
              errorWidget: (_, __, ___) => const SizedBox(),
            ),
          ),
        ),
      );
    }

    return GestureDetector(
      onTap: copyCode,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              VillageTheme.primaryGreen,
              VillageTheme.primaryGreen.withOpacity(0.8),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: VillageTheme.primaryGreen.withOpacity(0.3),
              blurRadius: 8,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Stack(
          children: [
            Positioned(
              right: -20,
              top: -20,
              child: Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withOpacity(0.1)),
              ),
            ),
            Positioned(
              right: 30,
              bottom: -30,
              child: Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withOpacity(0.1)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(4)),
                              child: Text('OFFER', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: VillageTheme.primaryGreen)),
                            ),
                            const SizedBox(width: 8),
                            const Icon(Icons.local_offer, color: Colors.white, size: 16),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(offerText, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.white)),
                        const SizedBox(height: 2),
                        Text(
                          minOrderAmount > 0 ? 'Min. order ₹${minOrderAmount.toStringAsFixed(0)}' : 'No minimum order',
                          style: TextStyle(fontSize: 11, color: Colors.white.withOpacity(0.9)),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                          child: Text('Code: $code', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: VillageTheme.primaryGreen)),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Icon(Icons.local_offer_rounded, size: 64, color: Colors.white.withOpacity(0.3)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildComboSection() {
    if (_combos.isEmpty) return const SizedBox.shrink();

    return ComboBannerWidget(
      combos: _combos,
      onComboTapped: (combo) {
        _showComboDetail(combo);
      },
    );
  }

  void _showComboDetail(CustomerCombo combo) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => ComboDetailBottomSheet(
        combo: combo,
        onAddToCart: () {
          _addComboToCart(combo);
          Navigator.pop(context);
        },
      ),
    );
  }

  Future<void> _addComboToCart(CustomerCombo combo) async {
    final cartProvider = Provider.of<CartProvider>(context, listen: false);

    // Debug: Log combo info
    print('🎁 Adding combo to cart: ${combo.name}');
    print('🎁 Combo has ${combo.items.length} items');

    // The combo's discounted bundle price only exists on the CustomerCombo
    // itself - each item still carries its own regular unitPrice. Scale
    // every item's price down proportionally so the cart total matches the
    // combo price the customer was shown, instead of the sum of full prices.
    final actualTotal = combo.items.fold<double>(
        0, (sum, item) => sum + (item.unitPrice * item.quantity));
    final denominator = combo.originalPrice > 0 ? combo.originalPrice : actualTotal;
    final discountRatio =
        denominator > 0 ? (combo.comboPrice / denominator) : 1.0;

    // Add each item in the combo to cart
    for (final item in combo.items) {
      // Debug: Log item info before creating ProductModel
      print('📦 Item: ${item.productName}');
      print('📦 Item Tamil: ${item.productNameTamil}');

      // Create a ProductModel for each combo item. The id is made
      // combo-specific so this cart row never merges with a standalone add
      // of the same product at full price (which would silently overwrite
      // one price with the other for the whole merged quantity).
      final product = ProductModel(
        id: 'combo_${combo.id}_${item.shopProductId}',
        realProductId: item.shopProductId.toString(),
        name: item.productName,
        nameTamil: item.productNameTamil,
        description: item.productName,
        price: item.unitPrice,
        discountPrice: double.parse(
            (item.unitPrice * discountRatio).toStringAsFixed(2)),
        images: item.imageUrl != null ? [item.imageUrl!] : [],
        unit: item.unit ?? 'piece',
        category: 'Combo Item',
        shopId: combo.shopCode ?? combo.shopId.toString(),
        shopDatabaseId: combo.shopId,
        shopName: combo.shopName ?? '',
        stockQuantity: 999,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      // Debug: Log the created ProductModel
      print(
          '✅ Created ProductModel: name=${product.name}, nameTamil=${product.nameTamil}');

      // Add to cart with the specified quantity
      await cartProvider.addToCart(product, quantity: item.quantity);
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${combo.name} added to cart!'),
        backgroundColor: const Color(0xFF2E7D32),
        action: SnackBarAction(
          label: 'View Cart',
          textColor: Colors.white,
          onPressed: () {
            context.push('/customer/cart');
          },
        ),
      ),
    );
  }

  Widget _buildCouponSection() {
    // Hide section when loading or no promotions
    if (_isLoadingPromotions || _promotions.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header matching combo section style
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.orange[50],
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(Icons.local_offer,
                    color: Colors.orange[700], size: 20),
              ),
              const SizedBox(width: 12),
              Text(
                'Special Offers',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.grey[800],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.orange,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${_promotions.length}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
        // Promo cards - PageView slider
        SizedBox(
          height: 160,
          child: PageView.builder(
            controller: _couponPageController,
            onPageChanged: (index) {
              setState(() {
                _currentCouponPage = index;
              });
              _scheduleNextSlide();
            },
            itemCount: _promotions.length,
            itemBuilder: (context, index) {
              final promo = _promotions[index];

              // PromoCode is a class, access properties directly
              final code = promo.code;
              final discountType = promo.type;
              final discountValue = promo.discountValue;
              final minOrderAmount = promo.minimumOrderAmount ?? 0;

              String offerText;
              if (discountType == 'PERCENTAGE') {
                offerText = '${discountValue.toStringAsFixed(0)}% OFF';
              } else if (discountType == 'FIXED_AMOUNT') {
                offerText = '₹${discountValue.toStringAsFixed(0)} OFF';
              } else if (discountType == 'FREE_SHIPPING') {
                offerText = 'Free Delivery';
              } else {
                offerText = promo.description ?? 'Special Offer';
              }

              // Same as the Home screen banner: a fully-designed image reads
              // far better than plain text over a gradient - show it as the
              // whole card when uploaded, instead of the code/discount text
              // block below.
              final hasImage = promo.imageUrl != null && promo.imageUrl!.trim().isNotEmpty;
              if (hasImage) {
                return GestureDetector(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: code));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Code "$code" copied!'),
                        backgroundColor: const Color(0xFF2E7D32),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  },
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.1),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: CachedNetworkImage(
                        imageUrl: ImageUrlHelper.getFullImageUrl(promo.imageUrl),
                        fit: BoxFit.cover,
                        width: double.infinity,
                        height: double.infinity,
                        fadeInDuration: const Duration(milliseconds: 150),
                        placeholder: (_, __) => Container(
                          color: Colors.orange.withOpacity(0.08),
                          alignment: Alignment.center,
                          child: SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.orange.withOpacity(0.5)),
                          ),
                        ),
                        errorWidget: (_, __, ___) => const SizedBox(),
                      ),
                    ),
                  ),
                );
              }

              // Same card style as the Home screen's fallback (no-image)
              // promo card - green gradient, decorative circles, code pill -
              // instead of this screen's old separate orange two-tier design.
              return GestureDetector(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: code));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Code "$code" copied!'),
                      backgroundColor: const Color(0xFF2E7D32),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                },
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        VillageTheme.primaryGreen,
                        VillageTheme.primaryGreen.withOpacity(0.8),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: VillageTheme.primaryGreen.withOpacity(0.3),
                        blurRadius: 8,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Stack(
                    children: [
                      Positioned(
                        right: -20,
                        top: -20,
                        child: Container(
                          width: 100,
                          height: 100,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withOpacity(0.1),
                          ),
                        ),
                      ),
                      Positioned(
                        right: 30,
                        bottom: -30,
                        child: Container(
                          width: 80,
                          height: 80,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withOpacity(0.1),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          'OFFER',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: VillageTheme.primaryGreen,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      const Icon(Icons.local_offer, color: Colors.white, size: 16),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    offerText,
                                    style: const TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    minOrderAmount > 0
                                        ? 'Min. order ₹${minOrderAmount.toStringAsFixed(0)}'
                                        : 'No minimum order',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Colors.white.withOpacity(0.9),
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      'Code: $code',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: VillageTheme.primaryGreen,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: Icon(Icons.local_offer_rounded, size: 64, color: Colors.white.withOpacity(0.3)),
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
        // Page indicators
        if (_promotions.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                _promotions.length,
                (index) => Container(
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: _currentCouponPage == index ? 16 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    color: _currentCouponPage == index
                        ? Colors.orange[700]
                        : Colors.grey.withOpacity(0.3),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  // Card ↔ list view toggle, user-selectable from the header
  bool _isListView = false;

  // List-view row: same old-design styling as the grid card, horizontal layout
  Widget _buildProductListTile(Map<String, dynamic> product) {
    final languageProvider = Provider.of<LanguageProvider>(context);
    final productName = languageProvider.getDisplayName(product);
    final price = double.tryParse(product['price']?.toString() ?? '0') ?? 0.0;
    final originalPrice =
        double.tryParse(product['originalPrice']?.toString() ?? '0') ?? 0.0;
    final stockQuantity =
        int.tryParse(product['stockQuantity']?.toString() ?? '0') ?? 0;
    final isInStock = stockQuantity > 0;
    final baseWeight =
        product['baseWeight'] ?? product['masterProduct']?['baseWeight'] ?? 1;
    final baseUnit = product['baseUnit']?.toString() ??
        product['masterProduct']?['baseUnit']?.toString() ??
        'unit';
    final weightDisplay = productSizeLabel(baseWeight, baseUnit);
    final imageUrl = product['primaryImageUrl']?.toString() ??
        product['masterProduct']?['primaryImageUrl']?.toString() ??
        '';
    final hasDiscount = originalPrice > price;

    final productModel = ProductModel(
      id: product['id'].toString(),
      name: productName,
      description: '',
      price: price,
      category: product['masterProduct']?['category']?.toString() ?? '',
      shopId: _shop?['shopId']?.toString() ?? widget.shopId.toString(),
      shopDatabaseId: _shop?['id'] ?? widget.shopId,
      shopName: _shop?['name']?.toString() ?? 'Shop',
      images: imageUrl.isNotEmpty ? [imageUrl] : [],
      stockQuantity: stockQuantity,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    // Whole row opens the product; the ADD control still wins its own taps
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () =>
          _showProductDetails(productModel, weightDisplay, originalPrice),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFFECEFF1),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            GestureDetector(
              onTap: () => _showProductDetails(
                  productModel, weightDisplay, originalPrice),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 64,
                  height: 64,
                  child: imageUrl.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: ImageUrlHelper.getFullImageUrl(imageUrl),
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => Container(
                            color: Colors.grey[200],
                            child: const Icon(Icons.inventory_2,
                                size: 24, color: Colors.grey),
                          ),
                        )
                      : Container(
                          color: Colors.grey[200],
                          child: const Icon(Icons.inventory_2,
                              size: 24, color: Colors.grey),
                        ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    productName,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF212121),
                      height: 1.2,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    languageProvider.getText(
                        'Stock $stockQuantity', 'இருப்பு $stockQuantity'),
                    style: TextStyle(
                      fontSize: 10,
                      color: Colors.grey[600],
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 3),
                  // Scale the whole price line down on narrow cards instead
                  // of splitting the width between the two prices, which
                  // truncated "₹450" to "₹4...".
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '₹${price.toStringAsFixed(price == price.roundToDouble() ? 0 : 2)}',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: VillageTheme.primaryGreen,
                            ),
                          ),
                          if (hasDiscount) ...[
                            const SizedBox(width: 4),
                            Text(
                              '₹${originalPrice.toStringAsFixed(originalPrice == originalPrice.roundToDouble() ? 0 : 2)}',
                              style: const TextStyle(
                                fontSize: 10,
                                color: Colors.grey,
                                decoration: TextDecoration.lineThrough,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 82,
              child: _buildListCartControl(productModel, isInStock),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildListCartControl(ProductModel productModel, bool isInStock) {
    final languageProvider = Provider.of<LanguageProvider>(context);
    return Consumer<CartProvider>(
      builder: (context, cartProvider, child) {
        final cartQuantity = cartProvider.getQuantity(productModel.id);

        if (!isInStock) {
          return Container(
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              color: Colors.grey[300],
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              languageProvider.getText('Out of Stock', 'இருப்பு இல்லை'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.bold,
                color: Colors.grey,
              ),
            ),
          );
        }

        if (cartQuantity == 0) {
          return GestureDetector(
            onTap: () async {
              await _handleAddToCart(context, cartProvider, productModel);
              if (mounted) setState(() {});
            },
            child: Container(
              height: 30,
              decoration: BoxDecoration(
                color: const Color(0xFF4CAF50),
                borderRadius: BorderRadius.circular(15),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.add_rounded, color: Colors.white, size: 16),
                  const SizedBox(width: 2),
                  Text(
                    languageProvider.getText('ADD', 'சேர்'),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        return Container(
          height: 30,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: const Color(0xFF4CAF50),
            borderRadius: BorderRadius.circular(15),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              InkWell(
                onTap: () {
                  cartProvider.decreaseQuantity(productModel.id);
                  if (mounted) setState(() {});
                },
                child: const SizedBox(
                  width: 26,
                  height: 26,
                  child: Icon(Icons.remove, color: Colors.white, size: 14),
                ),
              ),
              Text(
                '$cartQuantity',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
              InkWell(
                onTap: () async {
                  await _handleAddToCart(context, cartProvider, productModel);
                  if (mounted) setState(() {});
                },
                child: const SizedBox(
                  width: 26,
                  height: 26,
                  child: Icon(Icons.add, color: Colors.white, size: 14),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildProductGrid() {
    if (_isLoadingProducts) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: Center(
            child: Column(
              children: [
                const CircularProgressIndicator(
                  color: VillageTheme.primaryGreen,
                ),
                const SizedBox(height: 14),
                Text(
                  Provider.of<LanguageProvider>(context).getText(
                      'Loading products...', 'பொருட்கள் ஏற்றப்படுகின்றன...'),
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.grey[600],
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // Catalog still streaming in — a search/filter may simply not have its
    // items yet, so show progress instead of a wrong "No Products Found"
    if (_products.isEmpty && !_catalogFullyLoaded) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: Center(
            child: Column(
              children: [
                const CircularProgressIndicator(
                  color: VillageTheme.primaryGreen,
                ),
                const SizedBox(height: 14),
                Text(
                  Provider.of<LanguageProvider>(context).getText(
                      'Loading all products...',
                      'எல்லா பொருட்களும் ஏற்றப்படுகின்றன...'),
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.grey[600],
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_products.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            children: [
              Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  color: VillageTheme.primaryGreen.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Center(
                  child: Text('📦', style: TextStyle(fontSize: 60)),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'பொருட்கள் இல்லை\nNo Products Found',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF424242),
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    // Responsive sizing: card height = image (scales with phone width) + a
    // fixed info budget, so no overflow on small or large screens. The
    // category rail (66px + divider) eats into the grid's width, and a
    // slightly-under-square image (0.8x) keeps cards compact.
    final itemWidth = (MediaQuery.of(context).size.width - 36 - 73) / 2;
    final cardExtent = itemWidth * 0.8 + 110;

    return SliverPadding(
      padding: const EdgeInsets.only(
        left: 12,
        right: 12,
        top: 12,
        bottom:
            100, // Extra padding to prevent floating cart from blocking products
      ),
      sliver: _isListView
          ? SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final item = _displayItems[index];
                  if (item is _VariantGroup) {
                    return _buildVariantGroupListTile(item);
                  }
                  if (_isWeightPriced(item)) {
                    return _buildWeightPricedListTile(item);
                  }
                  return _buildProductListTile(item);
                },
                childCount: _displayItems.length,
              ),
            )
          : SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                mainAxisExtent: cardExtent,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final item = _displayItems[index];
                  if (item is _VariantGroup) {
                    return _buildVariantGroupCard(item);
                  }
                  if (_isWeightPriced(item)) {
                    return _buildWeightPricedCard(item);
                  }
                  return _buildProductCard(item);
                },
                childCount: _displayItems.length,
              ),
            ),
    );
  }

  // ===== Vegetable weight variants =====
  // A vegetable listed as "Tomato 1kg" / "Tomato 500g" / "Tomato 250g" is
  // really one product in three pack sizes. In the Vegetables category only,
  // such products collapse into a single card and the shopper picks the
  // weight (and quantity) from a bottom sheet. Each weight stays a real
  // product underneath, so cart/orders/stock are untouched.
  static final RegExp _weightSuffixRe = RegExp(
      r'[\s\-(]*(\d+(?:\.\d+)?)\s*(kg|கிலோ|gm|g|கிராம்)\.?\)?\s*$',
      caseSensitive: false);

  List<dynamic> get _displayItems => _groupedDisplayProducts();

  bool _isVegetableProduct(Map<String, dynamic> product) {
    final cat = product['masterProduct']?['category']?['name']
            ?.toString()
            .toLowerCase() ??
        '';
    return cat.contains('vegetable') || cat.contains('காய்கறி');
  }

  // A vegetable priced per 250g (shop owner sets unit=g, weight=250, and the
  // 250g price). The picker sells it as 250g/500g/1kg... where each step is
  // just cart quantity 1/2/4 of this one product, so backend billing
  // (price x qty) and stock deduction stay exactly correct with no backend
  // change. Stock is entered in 250g units (20kg = 80).
  bool _isWeightPriced(Map<String, dynamic> product) {
    // Explicit flag from Bulk Edit's "Sell By: Weight (250g price)" - works
    // in any category, the shop owner opted this product in.
    final unit = (product['baseUnit'] ?? '').toString().toLowerCase();
    final weight = double.tryParse(product['baseWeight']?.toString() ?? '');
    if (unit == 'g' && weight == 250) return true;

    // Convention fallback for vegetables: a product named "... 250g"
    // (e.g. "Beans 250g") is priced per 250g.
    if (!_isVegetableProduct(product)) return false;
    final name =
        (product['displayName'] ?? product['customName'] ?? '').toString();
    final split = _weightSplit(name);
    return split != null && split['grams'] == 250.0;
  }

  String _weightPricedTitle(Map<String, dynamic> product) {
    final name =
        (product['displayName'] ?? product['customName'] ?? '').toString();
    final split = _weightSplit(name);
    return split != null ? split['base'] as String : name;
  }

  static const List<Map<String, Object>> _weightSteps = [
    {'label': '250g', 'qty': 1},
    {'label': '500g', 'qty': 2},
    {'label': '750g', 'qty': 3},
    {'label': '1kg', 'qty': 4},
    {'label': '2kg', 'qty': 8},
  ];

  void _showWeightQtyPicker(Map<String, dynamic> product) {
    final languageProvider =
        Provider.of<LanguageProvider>(context, listen: false);
    final name = _weightPricedTitle(product);
    final unitPrice =
        double.tryParse(product['price']?.toString() ?? '0') ?? 0.0;
    final stock =
        int.tryParse(product['stockQuantity']?.toString() ?? '0') ?? 0;
    final pm = _variantProductModel(product);

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF212121),
                ),
              ),
              Consumer<CartProvider>(
                builder: (_, cart, __) {
                  final grams = cart.getQuantity(pm.id) * 250;
                  final inCart = grams >= 1000
                      ? '${(grams / 1000).toStringAsFixed(grams % 1000 == 0 ? 0 : 2)}kg'
                      : '${grams}g';
                  return Text(
                    grams > 0
                        ? languageProvider.getText(
                            'In cart: $inCart', 'கூடையில்: $inCart')
                        : languageProvider.getText(
                            'Choose weight', 'எடையைத் தேர்ந்தெடுக்கவும்'),
                    style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  );
                },
              ),
              const SizedBox(height: 10),
              ..._weightSteps.map((step) {
                final qty = step['qty'] as int;
                final rowPrice = unitPrice * qty;
                final available = stock <= 0 || qty <= stock;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE8F5E9),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          step['label'] as String,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: VillageTheme.primaryGreen,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '₹${rowPrice.toStringAsFixed(rowPrice == rowPrice.roundToDouble() ? 0 : 2)}',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF212121),
                        ),
                      ),
                      const Spacer(),
                      SizedBox(
                        width: 92,
                        child: !available
                            ? Text(
                                languageProvider.getText(
                                    'No stock', 'இருப்பு இல்லை'),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    fontSize: 10, color: Colors.grey[600]),
                              )
                            : GestureDetector(
                                onTap: () async {
                                  final cart = Provider.of<CartProvider>(
                                      context,
                                      listen: false);
                                  await _handleAddToCartQty(cart, pm, qty);
                                  if (mounted) setState(() {});
                                },
                                child: Container(
                                  height: 30,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF4CAF50),
                                    borderRadius: BorderRadius.circular(15),
                                  ),
                                  child: Center(
                                    child: Text(
                                      languageProvider.getText('ADD', 'சேர்'),
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleAddToCartQty(
      CartProvider cart, ProductModel pm, int qty) async {
    final existing = cart.getQuantity(pm.id);
    if (existing > 0) {
      cart.updateQuantity(pm.id, existing + qty);
    } else {
      await _handleAddToCart(context, cart, pm);
      if (qty > 1) cart.updateQuantity(pm.id, qty);
    }
  }

  Map<String, Object>? _weightSplit(String name) {
    final trimmed = name.trim();
    final m = _weightSuffixRe.firstMatch(trimmed);
    if (m == null) return null;
    final qty = double.tryParse(m.group(1)!);
    if (qty == null) return null;
    final unitRaw = m.group(2)!.toLowerCase();
    final isKg = unitRaw == 'kg' || unitRaw == 'கிலோ';
    final base = trimmed.substring(0, m.start).trim();
    if (base.isEmpty) return null;
    final qtyLabel =
        qty == qty.roundToDouble() ? qty.toInt().toString() : qty.toString();
    return {
      'base': base,
      'label': '$qtyLabel${isKg ? 'kg' : 'g'}',
      'grams': isKg ? qty * 1000 : qty,
    };
  }

  List<dynamic> _groupedDisplayProducts() {
    final List<dynamic> out = [];
    final Map<String, _VariantGroup> groups = {};
    final List<Map<String, dynamic>> plainVegetables = [];

    for (final p in _products) {
      final map = p as Map<String, dynamic>;
      if (_isVegetableProduct(map)) {
        final name = (map['displayName'] ?? map['customName'] ?? '').toString();
        final split = _weightSplit(name);
        if (split != null) {
          final key = (split['base'] as String).toLowerCase();
          final existing = groups[key];
          if (existing != null) {
            existing.add(
                map, split['label'] as String, split['grams'] as double);
            continue;
          }
          final group = _VariantGroup(split['base'] as String)
            ..add(map, split['label'] as String, split['grams'] as double);
          groups[key] = group;
          out.add(group);
          continue;
        }
        plainVegetables.add(map);
      }
      out.add(map);
    }

    // Second pass: a product named exactly like a group's base ("Beans"
    // next to "Beans 500g"/"Beans 1kg") is the same vegetable's old
    // un-suffixed listing - fold it into the group instead of showing a
    // duplicate card. Label comes from its own base weight when present.
    for (final map in plainVegetables) {
      final name = (map['displayName'] ?? map['customName'] ?? '')
          .toString()
          .trim()
          .toLowerCase();
      final group = groups[name];
      if (group == null) continue;
      final baseWeight =
          map['baseWeight'] ?? map['masterProduct']?['baseWeight'];
      final baseUnit =
          (map['baseUnit'] ?? map['masterProduct']?['baseUnit'] ?? '')
              .toString()
              .toLowerCase();
      String label;
      double grams;
      if (baseWeight != null && (baseUnit == 'kg' || baseUnit == 'g')) {
        final qty = double.tryParse(baseWeight.toString()) ?? 1;
        grams = baseUnit == 'kg' ? qty * 1000 : qty;
        label = '${qty == qty.roundToDouble() ? qty.toInt() : qty}$baseUnit';
      } else {
        grams = double.maxFinite; // unknown size sorts last
        label = 'Regular';
      }
      group.add(map, label, grams);
      out.remove(map);
    }

    for (var i = 0; i < out.length; i++) {
      final entry = out[i];
      if (entry is _VariantGroup) {
        if (entry.variants.length == 1) {
          out[i] = entry.variants.first; // lone size - plain card
        } else {
          entry.sortByWeight();
        }
      }
    }
    return out;
  }

  ProductModel _variantProductModel(Map<String, dynamic> product) {
    final languageProvider =
        Provider.of<LanguageProvider>(context, listen: false);
    final price = double.tryParse(product['price']?.toString() ?? '0') ?? 0.0;
    final stockQuantity =
        int.tryParse(product['stockQuantity']?.toString() ?? '0') ?? 0;
    final imageUrl = product['primaryImageUrl']?.toString() ??
        product['masterProduct']?['primaryImageUrl']?.toString() ??
        '';
    return ProductModel(
      id: product['id'].toString(),
      name: languageProvider.getDisplayName(product),
      description: '',
      price: price,
      category: product['masterProduct']?['category']?.toString() ?? '',
      shopId: _shop?['shopId']?.toString() ?? widget.shopId.toString(),
      shopDatabaseId: _shop?['id'] ?? widget.shopId,
      shopName: _shop?['name']?.toString() ?? 'Shop',
      images: imageUrl.isNotEmpty ? [imageUrl] : [],
      stockQuantity: stockQuantity,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
  }

  void _showVariantPicker(_VariantGroup group) {
    final languageProvider =
        Provider.of<LanguageProvider>(context, listen: false);
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                group.baseName,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF212121),
                ),
              ),
              Text(
                languageProvider.getText(
                    'Choose weight', 'எடையைத் தேர்ந்தெடுக்கவும்'),
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              ),
              const SizedBox(height: 10),
              ...List.generate(group.variants.length, (i) {
                final variant = group.variants[i];
                final price =
                    double.tryParse(variant['price']?.toString() ?? '0') ?? 0.0;
                final originalPrice = double.tryParse(
                        variant['originalPrice']?.toString() ?? '0') ??
                    0.0;
                final stock =
                    int.tryParse(variant['stockQuantity']?.toString() ?? '0') ??
                        0;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE8F5E9),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          group.labels[i],
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: VillageTheme.primaryGreen,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '₹${price.toStringAsFixed(price == price.roundToDouble() ? 0 : 2)}',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF212121),
                        ),
                      ),
                      if (originalPrice > price) ...[
                        const SizedBox(width: 5),
                        Text(
                          '₹${originalPrice.toStringAsFixed(0)}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.grey,
                            decoration: TextDecoration.lineThrough,
                          ),
                        ),
                      ],
                      const Spacer(),
                      SizedBox(
                        width: 92,
                        child: _buildListCartControl(
                            _variantProductModel(variant), stock > 0),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVariantGroupCard(_VariantGroup group) {
    final languageProvider = Provider.of<LanguageProvider>(context);
    final prices = group.variants
        .map((v) => double.tryParse(v['price']?.toString() ?? '0') ?? 0.0)
        .toList();
    final minPrice = prices.reduce((a, b) => a < b ? a : b);
    final anyInStock = group.variants.any(
        (v) => (int.tryParse(v['stockQuantity']?.toString() ?? '0') ?? 0) > 0);
    final imageUrl = group.variants
        .map((v) =>
            v['primaryImageUrl']?.toString() ??
            v['masterProduct']?['primaryImageUrl']?.toString() ??
            '')
        .firstWhere((u) => u.isNotEmpty, orElse: () => '');

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _showVariantPicker(group),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFFECEFF1),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(16)),
                child: SizedBox(
                  width: double.infinity,
                  child: imageUrl.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: ImageUrlHelper.getFullImageUrl(imageUrl),
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => Container(
                            color: Colors.grey[200],
                            child: const Center(
                              child: Icon(Icons.inventory_2,
                                  size: 30, color: Colors.grey),
                            ),
                          ),
                        )
                      : Container(
                          color: Colors.grey[200],
                          child: const Center(
                            child: Icon(Icons.inventory_2,
                                size: 40, color: Colors.grey),
                          ),
                        ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    group.baseName,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF212121),
                      height: 1.2,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    group.labels.join(' · '),
                    style: TextStyle(
                      fontSize: 10,
                      color: Colors.grey[600],
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${languageProvider.getText('From', 'முதல்')} ₹${minPrice.toStringAsFixed(minPrice == minPrice.roundToDouble() ? 0 : 2)}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: VillageTheme.primaryGreen,
                    ),
                  ),
                  const SizedBox(height: 6),
                  GestureDetector(
                    onTap: anyInStock ? () => _showVariantPicker(group) : null,
                    child: Container(
                      height: 30,
                      decoration: BoxDecoration(
                        color: anyInStock
                            ? const Color(0xFF4CAF50)
                            : Colors.grey[400],
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Center(
                        child: !anyInStock
                            ? Text(
                                languageProvider.getText(
                                    'Out of Stock', 'இருப்பு இல்லை'),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              )
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.add_rounded,
                                      color: Colors.white, size: 16),
                                  const SizedBox(width: 2),
                                  Text(
                                    languageProvider.getText('ADD', 'சேர்'),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                      ),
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

  Widget _buildWeightPricedCard(Map<String, dynamic> product) {
    final languageProvider = Provider.of<LanguageProvider>(context);
    final name = _weightPricedTitle(product);
    final unitPrice =
        double.tryParse(product['price']?.toString() ?? '0') ?? 0.0;
    final stock =
        int.tryParse(product['stockQuantity']?.toString() ?? '0') ?? 0;
    final trackInventory = product['trackInventory'] != false;
    final inStock = !trackInventory || stock > 0;
    final imageUrl = product['primaryImageUrl']?.toString() ??
        product['masterProduct']?['primaryImageUrl']?.toString() ??
        '';

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _showWeightQtyPicker(product),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFFECEFF1),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(16)),
                child: SizedBox(
                  width: double.infinity,
                  child: imageUrl.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: ImageUrlHelper.getFullImageUrl(imageUrl),
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => Container(
                            color: Colors.grey[200],
                            child: const Center(
                              child: Icon(Icons.inventory_2,
                                  size: 30, color: Colors.grey),
                            ),
                          ),
                        )
                      : Container(
                          color: Colors.grey[200],
                          child: const Center(
                            child: Icon(Icons.inventory_2,
                                size: 40, color: Colors.grey),
                          ),
                        ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF212121),
                      height: 1.2,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '₹${unitPrice.toStringAsFixed(unitPrice == unitPrice.roundToDouble() ? 0 : 2)} / 250g',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: VillageTheme.primaryGreen,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Consumer<CartProvider>(
                    builder: (_, cart, __) {
                      final grams =
                          cart.getQuantity(product['id'].toString()) * 250;
                      final weightLabel = grams >= 1000
                          ? '${(grams / 1000).toStringAsFixed(grams % 1000 == 0 ? 0 : 2)}kg'
                          : '${grams}g';
                      return GestureDetector(
                        onTap: inStock
                            ? () => _showWeightQtyPicker(product)
                            : null,
                        child: Container(
                          height: 30,
                          decoration: BoxDecoration(
                            color: inStock
                                ? const Color(0xFF4CAF50)
                                : Colors.grey[400],
                            borderRadius: BorderRadius.circular(15),
                          ),
                          child: Center(
                            child: !inStock
                                ? Text(
                                    languageProvider.getText(
                                        'Out of Stock', 'இருப்பு இல்லை'),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  )
                                : grams > 0
                                    ? Text(
                                        '$weightLabel ▾',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white,
                                        ),
                                      )
                                    : Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          const Icon(Icons.add_rounded,
                                              color: Colors.white, size: 16),
                                          const SizedBox(width: 2),
                                          Text(
                                            languageProvider.getText(
                                                'ADD', 'சேர்'),
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ],
                                      ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWeightPricedListTile(Map<String, dynamic> product) {
    final languageProvider = Provider.of<LanguageProvider>(context);
    final name = _weightPricedTitle(product);
    final unitPrice =
        double.tryParse(product['price']?.toString() ?? '0') ?? 0.0;
    final imageUrl = product['primaryImageUrl']?.toString() ??
        product['masterProduct']?['primaryImageUrl']?.toString() ??
        '';

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _showWeightQtyPicker(product),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xFFECEFF1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 64,
                height: 64,
                child: imageUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: ImageUrlHelper.getFullImageUrl(imageUrl),
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => Container(
                          color: Colors.grey[200],
                          child: const Icon(Icons.inventory_2,
                              size: 24, color: Colors.grey),
                        ),
                      )
                    : Container(
                        color: Colors.grey[200],
                        child: const Icon(Icons.inventory_2,
                            size: 24, color: Colors.grey),
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF212121),
                      height: 1.2,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '₹${unitPrice.toStringAsFixed(0)} / 250g',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: VillageTheme.primaryGreen,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 82,
              child: Consumer<CartProvider>(
                builder: (_, cart, __) {
                  final grams =
                      cart.getQuantity(product['id'].toString()) * 250;
                  final weightLabel = grams >= 1000
                      ? '${(grams / 1000).toStringAsFixed(grams % 1000 == 0 ? 0 : 2)}kg'
                      : '${grams}g';
                  return GestureDetector(
                    onTap: () => _showWeightQtyPicker(product),
                    child: Container(
                      height: 30,
                      decoration: BoxDecoration(
                        color: const Color(0xFF4CAF50),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Center(
                        child: grams > 0
                            ? Text(
                                '$weightLabel ▾',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              )
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.add_rounded,
                                      color: Colors.white, size: 14),
                                  const SizedBox(width: 2),
                                  Text(
                                    languageProvider.getText('ADD', 'சேர்'),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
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
          ],
        ),
      ),
    );
  }

  Widget _buildVariantGroupListTile(_VariantGroup group) {
    final languageProvider = Provider.of<LanguageProvider>(context);
    final prices = group.variants
        .map((v) => double.tryParse(v['price']?.toString() ?? '0') ?? 0.0)
        .toList();
    final minPrice = prices.reduce((a, b) => a < b ? a : b);
    final imageUrl = group.variants
        .map((v) =>
            v['primaryImageUrl']?.toString() ??
            v['masterProduct']?['primaryImageUrl']?.toString() ??
            '')
        .firstWhere((u) => u.isNotEmpty, orElse: () => '');

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _showVariantPicker(group),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xFFECEFF1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 64,
                height: 64,
                child: imageUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: ImageUrlHelper.getFullImageUrl(imageUrl),
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => Container(
                          color: Colors.grey[200],
                          child: const Icon(Icons.inventory_2,
                              size: 24, color: Colors.grey),
                        ),
                      )
                    : Container(
                        color: Colors.grey[200],
                        child: const Icon(Icons.inventory_2,
                            size: 24, color: Colors.grey),
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    group.baseName,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF212121),
                      height: 1.2,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    group.labels.join(' · '),
                    style: TextStyle(fontSize: 10, color: Colors.grey[600]),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${languageProvider.getText('From', 'முதல்')} ₹${minPrice.toStringAsFixed(0)}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: VillageTheme.primaryGreen,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 82,
              child: GestureDetector(
                onTap: () => _showVariantPicker(group),
                child: Container(
                  height: 30,
                  decoration: BoxDecoration(
                    color: const Color(0xFF4CAF50),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Center(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.add_rounded,
                            color: Colors.white, size: 14),
                        const SizedBox(width: 2),
                        Text(
                          languageProvider.getText('ADD', 'சேர்'),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProductCard(Map<String, dynamic> product) {
    // Use LanguageProvider to get the correct name based on language toggle
    // listen: true ensures the widget rebuilds when language changes
    final languageProvider = Provider.of<LanguageProvider>(context);
    final productName = languageProvider.getDisplayName(product);

    // Get description
    final description = [
      product['customDescription'],
      product['displayDescription'],
      product['description'],
      product['masterProduct']?['description'],
    ]
        .map((value) => value?.toString().trim() ?? '')
        .firstWhere((value) => value.isNotEmpty, orElse: () => '');

    final price = double.tryParse(product['price']?.toString() ?? '0') ?? 0.0;
    final originalPrice =
        double.tryParse(product['originalPrice']?.toString() ?? '0') ?? 0.0;
    final stockQuantity =
        int.tryParse(product['stockQuantity']?.toString() ?? '0') ?? 0;
    // isInStock should be based on actual stock quantity, not just the inStock flag
    final isInStock = stockQuantity > 0;
    final isLowStock = stockQuantity > 0 && stockQuantity <= 5;
    final baseWeight =
        product['baseWeight'] ?? product['masterProduct']?['baseWeight'] ?? 1;
    final baseUnit = product['baseUnit']?.toString() ??
        product['masterProduct']?['baseUnit']?.toString() ??
        'unit';
    final weightDisplay = productSizeLabel(baseWeight, baseUnit);

    // Get image URL from primaryImageUrl or master product images
    final imageUrl = product['primaryImageUrl']?.toString() ??
        product['masterProduct']?['primaryImageUrl']?.toString() ??
        '';

    final hasDiscount = originalPrice > price;
    final discountPercentage = hasDiscount
        ? ((originalPrice - price) / originalPrice * 100).round()
        : 0;

    final productModel = ProductModel(
      id: product['id'].toString(),
      name: productName,
      description: description,
      price: price,
      category: product['masterProduct']?['category']?.toString() ?? '',
      shopId: _shop?['shopId']?.toString() ?? widget.shopId.toString(),
      shopDatabaseId: _shop?['id'] ?? widget.shopId,
      shopName: _shop?['name']?.toString() ?? 'Shop',
      images: imageUrl.isNotEmpty ? [imageUrl] : [],
      stockQuantity: stockQuantity,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    // Whole card opens the product; inner ADD buttons still win their taps
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () =>
          _showProductDetails(productModel, weightDisplay, originalPrice),
      child: Container(
        // Old design: flat soft-grey card on a white page, no drop shadow.
        decoration: BoxDecoration(
          color: const Color(0xFFECEFF1),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Product Image with discount badge
            Expanded(
              flex: 2,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _showProductDetails(
                  productModel,
                  weightDisplay,
                  originalPrice,
                ),
                child: Container(
                  width: double.infinity,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(16)),
                  ),
                  child: Stack(
                    children: [
                      ClipRRect(
                        borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(16)),
                        child: imageUrl.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl:
                                    ImageUrlHelper.getFullImageUrl(imageUrl),
                                width: double.infinity,
                                height: double.infinity,
                                fit: BoxFit.cover,
                                placeholder: (_, __) => Container(
                                  color: Colors.grey[100],
                                  child: const Center(
                                    child: SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: VillageTheme.primaryGreen,
                                      ),
                                    ),
                                  ),
                                ),
                                errorWidget: (_, __, ___) => Container(
                                  color: Colors.grey[200],
                                  child: const Center(
                                    child: Icon(Icons.inventory_2,
                                        size: 30, color: Colors.grey),
                                  ),
                                ),
                              )
                            : Container(
                                color: Colors.grey[200],
                                child: const Center(
                                  child: Icon(Icons.inventory_2,
                                      size: 40, color: Colors.grey),
                                ),
                              ),
                      ),
                      // Discount badge overlay at top left
                      if (hasDiscount && discountPercentage > 0)
                        Positioned(
                          top: 4,
                          left: 4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFF6B6B),
                              borderRadius: BorderRadius.circular(8),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.2),
                                  blurRadius: 4,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Text(
                              '${discountPercentage.toStringAsFixed(0)}% OFF',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      // Keep only "Out of Stock" overlay on image
                      if (!isInStock)
                        Positioned.fill(
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(16)),
                            ),
                            child: Center(
                              child: Text(
                                languageProvider.getText(
                                    'Out of Stock', 'இருப்பு இல்லை'),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),

            // Product Details — natural height (not flex-split), so long Tamil
            // names + low-stock line can never overflow; the image above
            // absorbs whatever space is left.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        productName,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF212121),
                          height: 1.2,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        languageProvider.getText(
                            'Stock $stockQuantity', 'இருப்பு $stockQuantity'),
                        style: TextStyle(
                          fontSize: 10,
                          color: Colors.grey[600],
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 3),
                      // Price Row
                      Row(
                        children: [
                          // Shrink the pair to fit rather than truncating
                          // the sale price to "₹4...".
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '₹${price.toStringAsFixed(price == price.roundToDouble() ? 0 : 2)}',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                      color: VillageTheme.primaryGreen,
                                    ),
                                  ),
                                  if (hasDiscount) ...[
                                    const SizedBox(width: 4),
                                    Text(
                                      '₹${originalPrice.toStringAsFixed(originalPrice == originalPrice.roundToDouble() ? 0 : 2)}',
                                      style: const TextStyle(
                                        fontSize: 10,
                                        color: Colors.grey,
                                        decoration: TextDecoration.lineThrough,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      // Stock warning
                      if (isLowStock && isInStock)
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Text(
                            languageProvider.getText('Only $stockQuantity left',
                                '$stockQuantity மட்டும் உள்ளது'),
                            style: const TextStyle(
                              fontSize: 9,
                              color: Color(0xFFFF6B6B),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                    ],
                  ),
                  Consumer<CartProvider>(
                    builder: (context, cartProvider, child) {
                      final cartQuantity =
                          cartProvider.getQuantity(productModel.id);

                      if (!isInStock) {
                        return Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.grey[300],
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            languageProvider.getText(
                                'Out of Stock', 'இருப்பு இல்லை'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                              color: Colors.grey,
                            ),
                          ),
                        );
                      }

                      // Allow adding to cart even when shop is closed
                      // Order placement will be blocked at checkout
                      if (cartQuantity == 0) {
                        final addButton = GestureDetector(
                          onTap: () async {
                            await _handleAddToCart(
                                context, cartProvider, productModel);
                            if (mounted) setState(() {});
                          },
                          child: Container(
                            width: double.infinity,
                            height: 30,
                            decoration: BoxDecoration(
                              color: const Color(0xFF4CAF50),
                              borderRadius: BorderRadius.circular(15),
                              boxShadow: [
                                BoxShadow(
                                  color:
                                      const Color(0xFF4CAF50).withOpacity(0.3),
                                  blurRadius: 6,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.add_rounded,
                                    color: Colors.white, size: 16),
                                const SizedBox(width: 2),
                                Text(
                                  languageProvider.getText('ADD', 'சேர்'),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                        // The one-time tour highlights the first card's ADD
                        final isFirstProduct = _products.isNotEmpty &&
                            identical(product, _products[0]);
                        if (!isFirstProduct) return addButton;
                        return Showcase(
                          key: _tourAddKey,
                          title: languageProvider.getText(
                              'Add to Cart', 'கார்ட்டில் சேர்'),
                          description: languageProvider.getText(
                              'Tap ADD to put this item in your cart. Then use − and + to change the quantity.',
                              'ADD தட்டி பொருளை கார்ட்டில் சேருங்கள். பிறகு − / + மூலம் எண்ணிக்கையை மாற்றலாம்.'),
                          tooltipBackgroundColor: Colors.white,
                          textColor: Colors.grey.shade800,
                          titleTextStyle: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: VillageTheme.primaryGreen,
                          ),
                          descTextStyle:
                              const TextStyle(fontSize: 12, height: 1.5),
                          // Otherwise the tour overlay swallows the tap and
                          // just advances instead of adding the item
                          onTargetClick: () async {
                            await _handleAddToCart(
                                context, cartProvider, productModel);
                            if (mounted) setState(() {});
                          },
                          disposeOnTap: true,
                          child: addButton,
                        );
                      }

                      return Center(
                        child: Container(
                          height: 30,
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: const Color(0xFF4CAF50),
                            borderRadius: BorderRadius.circular(15),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF4CAF50).withOpacity(0.3),
                                blurRadius: 6,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  onTap: () {
                                    cartProvider
                                        .decreaseQuantity(productModel.id);
                                    if (mounted) setState(() {});
                                  },
                                  borderRadius: BorderRadius.circular(13),
                                  child: Container(
                                    width: 26,
                                    height: 26,
                                    alignment: Alignment.center,
                                    child: const Icon(Icons.remove,
                                        color: Colors.white, size: 16),
                                  ),
                                ),
                              ),
                              Container(
                                constraints: const BoxConstraints(minWidth: 26),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 6),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(13),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  '$cartQuantity',
                                  style: const TextStyle(
                                    color: Colors.black87,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  onTap: () async {
                                    await _handleAddToCart(
                                        context, cartProvider, productModel);
                                    if (mounted) setState(() {});
                                  },
                                  borderRadius: BorderRadius.circular(13),
                                  child: Container(
                                    width: 26,
                                    height: 26,
                                    alignment: Alignment.center,
                                    child: const Icon(Icons.add,
                                        color: Colors.white, size: 16),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showProductDetails(
    ProductModel product,
    String weightDisplay,
    double originalPrice,
  ) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setModalState) => Consumer<CartProvider>(
          builder: (context, cartProvider, child) {
            final quantity = cartProvider.getQuantity(product.id);
            final hasDiscount = originalPrice > product.price;

            return SafeArea(
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.82,
                ),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 42,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.grey[300],
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (product.images.isNotEmpty)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: CachedNetworkImage(
                            imageUrl: ImageUrlHelper.getFullImageUrl(
                              product.images.first,
                            ),
                            width: double.infinity,
                            height: 220,
                            fit: BoxFit.contain,
                            errorWidget: (_, __, ___) => Container(
                              height: 220,
                              color: Colors.grey[100],
                              child: const Icon(
                                Icons.inventory_2,
                                size: 64,
                                color: Colors.grey,
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(height: 18),
                      Text(
                        product.name,
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF212121),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        weightDisplay,
                        style: TextStyle(fontSize: 14, color: Colors.grey[600]),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Text(
                            Helpers.formatCurrency(product.price),
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: VillageTheme.primaryGreen,
                            ),
                          ),
                          if (hasDiscount) ...[
                            const SizedBox(width: 10),
                            Text(
                              Helpers.formatCurrency(originalPrice),
                              style: const TextStyle(
                                fontSize: 15,
                                color: Colors.grey,
                                decoration: TextDecoration.lineThrough,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 18),
                      const Text(
                        'Product details',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        product.description.isNotEmpty
                            ? product.description
                            : 'No description available for this product.',
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.4,
                          color: Colors.grey[700],
                        ),
                      ),
                      const SizedBox(height: 22),
                      if (!product.isInStock)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          decoration: BoxDecoration(
                            color: Colors.grey[200],
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Text(
                            'Out of Stock',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        )
                      else if (quantity == 0)
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed: () async {
                              final added = await _addFromProductDetails(
                                sheetContext,
                                cartProvider,
                                product,
                              );
                              if (added && sheetContext.mounted) {
                                setModalState(() {});
                              }
                            },
                            icon: const Icon(Icons.add),
                            label: const Text('ADD'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: VillageTheme.primaryGreen,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                          ),
                        )
                      else
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton.filled(
                              onPressed: () {
                                cartProvider.decreaseQuantity(product.id);
                                setModalState(() {});
                              },
                              icon: const Icon(Icons.remove),
                              style: IconButton.styleFrom(
                                backgroundColor: VillageTheme.primaryGreen,
                                foregroundColor: Colors.white,
                              ),
                            ),
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 24),
                              child: Text(
                                '$quantity',
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            IconButton.filled(
                              onPressed: quantity >= product.stockQuantity
                                  ? null
                                  : () async {
                                      final added =
                                          await _addFromProductDetails(
                                        sheetContext,
                                        cartProvider,
                                        product,
                                      );
                                      if (added && sheetContext.mounted) {
                                        setModalState(() {});
                                      }
                                    },
                              icon: const Icon(Icons.add),
                              style: IconButton.styleFrom(
                                backgroundColor: VillageTheme.primaryGreen,
                                foregroundColor: Colors.white,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<bool> _addFromProductDetails(
    BuildContext sheetContext,
    CartProvider cartProvider,
    ProductModel product,
  ) async {
    final success = await cartProvider.addToCart(product);
    if (success) {
      cartProvider.setShopStatus(
        isOpen: _isShopOpen,
        shopName: _shop?['name'],
        minOrderAmount: (_shop?['minOrderAmount'] as num?)?.toDouble(),
        onlinePaymentEnabled: _shop?['onlinePaymentEnabled'] as bool? ?? true,
      );
      return true;
    }

    if (!sheetContext.mounted) return false;

    final currentShopName = cartProvider.getCurrentShopName();
    if (currentShopName != null && cartProvider.items.isNotEmpty) {
      final replaceCart = await showDialog<bool>(
        context: sheetContext,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Different Shop'),
          content: Text(
            'Your cart contains items from "$currentShopName".\n\n'
            'Clear the cart and add this product from "${product.shopName}"?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: VillageTheme.primaryGreen,
                foregroundColor: Colors.white,
              ),
              child: const Text('Clear Cart & Add'),
            ),
          ],
        ),
      );

      if (replaceCart == true) {
        cartProvider.clearCart();
        final added = await cartProvider.addToCart(
          product,
          clearCartConfirmed: true,
        );
        cartProvider.setShopStatus(
          isOpen: _isShopOpen,
          shopName: _shop?['name'],
          minOrderAmount: (_shop?['minOrderAmount'] as num?)?.toDouble(),
          onlinePaymentEnabled: _shop?['onlinePaymentEnabled'] as bool? ?? true,
        );
        return added;
      }
      return false;
    }

    ScaffoldMessenger.of(sheetContext).showSnackBar(
      SnackBar(
        content: Text('Only ${product.stockQuantity} available'),
        backgroundColor: Colors.orange,
      ),
    );
    return false;
  }

  Future<void> _handleAddToCart(BuildContext context, CartProvider cartProvider,
      ProductModel product) async {
    // Allow adding to cart even when shop is closed
    // Order placement will be blocked at checkout screen

    // Check stock availability before adding
    final currentCartQuantity = cartProvider.getQuantity(product.id);
    final availableStock = product.stockQuantity;

    if (currentCartQuantity >= availableStock) {
      // Stock limit reached — refresh products to get real stock
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Only $availableStock available'),
            backgroundColor: Colors.orange,
            duration: const Duration(seconds: 2),
          ),
        );
      }
      return;
    }

    final success = await cartProvider.addToCart(product);

    if (success) {
      // Store shop open status for checkout validation (no API call needed later)
      cartProvider.setShopStatus(
        isOpen: _isShopOpen,
        shopName: _shop?['name'],
        minOrderAmount: (_shop?['minOrderAmount'] as num?)?.toDouble(),
        onlinePaymentEnabled: _shop?['onlinePaymentEnabled'] as bool? ?? true,
      );

      // First ADD of this product (not stepper +): confirm it and, if the
      // admin has the suggestions sheet enabled, show related products.
      if (currentCartQuantity == 0 && context.mounted) {
        _onFirstAddToCart(product);
      }
    } else {
      // Show dialog for different shop
      if (context.mounted) {
        final currentShopName = cartProvider.getCurrentShopName();
        final shouldClearCart = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Different Shop'),
            content: Text(
                'Your cart contains items from "$currentShopName".\n\n'
                'Adding items from "${product.shopName}" will clear your current cart.\n\n'
                'Do you want to continue?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.of(context).pop(true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4CAF50),
                ),
                child: const Text('Clear Cart & Add'),
              ),
            ],
          ),
        );

        if (shouldClearCart == true) {
          cartProvider.clearCart();
          final addedSuccess =
              await cartProvider.addToCart(product, clearCartConfirmed: true);
          if (addedSuccess) {
            // Store shop open status for new shop
            cartProvider.setShopStatus(
              isOpen: _isShopOpen,
              shopName: _shop?['name'],
              minOrderAmount: (_shop?['minOrderAmount'] as num?)?.toDouble(),
              onlinePaymentEnabled:
                  _shop?['onlinePaymentEnabled'] as bool? ?? true,
            );
          }
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Cart cleared. ${product.name} added to cart'),
                backgroundColor: const Color(0xFF4CAF50),
                duration: const Duration(seconds: 2),
              ),
            );
          }
        }
      }
    }
  }

  // ── Added-to-cart sheet ───────────────────────────────────────────────────

  /// feature_configs.feature_name the super admin toggles under
  /// Admin > Feature Config > "Customer App Sections". Keeps the `section_`
  /// prefix on purpose: /feature-config/app-config only returns nav_/section_
  /// rows and the admin page groups toggles by that prefix.
  static const String _cartSuggestionsFlag = 'section_cart_add_suggestions';

  /// Runs once per product on its FIRST add (not on stepper +). Shows the
  /// "Added to cart" sheet with relevant suggestions, or - when the admin has
  /// switched that sheet off - a plain snackbar with a View cart action so the
  /// customer still gets feedback beyond the floating cart pill.
  void _onFirstAddToCart(ProductModel product) {
    final featureConfig =
        Provider.of<FeatureConfigProvider>(context, listen: false);
    if (featureConfig.isVisible(_cartSuggestionsFlag)) {
      _showAddedToCartSheet(product);
      return;
    }

    final lang = Provider.of<LanguageProvider>(context, listen: false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            '${product.name} ${lang.getText('added to cart', 'கூடையில் சேர்க்கப்பட்டது')}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          backgroundColor: VillageTheme.primaryGreen,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
          action: SnackBarAction(
            label: lang.getText('View cart', 'கூடை'),
            textColor: Colors.white,
            onPressed: () {
              if (mounted) context.push('/customer/cart');
            },
          ),
        ),
      );
  }

  static String? _idOrNull(dynamic value) {
    final s = value?.toString().trim();
    if (s == null || s.isEmpty || s == 'null') return null;
    return s;
  }

  /// Up to [_maxSuggestions] in-stock products from THIS shop worth showing
  /// next to [added], most relevant first. Works off the already-loaded
  /// catalog (no API call) using the category hierarchy the API returns on
  /// every product (masterProduct.category.id / parentId):
  ///   1. same leaf category  - e.g. another "Rice Bag" product
  ///   2. sibling / parent category - e.g. "Millets" when "Rice Bag" was added
  ///   3. fallback when neither exists: the shop's featured products
  /// Inside a tier, products sharing a name word (brand/variant line) and a
  /// similar price come first. The added product and anything already in the
  /// cart are never suggested.
  static const int _maxSuggestions = 6;

  List<dynamic> _suggestionsFor(ProductModel added, CartProvider cart) {
    dynamic raw;
    for (final p in _allProducts) {
      if (p['id'].toString() == added.id) {
        raw = p;
        break;
      }
    }
    final addedCat = raw?['masterProduct']?['category'];
    final addedCatId = _idOrNull(addedCat?['id']);
    final addedCatName = addedCat?['name']?.toString().toLowerCase();
    final addedParentId = _idOrNull(addedCat?['parentId']);

    final candidates = _allProducts.where((p) {
      if (p['id'].toString() == added.id) return false;
      if (p['isAvailable'] == false) return false;
      final stock = int.tryParse(p['stockQuantity']?.toString() ?? '0') ?? 0;
      if (stock <= 0) return false;
      if (cart.getQuantity(p['id'].toString()) > 0) return false;
      return true;
    }).toList();
    if (candidates.isEmpty) return const [];

    // Pack-size/unit words ("1kg", "500g", "2pack") are not real similarity.
    final unitPattern = RegExp(
        r'^\d*(kg|g|gm|ml|ltr|litre|l|pc|pcs|piece|pieces|pack|packs|packet|combo|box)$');
    Set<String> tokensOf(dynamic p) => [
          p?['customName']?.toString(),
          p?['masterProduct']?['name']?.toString(),
          p?['masterProduct']?['nameTamil']?.toString(),
        ]
            .whereType<String>()
            .join(' ')
            .toLowerCase()
            .split(RegExp(r'[^a-z0-9஀-௿]+'))
            .where((t) =>
                t.length >= 3 &&
                !unitPattern.hasMatch(t) &&
                !RegExp(r'^\d+$').hasMatch(t))
            .toSet();
    final addedTokens = tokensOf(raw)
      ..addAll(tokensOf({'customName': added.name}));
    final addedPrice =
        double.tryParse(raw?['price']?.toString() ?? '') ?? added.price;

    int score(dynamic p) {
      final cat = p['masterProduct']?['category'];
      final catId = _idOrNull(cat?['id']);
      final catName = cat?['name']?.toString().toLowerCase();
      final parentId = _idOrNull(cat?['parentId']);

      var s = 0;
      final sameLeaf = (addedCatId != null && catId == addedCatId) ||
          (addedCatName != null &&
              addedCatName.isNotEmpty &&
              catName == addedCatName);
      if (sameLeaf) {
        s = 1000;
      } else if ((addedParentId != null && parentId == addedParentId) ||
          (addedParentId != null && catId == addedParentId) ||
          (addedCatId != null && parentId == addedCatId)) {
        s = 500;
      } else {
        return 0;
      }
      final tokens = tokensOf(p);
      for (final t in addedTokens) {
        if (tokens.contains(t)) s += 3;
      }
      final price = double.tryParse(p['price']?.toString() ?? '') ?? 0.0;
      if (addedPrice > 0 && price > 0) {
        final ratio = price / addedPrice;
        if (ratio >= 0.5 && ratio <= 2.0) s += 1;
      }
      return s;
    }

    final ranked = <MapEntry<int, int>>[];
    for (var i = 0; i < candidates.length; i++) {
      final s = score(candidates[i]);
      if (s > 0) ranked.add(MapEntry(i, s));
    }
    ranked.sort(
        (a, b) => b.value != a.value ? b.value - a.value : a.key - b.key);
    if (ranked.isNotEmpty) {
      return ranked
          .take(_maxSuggestions)
          .map((e) => candidates[e.key])
          .toList();
    }

    // No category relation at all - fall back to the shop's featured picks.
    return candidates
        .where((p) => p['isFeatured'] == true)
        .take(_maxSuggestions)
        .toList();
  }

  ProductModel _suggestionModel(dynamic p, String name, String imageUrl) {
    final price = double.tryParse(p['price']?.toString() ?? '0') ?? 0.0;
    final stock = int.tryParse(p['stockQuantity']?.toString() ?? '0') ?? 0;
    final description = [
      p['customDescription'],
      p['displayDescription'],
      p['description'],
      p['masterProduct']?['description'],
    ]
        .map((value) => value?.toString().trim() ?? '')
        .firstWhere((value) => value.isNotEmpty, orElse: () => '');
    return ProductModel(
      id: p['id'].toString(),
      name: name,
      description: description,
      price: price,
      category: p['masterProduct']?['category']?['name']?.toString() ?? '',
      shopId: _shop?['shopId']?.toString() ?? widget.shopId.toString(),
      shopDatabaseId: _shop?['id'] ?? widget.shopId,
      shopName: _shop?['name']?.toString() ?? 'Shop',
      images: imageUrl.isNotEmpty ? [imageUrl] : [],
      stockQuantity: stock,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
  }

  static String _rupees(double price) =>
      '₹${price.toStringAsFixed(price == price.roundToDouble() ? 0 : 2)}';

  /// Compact "Added to cart" confirmation (thumbnail, name, qty, View cart)
  /// followed - only when there is something relevant - by a horizontal row of
  /// suggestion cards from [_suggestionsFor]. Dismiss with the drag handle,
  /// tapping outside, or "Continue shopping".
  void _showAddedToCartSheet(ProductModel added) {
    final cartProvider = Provider.of<CartProvider>(context, listen: false);
    final languageProvider =
        Provider.of<LanguageProvider>(context, listen: false);
    final suggestions = _suggestionsFor(added, cartProvider);
    final addedImage = added.images.isNotEmpty ? added.images.first : '';

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Consumer<CartProvider>(
          builder: (_, cart, __) {
            final addedQty = cart.getQuantity(added.id);
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(top: 12, bottom: 16),
                    decoration: BoxDecoration(
                      color: Colors.grey[300],
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                // Confirmation row
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          width: 52,
                          height: 52,
                          color: const Color(0xFFF1F3F4),
                          child: addedImage.isNotEmpty
                              ? CachedNetworkImage(
                                  imageUrl: ImageUrlHelper.getFullImageUrl(
                                      addedImage),
                                  fit: BoxFit.cover,
                                  errorWidget: (_, __, ___) => const Icon(
                                      Icons.inventory_2,
                                      color: Colors.grey),
                                )
                              : const Icon(Icons.inventory_2,
                                  color: Colors.grey),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.check_circle_rounded,
                                    size: 16, color: VillageTheme.primaryGreen),
                                const SizedBox(width: 4),
                                Text(
                                  languageProvider.getText(
                                      'Added to cart', 'கூடையில் சேர்க்கப்பட்டது'),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: VillageTheme.primaryGreen,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              added.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF1A1A1A),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${languageProvider.getText('Qty', 'அளவு')} ${addedQty == 0 ? 1 : addedQty}  ·  ${_rupees(added.price)}',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey[600],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      ElevatedButton(
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          if (mounted) context.push('/customer/cart');
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: VillageTheme.primaryGreen,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        child: Text(
                            languageProvider.getText('View cart', 'கூடை')),
                      ),
                    ],
                  ),
                ),
                if (suggestions.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text(
                      languageProvider.getText(
                          'You may also need', 'இதுவும் வேண்டுமா?'),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF1A1A1A),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 188,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: suggestions.length,
                      itemBuilder: (_, index) => _buildSuggestionCard(
                        sheetContext,
                        suggestions[index],
                        cart,
                        languageProvider,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: SizedBox(
                    width: double.infinity,
                    child: TextButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.grey[700],
                        textStyle: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: Text(languageProvider.getText(
                          'Continue shopping', 'தொடர்ந்து வாங்கவும்')),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildSuggestionCard(
    BuildContext sheetContext,
    dynamic p,
    CartProvider cart,
    LanguageProvider languageProvider,
  ) {
    final name = languageProvider.getDisplayName(p);
    final imageUrl = p['primaryImageUrl']?.toString() ??
        p['masterProduct']?['primaryImageUrl']?.toString() ??
        '';
    final originalPrice =
        double.tryParse(p['originalPrice']?.toString() ?? '0') ?? 0.0;
    final baseWeight =
        p['baseWeight'] ?? p['masterProduct']?['baseWeight'] ?? 1;
    final baseUnit = p['baseUnit']?.toString() ??
        p['masterProduct']?['baseUnit']?.toString() ??
        'unit';
    final model = _suggestionModel(p, name, imageUrl);
    final cartQuantity = cart.getQuantity(model.id);

    Future<void> addOne() async {
      if (cartQuantity >= model.stockQuantity) {
        ScaffoldMessenger.of(sheetContext)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text('Only ${model.stockQuantity} available'),
            backgroundColor: Colors.orange,
            duration: const Duration(seconds: 2),
          ));
        return;
      }
      await cart.addToCart(model);
    }

    return Container(
      width: 124,
      margin: const EdgeInsets.only(right: 10),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFFF5F7F8),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE6EAED)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () async {
              Navigator.of(sheetContext).pop();
              await Future<void>.delayed(const Duration(milliseconds: 250));
              if (mounted) {
                _showProductDetails(
                    model, productSizeLabel(baseWeight, baseUnit), originalPrice);
              }
            },
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Container(
                height: 72,
                width: double.infinity,
                color: Colors.white,
                child: imageUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: ImageUrlHelper.getFullImageUrl(imageUrl),
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => const Icon(
                            Icons.inventory_2,
                            color: Colors.grey),
                      )
                    : const Icon(Icons.inventory_2, color: Colors.grey),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            name,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Color(0xFF1A1A1A),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            _rupees(model.price),
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: VillageTheme.primaryGreen,
            ),
          ),
          const Spacer(),
          if (cartQuantity == 0)
            GestureDetector(
              onTap: addOne,
              child: Container(
                width: double.infinity,
                height: 26,
                decoration: BoxDecoration(
                  color: VillageTheme.primaryGreen,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.add_rounded, color: Colors.white, size: 14),
                    Text(
                      'ADD',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            Container(
              height: 26,
              decoration: BoxDecoration(
                color: VillageTheme.primaryGreen,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  InkWell(
                    onTap: () => cart.decreaseQuantity(model.id),
                    borderRadius: BorderRadius.circular(13),
                    child: const SizedBox(
                      width: 30,
                      height: 26,
                      child:
                          Icon(Icons.remove, color: Colors.white, size: 14),
                    ),
                  ),
                  Container(
                    constraints: const BoxConstraints(minWidth: 24),
                    height: 22,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '$cartQuantity',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: addOne,
                    borderRadius: BorderRadius.circular(13),
                    child: const SizedBox(
                      width: 30,
                      height: 26,
                      child: Icon(Icons.add, color: Colors.white, size: 14),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  void _showVoiceSearchDialog() {
    // Navigate to interactive Voice Assistant
    final shopName =
        _shop?['name']?.toString() ?? widget.shop?['name']?.toString();
    context.push('/customer/voice-assistant', extra: {
      'shopId': widget.shopId,
      'shopName': shopName,
    });
  }
}

// Custom floating button location for right-aligned positioning
class _RightFloatingButtonLocation extends FloatingActionButtonLocation {
  const _RightFloatingButtonLocation();

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry scaffoldGeometry) {
    // Calculate position from bottom-right
    final double fabX = scaffoldGeometry.scaffoldSize.width -
        scaffoldGeometry.floatingActionButtonSize.width -
        16.0;
    final double fabY = scaffoldGeometry.scaffoldSize.height -
        scaffoldGeometry.floatingActionButtonSize.height -
        scaffoldGeometry.minInsets.bottom -
        16.0;

    return Offset(fabX, fabY);
  }
}

// Combo card with product image slideshow (2 second interval)
class _ComboCardWithSlideshow extends StatefulWidget {
  final CustomerCombo combo;
  final VoidCallback onTap;

  const _ComboCardWithSlideshow({
    required this.combo,
    required this.onTap,
  });

  @override
  State<_ComboCardWithSlideshow> createState() =>
      _ComboCardWithSlideshowState();
}

class _ComboCardWithSlideshowState extends State<_ComboCardWithSlideshow> {
  late PageController _imagePageController;
  int _currentImageIndex = 0;
  Timer? _imageSlideTimer;
  List<String> _productImages = [];

  @override
  void initState() {
    super.initState();
    _imagePageController = PageController();
    _collectProductImages();
    _startImageSlideshow();
  }

  @override
  void dispose() {
    _imageSlideTimer?.cancel();
    _imagePageController.dispose();
    super.dispose();
  }

  void _collectProductImages() {
    // Collect all product images from combo items
    for (var item in widget.combo.items) {
      if (item.imageUrl != null && item.imageUrl!.isNotEmpty) {
        _productImages.add(ImageUrlHelper.getFullImageUrl(item.imageUrl));
      }
    }
    // Add banner image as fallback if no product images
    if (_productImages.isEmpty && widget.combo.bannerImageUrl != null) {
      _productImages
          .add(ImageUrlHelper.getFullImageUrl(widget.combo.bannerImageUrl));
    }
  }

  void _startImageSlideshow() {
    if (_productImages.length > 1) {
      _imageSlideTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
        if (_imagePageController.hasClients) {
          final nextPage = (_currentImageIndex + 1) % _productImages.length;
          _imagePageController.animateToPage(
            nextPage,
            duration: const Duration(milliseconds: 500),
            curve: Curves.easeInOut,
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bannerImageUrl = widget.combo.bannerImageUrl;
    final hasBannerImage = bannerImageUrl != null && bannerImageUrl.trim().isNotEmpty;

    // Same treatment as the Home screen: a fully-designed banner image reads
    // far better as the whole card than squeezed into the left thumbnail
    // next to separately-rendered name/price text.
    if (hasBannerImage) {
      return GestureDetector(
        onTap: widget.onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.1),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: CachedNetworkImage(
              imageUrl: ImageUrlHelper.getFullImageUrl(bannerImageUrl),
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              fadeInDuration: const Duration(milliseconds: 150),
              placeholder: (_, __) => Container(
                color: const Color(0xFF2E7D32).withOpacity(0.08),
                alignment: Alignment.center,
                child: const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Color(0x802E7D32)),
                ),
              ),
              errorWidget: (_, __, ___) => const SizedBox(),
            ),
          ),
        ),
      );
    }

    return GestureDetector(
      onTap: widget.onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.1),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            // Left side - Product Image Slideshow
            Container(
              width: 120,
              decoration: const BoxDecoration(
                color: Color(0xFF1B4332),
                borderRadius:
                    BorderRadius.horizontal(left: Radius.circular(16)),
              ),
              child: Stack(
                children: [
                  // Product Image Slideshow
                  ClipRRect(
                    borderRadius: const BorderRadius.horizontal(
                        left: Radius.circular(16)),
                    child: _productImages.isNotEmpty
                        ? PageView.builder(
                            controller: _imagePageController,
                            onPageChanged: (index) {
                              setState(() {
                                _currentImageIndex = index;
                              });
                            },
                            itemCount: _productImages.length,
                            itemBuilder: (context, index) {
                              return Image.network(
                                _productImages[index],
                                width: 120,
                                height: double.infinity,
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) =>
                                    Center(
                                  child: Icon(Icons.card_giftcard,
                                      color: Colors.white.withOpacity(0.5),
                                      size: 40),
                                ),
                              );
                            },
                          )
                        : Center(
                            child: Icon(Icons.card_giftcard,
                                color: Colors.white.withOpacity(0.5), size: 40),
                          ),
                  ),
                  // Discount Badge
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.orange[600],
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${widget.combo.discountPercentage.toStringAsFixed(0)}% OFF',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ),
                  // Image indicator dots
                  if (_productImages.length > 1)
                    Positioned(
                      bottom: 8,
                      left: 0,
                      right: 0,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(
                          _productImages.length,
                          (index) => Container(
                            width: 6,
                            height: 6,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _currentImageIndex == index
                                  ? Colors.white
                                  : Colors.white.withOpacity(0.4),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            // Right side - Details
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      widget.combo.name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (widget.combo.nameTamil != null)
                      Text(
                        widget.combo.nameTamil!,
                        style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    const SizedBox(height: 4),
                    Text(
                      '${widget.combo.itemCount} items included',
                      style: TextStyle(color: Colors.grey[500], fontSize: 11),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        // scaleDown instead of ellipsis - "₹2875" shrinking a
                        // little beats it truncating to "₹2..."
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Row(
                              children: [
                                Text(
                                  '₹${widget.combo.comboPrice.toStringAsFixed(0)}',
                                  style: const TextStyle(
                                    color: Color(0xFF2E7D32),
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '₹${widget.combo.originalPrice.toStringAsFixed(0)}',
                                  style: TextStyle(
                                    color: Colors.grey[400],
                                    fontSize: 12,
                                    decoration: TextDecoration.lineThrough,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: widget.onTap,
                            borderRadius: BorderRadius.circular(16),
                            splashColor: Colors.white.withOpacity(0.3),
                            highlightColor: Colors.white.withOpacity(0.1),
                            child: Ink(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFF2E7D32),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: const Text('View',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One vegetable sold in several pack sizes ("Tomato 1kg/500g/250g") -
/// groups the underlying products so the browse grid shows a single card.
class _VariantGroup {
  _VariantGroup(this.baseName);

  final String baseName;
  final List<Map<String, dynamic>> variants = [];
  final List<String> labels = [];
  final List<double> grams = [];

  void add(Map<String, dynamic> product, String label, double weightGrams) {
    variants.add(product);
    labels.add(label);
    grams.add(weightGrams);
  }

  void sortByWeight() {
    final order = List<int>.generate(variants.length, (i) => i)
      ..sort((a, b) => grams[a].compareTo(grams[b]));
    final v = List.of(variants);
    final l = List.of(labels);
    final g = List.of(grams);
    for (var i = 0; i < order.length; i++) {
      variants[i] = v[order[i]];
      labels[i] = l[order[i]];
      grams[i] = g[order[i]];
    }
  }
}
