import '../features/customer/models/food_order_models.dart';
import '../features/customer/services/food_order_service.dart';

/// Developer preview of the bulk food ordering screen.
///
/// Off unless the app is started with `--dart-define=FOOD_ORDER_PREVIEW=true`,
/// which adds the route `/dev/food-order`. Nothing here is reachable in a normal
/// build, and no order placed in the preview is sent anywhere. The same menu is
/// the fixture for the widget tests.
const bool kFoodOrderPreview = bool.fromEnvironment('FOOD_ORDER_PREVIEW');

class PreviewFoodOrderService extends FoodOrderService {
  @override
  Future<FoodMenu> getMenu(int shopId) async => previewFoodMenu;

  @override
  Future<FoodOrderResult> placeOrder(FoodOrderRequest request) async {
    await Future.delayed(const Duration(milliseconds: 700));
    return const FoodOrderResult(
      success: true,
      message: 'Preview only: this order was not sent to any shop.',
    );
  }
}

// Made-up dishes and prices, for looking at the screen only.
const FoodMenu previewFoodMenu = FoodMenu(
  enabled: true,
  packNoticeHours: 6,
  functionNoticeHours: 72,
  minFunctionGuests: 50,
  maxDaysAhead: 60,
  priceTiers: [
    PriceTier(minGuests: 100, percentOff: 5),
    PriceTier(minGuests: 200, percentOff: 10),
    PriceTier(minGuests: 500, percentOff: 15),
  ],
  dishes: [
    FoodAddOn(
        id: 'd-rice',
        name: 'White Rice',
        nameTamil: 'சாதம்',
        pricePerHead: 20,
        emoji: '🍚'),
    FoodAddOn(
        id: 'd-mushroom-rice',
        name: 'Mushroom Rice',
        nameTamil: 'காளான் சாதம்',
        pricePerHead: 45,
        emoji: '🍄'),
    FoodAddOn(
        id: 'd-veg-biryani',
        name: 'Veg Biryani',
        nameTamil: 'வெஜ் பிரியாணி',
        pricePerHead: 50,
        emoji: '🥗'),
    FoodAddOn(
        id: 'd-sambar',
        name: 'Sambar',
        nameTamil: 'சாம்பார்',
        pricePerHead: 15,
        emoji: '🍲'),
    FoodAddOn(
        id: 'd-rasam',
        name: 'Rasam',
        nameTamil: 'ரசம்',
        pricePerHead: 10,
        emoji: '🥣'),
    FoodAddOn(
        id: 'd-curd',
        name: 'Curd',
        nameTamil: 'தயிர்',
        pricePerHead: 10,
        emoji: '🥛'),
    FoodAddOn(
        id: 'd-pickle',
        name: 'Pickle',
        nameTamil: 'ஊறுகாய்',
        pricePerHead: 3,
        emoji: '🥒'),
    FoodAddOn(
        id: 'd-poriyal',
        name: 'Poriyal',
        nameTamil: 'பொரியல்',
        pricePerHead: 12,
        emoji: '🥬'),
    FoodAddOn(
        id: 'd-kootu',
        name: 'Kootu',
        nameTamil: 'கூட்டு',
        pricePerHead: 12,
        emoji: '🫛'),
    FoodAddOn(
        id: 'd-appalam',
        name: 'Appalam',
        nameTamil: 'அப்பளம்',
        pricePerHead: 4,
        emoji: '🫓'),
    FoodAddOn(
        id: 'd-vadai',
        name: 'Vadai',
        nameTamil: 'வடை',
        pricePerHead: 10,
        emoji: '🍩'),
    FoodAddOn(
        id: 'd-payasam',
        name: 'Payasam',
        nameTamil: 'பாயசம்',
        pricePerHead: 12,
        emoji: '🍮'),
  ],
  packs: [
    FoodPack(
      id: 'sambar-sadam',
      name: 'Sambar Sadam',
      nameTamil: 'சாம்பார் சாதம்',
      description: 'Rice cooked with dal and vegetables, with appalam',
      category: 'rice',
      serves: 10,
      price: 1000,
      emoji: '🍛',
    ),
    FoodPack(
      id: 'curd-rice',
      name: 'Curd Rice',
      nameTamil: 'தயிர் சாதம்',
      description: 'Cool curd rice with pickle',
      category: 'rice',
      serves: 10,
      price: 800,
      emoji: '🍚',
    ),
    FoodPack(
      id: 'lemon-rice',
      name: 'Lemon Rice',
      nameTamil: 'எலுமிச்சை சாதம்',
      description: 'Tangy lemon rice with peanuts',
      category: 'rice',
      serves: 10,
      price: 800,
      emoji: '🍋',
    ),
    FoodPack(
      id: 'tamarind-rice',
      name: 'Tamarind Rice',
      nameTamil: 'புளியோதரை',
      description: 'Temple-style puliyodarai',
      category: 'rice',
      serves: 10,
      price: 850,
      emoji: '🥘',
    ),
    FoodPack(
      id: 'tomato-rice',
      name: 'Tomato Rice',
      nameTamil: 'தக்காளி சாதம்',
      description: 'Spiced tomato rice with raita',
      category: 'rice',
      serves: 10,
      price: 850,
      emoji: '🍅',
    ),
    FoodPack(
      id: 'veg-biryani',
      name: 'Veg Biryani',
      nameTamil: 'வெஜ் பிரியாணி',
      description: 'With onion raita and brinjal gravy',
      category: 'rice',
      serves: 10,
      price: 1400,
      emoji: '🥗',
    ),
    FoodPack(
      id: 'variety-rice-mix',
      name: 'Variety Rice Mix',
      nameTamil: 'கலவை சாதம் மிக்ஸ்',
      description: 'Three rices in one pack',
      category: 'mix',
      serves: 10,
      price: 1100,
      emoji: '🍱',
      items: ['Sambar Sadam', 'Lemon Rice', 'Curd Rice', 'Appalam', 'Pickle'],
    ),
    FoodPack(
      id: 'mini-meals-mix',
      name: 'Mini Meals Mix',
      nameTamil: 'மினி மீல்ஸ் மிக்ஸ்',
      description: 'A small full meal for each person',
      category: 'mix',
      serves: 10,
      price: 1300,
      emoji: '🍽️',
      items: [
        'Sambar Sadam',
        'Curd Rice',
        'Poriyal',
        'Vadai',
        'Appalam',
        'Sweet'
      ],
    ),
    FoodPack(
      id: 'idli-pack',
      name: 'Idli with Sambar',
      nameTamil: 'இட்லி சாம்பார்',
      description: '40 idlis with sambar and two chutneys',
      category: 'tiffin',
      serves: 10,
      price: 600,
      emoji: '🫓',
    ),
    FoodPack(
      id: 'pongal-vadai',
      name: 'Pongal & Vadai',
      nameTamil: 'பொங்கல் வடை',
      description: 'Ven pongal, medu vadai, sambar and chutney',
      category: 'tiffin',
      serves: 10,
      price: 900,
      emoji: '🥣',
    ),
    FoodPack(
      id: 'kesari',
      name: 'Rava Kesari',
      nameTamil: 'ரவா கேசரி',
      description: 'Ghee kesari with cashew',
      category: 'sweet',
      serves: 10,
      price: 400,
      emoji: '🍮',
    ),
    FoodPack(
      id: 'payasam',
      name: 'Semiya Payasam',
      nameTamil: 'சேமியா பாயசம்',
      description: 'Milk payasam with raisins',
      category: 'sweet',
      serves: 10,
      price: 450,
      emoji: '🥛',
    ),
  ],
  plans: [
    MealPlan(
      id: 'tiffin',
      name: 'Morning Tiffin',
      nameTamil: 'காலை டிபன்',
      tagline: 'For a morning function',
      pricePerHead: 80,
      emoji: '🌅',
      items: [
        'Idli',
        'Pongal',
        'Vadai',
        'Kesari',
        'Sambar',
        'Chutney',
        'Coffee'
      ],
    ),
    MealPlan(
      id: 'mini-meals',
      name: 'Mini Meals',
      nameTamil: 'மினி மீல்ஸ்',
      tagline: 'Simple and filling',
      pricePerHead: 100,
      emoji: '🍛',
      items: [
        'Rice',
        'Sambar',
        'Rasam',
        'Poriyal',
        'Appalam',
        'Buttermilk',
        'Pickle'
      ],
    ),
    MealPlan(
      id: 'full-meals',
      name: 'Full Leaf Meals',
      nameTamil: 'வாழை இலை சாப்பாடு',
      tagline: 'Traditional banana-leaf lunch',
      pricePerHead: 140,
      popular: true,
      emoji: '🍃',
      items: [
        'Rice',
        'Sambar',
        'Rasam',
        'Kootu',
        '2 Poriyal',
        'Vadai',
        'Payasam',
        'Appalam',
        'Curd',
        'Pickle',
        'Banana'
      ],
    ),
    MealPlan(
      id: 'special-feast',
      name: 'Special Feast',
      nameTamil: 'சிறப்பு விருந்து',
      tagline: 'For weddings and big days',
      pricePerHead: 190,
      emoji: '🎉',
      items: [
        'Veg Biryani',
        'Rice',
        'Sambar',
        'Mor Kuzhambu',
        'Rasam',
        'Kootu',
        '2 Poriyal',
        'Vadai',
        'Sweet',
        'Payasam',
        'Appalam',
        'Curd',
        'Beeda'
      ],
    ),
  ],
  addOns: [
    FoodAddOn(
        id: 'extra-sweet',
        name: 'Extra sweet',
        nameTamil: 'கூடுதல் இனிப்பு',
        pricePerHead: 15,
        emoji: '🍬'),
    FoodAddOn(
        id: 'vadai',
        name: 'Vadai',
        nameTamil: 'வடை',
        pricePerHead: 10,
        emoji: '🍩'),
    FoodAddOn(
        id: 'ice-cream',
        name: 'Ice cream',
        nameTamil: 'ஐஸ்கிரீம்',
        pricePerHead: 20,
        emoji: '🍨'),
    FoodAddOn(
        id: 'water',
        name: 'Water bottle',
        nameTamil: 'தண்ணீர் பாட்டில்',
        pricePerHead: 10,
        emoji: '💧'),
    FoodAddOn(
        id: 'leaf-service',
        name: 'Serving staff',
        nameTamil: 'பரிமாறும் ஆட்கள்',
        pricePerHead: 12,
        emoji: '🧑‍🍳'),
  ],
);
