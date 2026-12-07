import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/utils/image_compressor.dart';
import '../../../core/utils/image_url_helper.dart';

/// One tile in the editor: a photo the post already has (stored as the
/// relative URL the backend returned) or a freshly picked local file.
class PostImageSlot {
  final String? existingUrl;
  final File? newFile;

  const PostImageSlot.existing(String url)
      : existingUrl = url,
        newFile = null;

  const PostImageSlot.local(File file)
      : existingUrl = null,
        newFile = file;

  bool get isNew => newFile != null;
}

/// Holds the ordered photo list while an edit sheet is open. The first slot is
/// the cover (primary) photo. Read [hasChanges], [keepImageUrls] and
/// [newImagePaths] on save; the backend's `PUT .../images` endpoint accepts
/// exactly that shape (`NEW:<i>` tokens stand for `newImagePaths[i]`).
class PostImagesController extends ChangeNotifier {
  final List<String> _original;
  final List<PostImageSlot> slots;

  PostImagesController.fromPost(Map<String, dynamic> post)
      : _original = parsePostImageUrls(post),
        slots = parsePostImageUrls(post)
            .map((u) => PostImageSlot.existing(u))
            .toList();

  /// Posts return either `imageUrls` (comma-separated, multi-photo modules) or a
  /// single `imageUrl` (marketplace). Real-estate also keeps a parsed `images` list.
  static List<String> parsePostImageUrls(Map<String, dynamic> post) {
    final raw = post['imageUrls'] ?? post['imageUrl'] ?? post['images'] ?? '';
    if (raw is List) {
      return raw
          .map((e) => e.toString().trim())
          .where((s) => s.isNotEmpty)
          .toList();
    }
    return raw
        .toString()
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  bool get isEmpty => slots.isEmpty;
  int get length => slots.length;

  bool get hasChanges {
    if (slots.any((s) => s.isNew)) return true;
    if (slots.length != _original.length) return true;
    for (var i = 0; i < slots.length; i++) {
      if (slots[i].existingUrl != _original[i]) return true;
    }
    return false;
  }

  /// Final order for the backend. New files are referenced by position in
  /// [newImagePaths] so a brand-new photo can be made the cover.
  List<String> get keepImageUrls {
    var newIdx = 0;
    return slots
        .map((s) => s.isNew ? 'NEW:${newIdx++}' : s.existingUrl!)
        .toList();
  }

  List<String> get newImagePaths =>
      slots.where((s) => s.isNew).map((s) => s.newFile!.path).toList();

  /// Single-photo modules: the one local file to upload, if any.
  String? get singleNewImagePath =>
      slots.isNotEmpty && slots.first.isNew ? slots.first.newFile!.path : null;

  /// Single-photo modules: true when the user removed the existing photo and
  /// did not pick a replacement.
  bool get singleImageRemoved => _original.isNotEmpty && slots.isEmpty;

  void add(File file) {
    slots.add(PostImageSlot.local(file));
    notifyListeners();
  }

  void replaceAll(File file) {
    slots
      ..clear()
      ..add(PostImageSlot.local(file));
    notifyListeners();
  }

  void removeAt(int index) {
    slots.removeAt(index);
    notifyListeners();
  }

  void makePrimary(int index) {
    if (index <= 0 || index >= slots.length) return;
    final slot = slots.removeAt(index);
    slots.insert(0, slot);
    notifyListeners();
  }
}

/// Photo section for the "Edit Post" sheets. Shows every existing photo with the
/// cover clearly marked, lets the owner remove, re-order (make cover) and add
/// photos, and shows a big "Upload photo" tile when the post has none.
class PostImagesEditor extends StatefulWidget {
  final PostImagesController controller;
  final int maxImages;
  final Color accentColor;

  const PostImagesEditor({
    super.key,
    required this.controller,
    this.maxImages = 3,
    this.accentColor = Colors.green,
  });

  @override
  State<PostImagesEditor> createState() => _PostImagesEditorState();
}

class _PostImagesEditorState extends State<PostImagesEditor> {
  final ImagePicker _picker = ImagePicker();
  bool _picking = false;

  bool get _single => widget.maxImages <= 1;

  int get _remaining =>
      (widget.maxImages - widget.controller.length).clamp(0, widget.maxImages);

  Future<void> _showPickSheet() async {
    if (_picking) return;
    if (!_single && _remaining <= 0) {
      _toast('Maximum ${widget.maxImages} photos allowed');
      return;
    }
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt),
              title: const Text('Take Photo • புகைப்படம் எடுக்க'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('Choose from Gallery • கேலரியிலிருந்து'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    await _pick(source);
  }

  Future<void> _pick(ImageSource source) async {
    setState(() => _picking = true);
    try {
      // No maxWidth/maxHeight/imageQuality here — those force image_picker's
      // own native resize into a cache file that races with reads on some OEM
      // builds. ImageCompressor handles resizing instead (same as create screens).
      final picked = <XFile>[];
      if (source == ImageSource.gallery && !_single && _remaining > 1) {
        picked.addAll(await _picker.pickMultiImage());
      } else {
        final one = await _picker.pickImage(source: source);
        if (one != null) picked.add(one);
      }
      if (picked.isEmpty) return;

      final allowed = _single ? 1 : _remaining;
      if (picked.length > allowed) {
        _toast('Only $allowed more photo${allowed == 1 ? '' : 's'} allowed');
      }

      for (final x in picked.take(allowed)) {
        final compressed = await ImageCompressor.compressXFile(x);
        if (_single) {
          widget.controller.replaceAll(File(compressed.path));
        } else {
          widget.controller.add(File(compressed.path));
        }
      }
    } on ImageTooLargeException catch (e) {
      _toast(e.toString());
    } catch (e) {
      _toast('Could not pick image: $e');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final slots = widget.controller.slots;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.photo_library_outlined,
                    size: 18, color: widget.accentColor),
                const SizedBox(width: 6),
                Text(
                  _single ? 'Photo' : 'Photos',
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 6),
                if (!_single)
                  Text(
                    '${slots.length}/${widget.maxImages}',
                    style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  ),
                const Spacer(),
                if (slots.isNotEmpty && (_single || _remaining > 0))
                  TextButton.icon(
                    onPressed: _picking ? null : _showPickSheet,
                    icon: Icon(_single ? Icons.swap_horiz : Icons.add_a_photo,
                        size: 16),
                    label: Text(_single ? 'Change' : 'Add'),
                    style: TextButton.styleFrom(
                      foregroundColor: widget.accentColor,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 32),
                    ),
                  ),
              ],
            ),
            if (!_single && slots.length > 1)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  'First photo is the cover • முதல் படம் முகப்பு. Tap ☆ to make a photo the cover.',
                  style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                ),
              ),
            if (slots.isEmpty)
              _buildEmptyTile()
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < slots.length; i++) _buildTile(i, slots[i]),
                  if (!_single && _remaining > 0) _buildAddTile(),
                ],
              ),
            if (_picking)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                    SizedBox(width: 8),
                    Text('Preparing photo…',
                        style: TextStyle(fontSize: 12, color: Colors.grey)),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildEmptyTile() {
    return InkWell(
      onTap: _picking ? null : _showPickSheet,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: double.infinity,
        height: 110,
        decoration: BoxDecoration(
          color: widget.accentColor.withOpacity(0.06),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: widget.accentColor.withOpacity(0.5)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.add_a_photo_outlined,
                size: 30, color: widget.accentColor),
            const SizedBox(height: 6),
            Text(
              _single ? 'Upload photo' : 'Upload photos',
              style: TextStyle(
                  fontWeight: FontWeight.w600, color: widget.accentColor),
            ),
            const Text(
              'படம் பதிவேற்று',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAddTile() {
    return InkWell(
      onTap: _picking ? null : _showPickSheet,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 96,
        height: 96,
        decoration: BoxDecoration(
          color: Colors.grey[100],
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.grey.shade400),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.add, color: Colors.grey[700]),
            Text('Add',
                style: TextStyle(fontSize: 11, color: Colors.grey[700])),
          ],
        ),
      ),
    );
  }

  Widget _buildTile(int index, PostImageSlot slot) {
    final isCover = index == 0 && !_single;
    final size = _single ? 140.0 : 96.0;

    final Widget image = slot.isNew
        ? Image.file(slot.newFile!, width: size, height: size, fit: BoxFit.cover)
        : Image.network(
            ImageUrlHelper.getFullImageUrl(slot.existingUrl),
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Container(
              width: size,
              height: size,
              color: Colors.grey[200],
              child: const Icon(Icons.broken_image, color: Colors.grey),
            ),
          );

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Container(
              decoration: isCover
                  ? BoxDecoration(
                      border: Border.all(color: widget.accentColor, width: 2),
                      borderRadius: BorderRadius.circular(8),
                    )
                  : null,
              child: image,
            ),
          ),
          if (isCover)
            Positioned(
              left: 0,
              bottom: 0,
              right: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 3),
                decoration: BoxDecoration(
                  color: widget.accentColor,
                  borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(6)),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.star, size: 12, color: Colors.white),
                    SizedBox(width: 3),
                    Text('Cover',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ),
          if (!isCover && !_single)
            Positioned(
              left: 4,
              bottom: 4,
              child: Tooltip(
                message: 'Make cover',
                child: GestureDetector(
                  onTap: () => widget.controller.makePrimary(index),
                  child: Container(
                    decoration: const BoxDecoration(
                        color: Colors.black54, shape: BoxShape.circle),
                    padding: const EdgeInsets.all(4),
                    child: const Icon(Icons.star_border,
                        color: Colors.white, size: 16),
                  ),
                ),
              ),
            ),
          if (slot.isNew)
            Positioned(
              left: 4,
              top: 4,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: Colors.blue.shade700,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text('NEW',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.bold)),
              ),
            ),
          Positioned(
            right: 4,
            top: 4,
            child: GestureDetector(
              onTap: () => widget.controller.removeAt(index),
              child: Container(
                decoration: const BoxDecoration(
                    color: Colors.red, shape: BoxShape.circle),
                padding: const EdgeInsets.all(4),
                child: const Icon(Icons.close, color: Colors.white, size: 14),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
