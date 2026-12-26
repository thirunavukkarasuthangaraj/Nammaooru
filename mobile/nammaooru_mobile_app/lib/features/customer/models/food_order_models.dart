// Data shapes for a shop's bulk food ordering: packs for a small group and
// per-head meal plans for a function. Everything a shop sells this way is veg.
///
// The JSON keys here are the contract with the backend. Keep the two in step.

/// A ready pack at a fixed price that feeds a fixed number of people,
/// e.g. "Sambar Sadam, serves 10, Rs 1000". Buying two feeds twenty.
class FoodPack {
  final String id;
  final String name;
  final String? nameTamil;
  final String? description;

  /// 'rice', 'mix', 'tiffin' or 'sweet' - drives the filter chips.
  final String category;

  /// How many people one pack feeds.
  final int serves;

  /// Price of one whole pack, not per person.
  final double price;

  /// Shown when there is no photo.
  final String emoji;
  final String? imageUrl;

  /// What is inside a mix pack. Empty for a single-dish pack.
  final List<String> items;

  const FoodPack({
    required this.id,
    required this.name,
    this.nameTamil,
    this.description,
    required this.category,
    required this.serves,
    required this.price,
    this.emoji = '🍛',
    this.imageUrl,
    this.items = const [],
  });

  bool get isMix => category == 'mix';

  double get pricePerPerson => serves > 0 ? price / serves : price;

  factory FoodPack.fromJson(Map<String, dynamic> json) => FoodPack(
        id: json['id'].toString(),
        name: json['name']?.toString() ?? '',
        nameTamil: json['nameTamil']?.toString(),
        description: json['description']?.toString(),
        category: json['category']?.toString() ?? 'rice',
        serves: (json['serves'] as num?)?.toInt() ?? 10,
        price: (json['price'] as num?)?.toDouble() ?? 0,
        emoji: json['emoji']?.toString() ?? '🍛',
        imageUrl: json['imageUrl']?.toString(),
        items: (json['items'] as List?)?.map((e) => e.toString()).toList() ??
            const [],
      );
}

/// A full menu for a function, priced per guest.
class MealPlan {
  final String id;
  final String name;
  final String? nameTamil;
  final String? tagline;
  final double pricePerHead;
  final List<String> items;
  final bool popular;
  final String emoji;

  const MealPlan({
    required this.id,
    required this.name,
    this.nameTamil,
    this.tagline,
    required this.pricePerHead,
    this.items = const [],
    this.popular = false,
    this.emoji = '🍽️',
  });

  factory MealPlan.fromJson(Map<String, dynamic> json) => MealPlan(
        id: json['id'].toString(),
        name: json['name']?.toString() ?? '',
        nameTamil: json['nameTamil']?.toString(),
        tagline: json['tagline']?.toString(),
        pricePerHead: (json['pricePerHead'] as num?)?.toDouble() ?? 0,
        items: (json['items'] as List?)?.map((e) => e.toString()).toList() ??
            const [],
        popular: json['popular'] == true,
        emoji: json['emoji']?.toString() ?? '🍽️',
      );
}

/// One thing priced per guest: a dish for a build-your-own menu (rice, curd,
/// pickle) or an extra on top of a meal plan (ice cream, serving staff).
class FoodAddOn {
  final String id;
  final String name;
  final String? nameTamil;
  final double pricePerHead;
  final String emoji;
  final String? imageUrl;

  const FoodAddOn({
    required this.id,
    required this.name,
    this.nameTamil,
    required this.pricePerHead,
    this.emoji = '➕',
    this.imageUrl,
  });

  factory FoodAddOn.fromJson(Map<String, dynamic> json) => FoodAddOn(
        id: json['id'].toString(),
        name: json['name']?.toString() ?? '',
        nameTamil: json['nameTamil']?.toString(),
        pricePerHead: (json['pricePerHead'] as num?)?.toDouble() ?? 0,
        emoji: json['emoji']?.toString() ?? '➕',
        imageUrl: json['imageUrl']?.toString(),
      );
}

/// A head-count discount for function orders: from [minGuests] guests the
/// per-guest price drops by [percentOff]. The biggest tier reached wins.
class PriceTier {
  final int minGuests;
  final double percentOff;

  const PriceTier({required this.minGuests, required this.percentOff});

  factory PriceTier.fromJson(Map<String, dynamic> json) => PriceTier(
        minGuests: (json['minGuests'] as num?)?.toInt() ?? 0,
        percentOff: (json['percentOff'] as num?)?.toDouble() ?? 0,
      );
}

/// Everything one shop offers for bulk food ordering.
class FoodMenu {
  /// False when the shop does not take bulk food orders.
  final bool enabled;
  final List<FoodPack> packs;
  final List<MealPlan> plans;
  final List<FoodAddOn> addOns;

  /// Dishes a customer can pick one by one to build their own function menu.
  final List<FoodAddOn> dishes;

  /// Head-count discounts for function orders. Empty means one flat price.
  final List<PriceTier> priceTiers;

  /// Smallest gap between now and the time the food is needed.
  final int packNoticeHours;
  final int functionNoticeHours;

  final int minFunctionGuests;

  /// How far ahead a date can be booked.
  final int maxDaysAhead;

  const FoodMenu({
    this.enabled = false,
    this.packs = const [],
    this.plans = const [],
    this.addOns = const [],
    this.dishes = const [],
    this.priceTiers = const [],
    this.packNoticeHours = 6,
    this.functionNoticeHours = 72,
    this.minFunctionGuests = 50,
    this.maxDaysAhead = 60,
  });

  /// The discount a function for [guests] people has earned.
  double percentOffFor(int guests) {
    var best = 0.0;
    var bestMin = -1;
    for (final t in priceTiers) {
      if (guests >= t.minGuests && t.minGuests > bestMin) {
        bestMin = t.minGuests;
        best = t.percentOff;
      }
    }
    return best;
  }

  /// The next tier this head count has not reached yet, if any.
  PriceTier? nextTierAfter(int guests) {
    PriceTier? next;
    for (final t in priceTiers) {
      if (t.minGuests > guests &&
          (next == null || t.minGuests < next.minGuests)) {
        next = t;
      }
    }
    return next;
  }

  /// Whether there is anything to order.
  bool get hasAnything => enabled && (packs.isNotEmpty || plans.isNotEmpty);

  factory FoodMenu.fromJson(Map<String, dynamic> json) {
    List<T> list<T>(String key, T Function(Map<String, dynamic>) parse) =>
        (json[key] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map(parse)
            .toList() ??
        <T>[];

    return FoodMenu(
      enabled: json['enabled'] == true,
      packs: list('packs', FoodPack.fromJson),
      plans: list('plans', MealPlan.fromJson),
      addOns: list('addOns', FoodAddOn.fromJson),
      dishes: list('dishes', FoodAddOn.fromJson),
      priceTiers: list('priceTiers', PriceTier.fromJson),
      packNoticeHours: (json['packNoticeHours'] as num?)?.toInt() ?? 6,
      functionNoticeHours: (json['functionNoticeHours'] as num?)?.toInt() ?? 72,
      minFunctionGuests: (json['minFunctionGuests'] as num?)?.toInt() ?? 50,
      maxDaysAhead: (json['maxDaysAhead'] as num?)?.toInt() ?? 60,
    );
  }
}

/// What the customer sends. One of two shapes, told apart by [mode]:
///  - PACK: [packLines] holds the packs and how many of each
///  - FUNCTION: [guests], [addOnIds], [eventType] and either a ready [planId]
///    or, for a build-your-own menu, [dishIds] with no plan
class FoodOrderRequest {
  final int shopId;

  /// 'PACK' or 'FUNCTION'
  final String mode;

  /// packId -> number of packs
  final Map<String, int> packLines;

  final String? planId;

  /// Dishes picked one by one. Used only when there is no [planId].
  final List<String> dishIds;
  final int? guests;
  final List<String> addOnIds;
  final String? eventType;

  /// When the food is needed.
  final DateTime neededAt;

  /// 'HOME_DELIVERY' or 'SELF_PICKUP' - the same values the order API uses.
  final String deliveryType;
  final String? address;
  final String? notes;

  /// The total the app showed. The server must work out its own and never
  /// trust this one; it is sent only so a mismatch can be spotted.
  final double estimatedTotal;

  const FoodOrderRequest({
    required this.shopId,
    required this.mode,
    this.packLines = const {},
    this.planId,
    this.dishIds = const [],
    this.guests,
    this.addOnIds = const [],
    this.eventType,
    required this.neededAt,
    required this.deliveryType,
    this.address,
    this.notes,
    required this.estimatedTotal,
  });

  Map<String, dynamic> toJson() => {
        'shopId': shopId,
        'mode': mode,
        if (mode == 'PACK')
          'packs': packLines.entries
              .map((e) => {'packId': e.key, 'quantity': e.value})
              .toList(),
        if (mode == 'FUNCTION') ...{
          'planId': planId,
          'dishIds': dishIds,
          'guests': guests,
          'addOnIds': addOnIds,
          'eventType': eventType,
        },
        'neededAt': neededAt.toIso8601String(),
        'deliveryType': deliveryType,
        'address': address,
        'notes': notes,
        'estimatedTotal': estimatedTotal,
      };
}

class FoodOrderResult {
  final bool success;
  final String message;

  /// The request number to show the customer, when the server gives one.
  final String? reference;

  const FoodOrderResult({
    required this.success,
    required this.message,
    this.reference,
  });
}
