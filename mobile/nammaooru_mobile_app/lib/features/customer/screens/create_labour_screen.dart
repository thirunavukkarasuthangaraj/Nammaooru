import '../../../shared/widgets/gentle_motion.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/village_theme.dart';
import '../../../core/services/location_service.dart';
import '../../../core/api/api_client.dart';
import '../../../core/storage/local_storage.dart';
import '../../../core/localization/language_provider.dart';
import '../services/labour_service.dart';
import '../widgets/post_payment_handler.dart';
import '../widgets/voice_input_button.dart';
import '../../../core/utils/image_compressor.dart';
import '../../../core/utils/form_validators.dart';
import '../../../shared/widgets/location_autocomplete_field.dart';
import '../../../services/post_config_service.dart';

class CreateLabourScreen extends StatefulWidget {
  final String? initialCategory;

  const CreateLabourScreen({super.key, this.initialCategory});

  @override
  State<CreateLabourScreen> createState() => _CreateLabourScreenState();
}

class _CreateLabourScreenState extends State<CreateLabourScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _experienceController = TextEditingController();
  final _customCategoryController = TextEditingController();
  final _ratePerDayController = TextEditingController();
  final _ratePerHourController = TextEditingController();
  final _rateController = TextEditingController();
  final _locationController = TextEditingController();
  final _descriptionController = TextEditingController();
  final LabourService _labourService = LabourService();

  String _selectedCategory = 'GENERAL_LABOUR';
  final List<File> _selectedImages = [];
  int _maxImages = 3;
  bool _isSubmitting = false;
  bool _wantsBanner = false;
  int? _paidTokenId;
  double? _latitude;
  double? _longitude;

  static const Color _labourBlue = Color(0xFF1565C0);

  static const Map<String, String> _categories = {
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
    'OTHER': 'Other (type your skill)',
  };

  static const Map<String, String> _categoryTamil = {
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
    'OTHER': 'மற்றவை (உங்கள் தொழிலை எழுதுங்கள்)',
  };

  @override
  void initState() {
    super.initState();
    if (widget.initialCategory != null &&
        _categories.containsKey(widget.initialCategory)) {
      _selectedCategory = widget.initialCategory!;
    }
    _prefillData();
    _loadImageLimit();
  }

  Future<void> _loadImageLimit() async {
    await PostConfigService.instance.fetch();
    if (mounted) {
      setState(() {
        _maxImages = PostConfigService.instance.imageLimit;
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _experienceController.dispose();
    _customCategoryController.dispose();
    _ratePerDayController.dispose();
    _ratePerHourController.dispose();
    _rateController.dispose();
    _locationController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  void _prefillData() {
    final phone = LocalStorage.getString('phoneNumber');
    if (phone != null && phone.isNotEmpty) {
      _phoneController.text = FormValidators.normalizeIndianMobile(phone);
    } else {
      _fetchPhoneFromProfile();
    }
    _getLocation();
  }

  Future<void> _fetchPhoneFromProfile() async {
    try {
      final response = await ApiClient.get('/users/me');
      if (response.statusCode == 200) {
        final data = response.data;
        if (data is Map<String, dynamic> && data['statusCode'] == '0000') {
          final userData = data['data'];
          final phone =
              userData['mobileNumber'] ?? userData['phoneNumber'] ?? '';
          if (phone.toString().isNotEmpty && mounted) {
            final normalizedPhone = FormValidators.normalizeIndianMobile(phone);
            setState(() {
              _phoneController.text = normalizedPhone;
            });
            await LocalStorage.setString('phoneNumber', normalizedPhone);
          }
        }
      }
    } catch (e) {
      debugPrint('Error fetching phone from profile: $e');
    }
  }

  Future<void> _getLocation() async {
    try {
      final position = await LocationService.instance.getCurrentPosition();
      if (position != null &&
          position.latitude != null &&
          position.longitude != null) {
        _latitude = position.latitude;
        _longitude = position.longitude;
        final addressFuture = LocationService.instance.getAddressFromCoordinates(
          position.latitude!,
          position.longitude!,
        );
        final address = await addressFuture;
        if (address != null && mounted) {
          final name = address['name'] ?? address['subLocality'] ?? '';
          final city = address['locality'] ?? '';
          final label = name;
          setState(() {
            if (label.isNotEmpty && city.isNotEmpty && label != city) {
              _locationController.text = '$label, $city';
            } else if (label.isNotEmpty) {
              _locationController.text = label;
            } else if (city.isNotEmpty) {
              _locationController.text = city;
            }
          });
        }
      }
    } catch (e) {
      // Location is optional, silently fail
    }
  }

  Future<void> _pickImageFromCamera() async {
    if (_selectedImages.length >= _maxImages) {
      _showMaxImagesMessage();
      return;
    }
    try {
      final picker = ImagePicker();
      // No maxWidth/maxHeight/imageQuality here — those force image_picker's
      // own native resize into a cache file ("scaled_*.jpg") that races with
      // reads on some OEM builds (Samsung and others), causing
      // PathNotFoundException. ImageCompressor below handles resizing instead.
      final pickedFile = await picker.pickImage(
        source: ImageSource.camera,
      );
      if (pickedFile != null && mounted) {
        final compressed = await ImageCompressor.compressXFile(pickedFile);
        setState(() {
          _selectedImages.add(File(compressed.path));
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error picking image: $e')),
        );
      }
    }
  }

  Future<void> _pickImagesFromGallery() async {
    if (_selectedImages.length >= _maxImages) {
      _showMaxImagesMessage();
      return;
    }
    try {
      final picker = ImagePicker();
      final remaining = _maxImages - _selectedImages.length;
      // See _pickImageFromCamera — no native resize params, ImageCompressor handles it.
      final pickedFiles = await picker.pickMultiImage();
      if (pickedFiles.isNotEmpty && mounted) {
        final toAdd = pickedFiles.take(remaining).toList();
        final compressed = await ImageCompressor.compressMultiple(toAdd);
        setState(() {
          _selectedImages.addAll(compressed.map((f) => File(f.path)).toList());
        });
        if (pickedFiles.length > remaining) {
          _showMaxImagesMessage();
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error picking images: $e')),
        );
      }
    }
  }

  void _showMaxImagesMessage() {
    final langProvider = Provider.of<LanguageProvider>(context, listen: false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(langProvider.getText(
          'Maximum $_maxImages images allowed',
          'அதிகபட்சம் $_maxImages புகைப்படங்கள் அனுமதிக்கப்படும்',
        )),
        backgroundColor: Colors.orange,
      ),
    );
  }

  void _showImageSourceDialog() {
    final langProvider = Provider.of<LanguageProvider>(context, listen: false);
    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt),
              title:
                  Text(langProvider.getText('Take Photo', 'புகைப்படம் எடுக்க')),
              onTap: () {
                Navigator.pop(context);
                _pickImageFromCamera();
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: Text(langProvider.getText(
                  'Choose from Gallery', 'கேலரியிலிருந்து தேர்வு செய்க')),
              onTap: () {
                Navigator.pop(context);
                _pickImagesFromGallery();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submitPost({int? paidTokenId, bool isBanner = false}) async {
    if (!_formKey.currentState!.validate()) return;

    if (_wantsBanner && paidTokenId == null && _paidTokenId == null) {
      _handleBannerPayment();
      return;
    }

    final tokenToUse = paidTokenId ?? _paidTokenId;
    final bannerFlag = isBanner || _wantsBanner;

    setState(() {
      _isSubmitting = true;
    });

    try {
      final result = await _labourService.createPost(
        name: _nameController.text.trim(),
        phone: _phoneController.text.trim(),
        category: _selectedCategory,
        customCategory: _selectedCategory == 'OTHER' ? _customCategoryController.text.trim() : null,
        ratePerDay: double.tryParse(_ratePerDayController.text.trim()),
        ratePerHour: double.tryParse(_ratePerHourController.text.trim()),
        rateInfo: _rateController.text.trim(),
        experience: _experienceController.text.trim(),
        location: _locationController.text.trim(),
        description: _descriptionController.text.trim(),
        imagePaths: _selectedImages.isNotEmpty
            ? _selectedImages.map((f) => f.path).toList()
            : null,
        latitude: _latitude,
        longitude: _longitude,
        paidTokenId: tokenToUse,
        isBanner: bannerFlag,
      );

      if (mounted) {
        if (result['success'] == true) {
          _paidTokenId = null;
          _showSuccessDialog();
        } else if (PostPaymentHandler.isLimitReached(result)) {
          setState(() {
            _isSubmitting = false;
          });
          _handleLimitReached();
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(result['message'] ?? 'Failed to submit listing'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  void _handleLimitReached() {
    final handler = PostPaymentHandler(
      context: context,
      postType: 'LABOURS',
      onPaymentSuccess: () {},
      onTokenReceived: (tokenId) {
        _paidTokenId = tokenId;
        _submitPost(paidTokenId: tokenId);
      },
      onPaymentCancelled: () {
        if (mounted)
          setState(() {
            _isSubmitting = false;
          });
      },
    );
    handler.startPayment();
  }

  void _handleBannerPayment() {
    final handler = PostPaymentHandler(
      context: context,
      postType: 'LABOURS',
      onPaymentSuccess: () {},
      onTokenReceived: (tokenId) {
        _paidTokenId = tokenId;
        _submitPost(paidTokenId: tokenId, isBanner: true);
      },
      onPaymentCancelled: () {
        if (mounted)
          setState(() {
            _isSubmitting = false;
          });
      },
    );
    handler.startPayment(includeBanner: true);
  }

  void _showSuccessDialog() {
    final langProvider = Provider.of<LanguageProvider>(context, listen: false);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SuccessPop(color: Color(0xFF1565C0)),
            const SizedBox(height: 16),
            Text(
              langProvider.getText(
                  'Listing Submitted!', 'பதிவு சமர்ப்பிக்கப்பட்டது!'),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              langProvider.getText(
                'Your labour listing has been submitted and is now visible to others.',
                'உங்கள் தொழிலாளர் பதிவு சமர்ப்பிக்கப்பட்டது, இப்போது மற்றவர்களுக்குத் தெரியும்.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey[600]),
            ),
          ],
        ),
      ),
    );

    Timer(const Duration(seconds: 3), () {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop(); // Close dialog
        Future.delayed(const Duration(milliseconds: 150), () {
          if (mounted) {
            Navigator.of(context).pop(true); // Go back to labour screen
          }
        });
      }
    });
  }

  void _showHelpGuide(LanguageProvider langProvider) {
    final isTamil = langProvider.showTamil;
    final steps = [
      {
        'icon': Icons.camera_alt_outlined,
        'color': Colors.blue.shade600,
        'title': isTamil ? '1. புகைப்படம் (விருப்பம்)' : '1. Photos (Optional)',
        'desc': isTamil
            ? 'தொழிலாளரின் வேலை செய்யும் புகைப்படம் சேர்த்தால் வாடிக்கையாளர்கள் நம்பிக்கையாக தொடர்பு கொள்வார்கள்.'
            : 'Add a work photo of the worker. It builds trust and gets more inquiries.'
      },
      {
        'icon': Icons.person_outline,
        'color': Colors.orange.shade600,
        'title': isTamil ? '2. தொழிலாளர் பெயர்' : '2. Worker Name',
        'desc': isTamil
            ? 'தொழிலாளரின் பெயரை உள்ளிடவும் (அதிகபட்சம் 3 வார்த்தைகள்). குரல் பொத்தானை பயன்படுத்தி சொல்லலாம்.'
            : 'Enter the worker\'s name (max 3 words). Use the mic button to speak.'
      },
      {
        'icon': Icons.construction_outlined,
        'color': Colors.teal.shade600,
        'title': isTamil ? '3. திறன் வகை' : '3. Skill Category',
        'desc': isTamil
            ? 'பெயிண்டர், தச்சர், எலக்ட்ரீஷியன், மெக்கானிக் என 23+ வகைகளில் சரியானதை தேர்வு செய்யவும்.'
            : 'Select from 23+ skill types: Painter, Carpenter, Electrician, Mechanic, etc.'
      },
      {
        'icon': Icons.phone_outlined,
        'color': Colors.indigo.shade600,
        'title': isTamil ? '4. தொலைபேசி & அனுபவம்' : '4. Phone & Experience',
        'desc': isTamil
            ? '10-இலக்க மொபைல் எண் உள்ளிடவும். அனுபவ வருடங்களும் குறிப்பிட்டால் மேலும் நம்பகமாக இருக்கும்.'
            : 'Enter 10-digit mobile number. Adding years of experience builds more trust.'
      },
      {
        'icon': Icons.location_on_outlined,
        'color': Colors.red.shade600,
        'title': isTamil ? '5. இடம்' : '5. Location',
        'desc': isTamil
            ? 'தொழிலாளர் எங்கு பணி செய்கிறார் என்ற இடத்தை உள்ளிடவும். GPS பொத்தான் அழுத்தி தானாக கண்டுபிடிக்கலாம்.'
            : 'Enter where the worker is available. Tap GPS to auto-detect current location.'
      },
      {
        'icon': Icons.description_outlined,
        'color': Colors.purple.shade600,
        'title': isTamil ? '6. விவரம்' : '6. Description',
        'desc': isTamil
            ? 'தொழிலாளரின் திறன்கள், வேலை முடித்த திட்டங்கள் பற்றி எழுதவும். குரல் பொத்தான் உதவும்.'
            : 'Describe the worker\'s skills and past projects. Use the mic button to speak.'
      },
      {
        'icon': Icons.check_circle_outline,
        'color': _labourBlue,
        'title': isTamil ? '7. சமர்ப்பிக்கவும்' : '7. Submit Listing',
        'desc': isTamil
            ? '"பதிவு சமர்ப்பிக்கவும்" அழுத்தவும். உடனே பட்டியலில் தெரியும், வாடிக்கையாளர்கள் நேரடியாக அழைப்பார்கள்.'
            : 'Tap "Submit". Your listing goes live immediately and customers call directly.'
      },
    ];
    _showGuideSheet(
        langProvider,
        steps,
        isTamil
            ? 'தொழிலாளர் பதிவிடுவது எப்படி?'
            : 'How to Add a Labour Listing?',
        isTamil
            ? '7 எளிய படிகளில் தொழிலாளரை பட்டியலிடவும்'
            : 'List a worker in 7 easy steps',
        isTamil
            ? 'குறிப்பு: ஒரு நாளில் 3 இலவச பதிவுகள். திறன் வகை சரியாக தேர்வு செய்தால் சரியான வாடிக்கையாளர் கிடைப்பார்.'
            : 'Tip: 3 free posts per day. Choosing the right skill category gets the right customers.');
  }

  void _showGuideSheet(
      LanguageProvider langProvider,
      List<Map<String, dynamic>> steps,
      String title,
      String subtitle,
      String tip) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.85,
        maxChildSize: 0.95,
        minChildSize: 0.5,
        builder: (_, sc) => Container(
          decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
          child: Column(children: [
            Container(
                margin: const EdgeInsets.only(top: 10, bottom: 4),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2))),
            Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                child: Row(children: [
                  Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                          color: _labourBlue.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(10)),
                      child: const Icon(Icons.lightbulb_outline,
                          color: _labourBlue, size: 22)),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(title,
                            style: const TextStyle(
                                fontSize: 18, fontWeight: FontWeight.bold)),
                        Text(subtitle,
                            style: TextStyle(
                                fontSize: 12, color: Colors.grey.shade600)),
                      ])),
                  IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx)),
                ])),
            const Divider(height: 1),
            Expanded(
                child: ListView.separated(
              controller: sc,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              itemCount: steps.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (_, i) {
                final s = steps[i];
                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                      color: (s['color'] as Color).withOpacity(0.05),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: (s['color'] as Color).withOpacity(0.2))),
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                                color: (s['color'] as Color).withOpacity(0.12),
                                borderRadius: BorderRadius.circular(10)),
                            child: Icon(s['icon'] as IconData,
                                color: s['color'] as Color, size: 22)),
                        const SizedBox(width: 12),
                        Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              Text(s['title'] as String,
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: (s['color'] as Color)
                                          .withOpacity(0.9))),
                              const SizedBox(height: 4),
                              Text(s['desc'] as String,
                                  style: TextStyle(
                                      fontSize: 13,
                                      color: Colors.grey.shade700,
                                      height: 1.4)),
                            ])),
                      ]),
                );
              },
            )),
            Container(
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                    color: Colors.amber.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.amber.shade200)),
                child: Row(children: [
                  Icon(Icons.tips_and_updates_outlined,
                      color: Colors.amber.shade700, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Text(tip,
                          style: TextStyle(
                              fontSize: 12,
                              color: Colors.amber.shade900,
                              height: 1.4))),
                ])),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final langProvider = Provider.of<LanguageProvider>(context);

    return Scaffold(
      backgroundColor: Colors.grey[50],
      appBar: AppBar(
        title: Text(
          langProvider.getText('Add Labour', 'தொழிலாளர் சேர்க்க'),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: _labourBlue,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.help_outline),
            tooltip:
                langProvider.getText('How to Post', 'எப்படி பதிவிட வேண்டும்'),
            onPressed: () => _showHelpGuide(langProvider),
          ),
        ],
      ),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Image picker
                _buildImagePicker(langProvider),
                const SizedBox(height: 20),

                // Name
                _buildLabel(
                    langProvider.getText('Worker Name *', 'தொழிலாளர் பெயர் *')),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _nameController,
                  maxLength: 200,
                  keyboardType: TextInputType.text,
                  textInputAction: TextInputAction.next,
                  decoration: _inputDecoration(
                    langProvider.getText(
                        'e.g., Raju Kumar', 'எ.கா., ராஜு குமார்'),
                  ).copyWith(
                      suffixIcon:
                          VoiceInputButton(controller: _nameController)),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return langProvider.getText(
                          'Worker name is required', 'தொழிலாளர் பெயர் தேவை');
                    }
                    if (value.trim().length < 3) {
                      return langProvider.getText(
                          'Must be at least 3 characters',
                          'குறைந்தது 3 எழுத்துகள் தேவை');
                    }
                    if (value.trim().split(RegExp(r'\s+')).length > 3) {
                      return langProvider.getText('Name max 3 words',
                          '\u0BAA\u0BC6\u0BAF\u0BB0\u0BCD \u0B85\u0BA4\u0BBF\u0B95\u0BAA\u0B9F\u0BCD\u0B9A\u0BAE\u0BCD 3 \u0BB5\u0BBE\u0BB0\u0BCD\u0BA4\u0BCD\u0BA4\u0BC8\u0B95\u0BB3\u0BCD');
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),

                // Category
                _buildLabel(langProvider.getText('Category *', 'வகை *')),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  value: _selectedCategory,
                  decoration: _inputDecoration(
                    langProvider.getText(
                        'Select category', 'வகையைத் தேர்ந்தெடுக்கவும்'),
                  ),
                  items: _categories.entries.map((entry) {
                    return DropdownMenuItem(
                      value: entry.key,
                      child: Text(langProvider.getText(entry.value,
                          _categoryTamil[entry.key] ?? entry.value)),
                    );
                  }).toList(),
                  onChanged: (value) {
                    setState(() {
                      _selectedCategory = value ?? 'GENERAL_LABOUR';
                    });
                  },
                ),
                const SizedBox(height: 12),

                // Free-text trade for anything the list above doesn't cover
                if (_selectedCategory == 'OTHER') ...[
                  _buildLabel(langProvider.getText('Your skill / trade *', 'உங்கள் தொழில் *')),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _customCategoryController,
                    maxLength: 100,
                    textCapitalization: TextCapitalization.words,
                    decoration: _inputDecoration(
                      langProvider.getText('e.g., Borewell operator, Sweet master',
                          'எ.கா., போர்வெல் ஆபரேட்டர், ஸ்வீட் மாஸ்டர்'),
                    ).copyWith(suffixIcon: VoiceInputButton(controller: _customCategoryController)),
                    validator: (value) {
                      if (_selectedCategory == 'OTHER' && (value == null || value.trim().length < 2)) {
                        return langProvider.getText('Please type your skill', 'உங்கள் தொழிலை எழுதுங்கள்');
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                ],

                // Rate / cost — per day, per hour, or both
                _buildLabel(langProvider.getText('Charges (per day / per hour)', 'கூலி (நாள் / மணி)')),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _ratePerDayController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                        decoration: _inputDecoration(langProvider.getText('Per day', 'ஒரு நாளுக்கு')).copyWith(
                          prefixText: '₹ ',
                          suffixText: langProvider.getText('/day', '/நாள்'),
                        ),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) return null;
                          final d = double.tryParse(v.trim());
                          return (d == null || d <= 0) ? langProvider.getText('Enter a valid amount', 'சரியான தொகை') : null;
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _ratePerHourController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                        decoration: _inputDecoration(langProvider.getText('Per hour', 'ஒரு மணிக்கு')).copyWith(
                          prefixText: '₹ ',
                          suffixText: langProvider.getText('/hr', '/மணி'),
                        ),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) return null;
                          final d = double.tryParse(v.trim());
                          return (d == null || d <= 0) ? langProvider.getText('Enter a valid amount', 'சரியான தொகை') : null;
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _rateController,
                  maxLength: 100,
                  keyboardType: TextInputType.text,
                  decoration: _inputDecoration(
                    langProvider.getText('Other (e.g., Negotiable, ₹2000 per job, food included)',
                        'மற்றவை (எ.கா., பேசி முடிவு, வேலைக்கு ₹2000)'),
                  ).copyWith(prefixIcon: const Icon(Icons.notes, size: 18)),
                ),
                const SizedBox(height: 12),

                // Phone (auto-filled, read-only)
                _buildLabel(
                    langProvider.getText('Phone Number *', 'தொலைபேசி எண் *')),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(10),
                  ],
                  decoration: _inputDecoration(
                    langProvider.getText(
                        FormValidators.mobileExample, 'எ.கா., 9876543210'),
                  ).copyWith(
                    prefixIcon:
                        const Icon(Icons.phone, size: 20, color: _labourBlue),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return langProvider.getText(
                          'Phone number is required', 'தொலைபேசி எண் தேவை');
                    }
                    if (value.trim().length != 10) {
                      return langProvider.getText(
                          'Enter valid 10-digit mobile number',
                          'சரியான 10 இலக்க மொபைல் எண்ணை உள்ளிடவும்');
                    }
                    if (!FormValidators.isValidIndianMobile(value)) {
                      return langProvider.getText(
                          'Must start with 6, 7, 8 or 9',
                          '6, 7, 8 அல்லது 9 இல் தொடங்க வேண்டும்');
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),

                // Experience
                _buildLabel(langProvider.getText('Experience', 'அனுபவம்')),
                const SizedBox(height: 6),
                // Number only — the app adds "years" wherever it is shown, so
                // "27", "27 years" and "27 yrs" can't drift apart between posts.
                TextFormField(
                  controller: _experienceController,
                  maxLength: 2,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: _inputDecoration(
                    langProvider.getText('e.g., 5', 'எ.கா., 5'),
                  ).copyWith(
                    suffixText: langProvider.getText('years', 'ஆண்டுகள்'),
                    counterText: '',
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return null;
                    final n = int.tryParse(v.trim());
                    if (n == null || n > 70) {
                      return langProvider.getText('Enter years as a number (0-70)', 'ஆண்டுகளை எண்ணாக உள்ளிடவும் (0-70)');
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),

                // Location
                _buildLabel(langProvider.getText('Location *', 'இடம் *')),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: LocationAutocompleteField(
                        controller: _locationController,
                        hintText: 'e.g., Your Village, District',
                        accentColor: _labourBlue,
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return langProvider.getText(
                                'Location is required', 'இடம் தேவை');
                          }
                          if (value.trim().length < 3) {
                            return langProvider.getText(
                                'Enter a valid location',
                                'சரியான இடத்தை உள்ளிடவும்');
                          }
                          return null;
                        },
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.my_location, color: _labourBlue),
                      onPressed: _getLocation,
                      tooltip: 'Use current location',
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Description
                _buildLabel(langProvider.getText('Description *', 'விவரம் *')),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _descriptionController,
                  maxLength: 1000,
                  minLines: 3,
                  maxLines: null,
                  keyboardType: TextInputType.multiline,
                  decoration: _inputDecoration(
                    langProvider.getText(
                        'Additional details about the worker...',
                        'தொழிலாளரைப் பற்றிய கூடுதல் விவரங்கள்...'),
                  ).copyWith(
                    suffixIcon:
                        VoiceInputButton(controller: _descriptionController),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return langProvider.getText(
                          'Description is required', 'விவரம் தேவை');
                    }
                    if (value.trim().length < 10) {
                      return langProvider.getText(
                          'Description must be at least 10 characters',
                          'விவரம் குறைந்தது 10 எழுத்துகள் இருக்க வேண்டும்');
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 24),

                // Banner toggle \u2014 admin can hide this field from Post Limits > Banner Pricing
                if (PostConfigService.instance.bannerEnabled) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _wantsBanner ? Colors.amber.shade50 : Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _wantsBanner
                            ? Colors.amber.shade400
                            : Colors.grey.shade300,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.star,
                          color: _wantsBanner
                              ? Colors.amber.shade700
                              : Colors.grey.shade400,
                          size: 24,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                langProvider.getText('Feature as Banner',
                                    '\u0BAA\u0BC7\u0BA9\u0BB0\u0BBE\u0B95 \u0B95\u0BBE\u0B9F\u0BCD\u0B9F\u0BC1'),
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                  color: _wantsBanner
                                      ? Colors.amber.shade900
                                      : Colors.black87,
                                ),
                              ),
                              Text(
                                langProvider.getText(
                                  'Show at top of listings (paid)',
                                  '\u0BAA\u0B9F\u0BCD\u0B9F\u0BBF\u0BAF\u0BB2\u0BCD\u0B95\u0BB3\u0BBF\u0BA9\u0BCD \u0BAE\u0BC7\u0BB2\u0BC7 \u0B95\u0BBE\u0B9F\u0BCD\u0B9F\u0BC1 (\u0B95\u0B9F\u0BCD\u0B9F\u0BA3\u0BAE\u0BCD)',
                                ),
                                style: TextStyle(
                                    fontSize: 12, color: Colors.grey.shade600),
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          value: _wantsBanner,
                          activeColor: Colors.amber.shade700,
                          onChanged: (val) => setState(() => _wantsBanner = val),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Submit button
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: _isSubmitting ? null : _submitPost,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _labourBlue,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      disabledBackgroundColor: Colors.grey[400],
                    ),
                    child: _isSubmitting
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : Text(
                            langProvider.getText(
                                'Submit Listing', 'பதிவு சமர்ப்பிக்கவும்'),
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                  ),
                ),
                const SizedBox(height: 30),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLabel(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: VillageTheme.primaryText,
      ),
    );
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: Colors.grey[300]!),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: Colors.grey[300]!),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: _labourBlue, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    );
  }

  Widget _buildImagePicker(LanguageProvider langProvider) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _buildLabel(langProvider.getText(
                'Photos (optional)', 'புகைப்படங்கள் (விரும்பினால்)')),
            const SizedBox(width: 8),
            Text(
              '${_selectedImages.length}/$_maxImages',
              style: TextStyle(
                fontSize: 13,
                color: _selectedImages.length >= _maxImages
                    ? Colors.orange
                    : Colors.grey[500],
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 120,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              ..._selectedImages.asMap().entries.map((entry) {
                final index = entry.key;
                final image = entry.value;
                return Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.file(
                          image,
                          width: 120,
                          height: 120,
                          fit: BoxFit.cover,
                        ),
                      ),
                      Positioned(
                        top: 4,
                        right: 4,
                        child: GestureDetector(
                          onTap: () {
                            setState(() {
                              _selectedImages.removeAt(index);
                            });
                          },
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: const BoxDecoration(
                              color: Colors.red,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.close,
                                color: Colors.white, size: 16),
                          ),
                        ),
                      ),
                      if (_selectedImages.length > 1)
                        Positioned(
                          bottom: 4,
                          left: 4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${index + 1}',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              }),
              if (_selectedImages.length < _maxImages)
                GestureDetector(
                  onTap: _showImageSourceDialog,
                  child: Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: Colors.grey[300]!, style: BorderStyle.solid),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.add_a_photo_outlined,
                            size: 32, color: Colors.grey[400]),
                        const SizedBox(height: 6),
                        Text(
                          langProvider.getText('Add Photo', 'புகைப்படம்'),
                          style:
                              TextStyle(color: Colors.grey[500], fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
