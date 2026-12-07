import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/api/api_client.dart';
import '../../../core/constants/colors.dart';

/// Bottom sheet for a post owner: who viewed this post, and who tapped Call.
/// The server only returns people for posts the logged-in user owns.
Future<void> showPostViewersSheet(
  BuildContext context, {
  required String postType,
  required dynamic postId,
  required String postTitle,
}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _PostViewersSheet(postType: postType, postId: postId, postTitle: postTitle),
  );
}

class _PostViewersSheet extends StatefulWidget {
  final String postType;
  final dynamic postId;
  final String postTitle;

  const _PostViewersSheet({required this.postType, required this.postId, required this.postTitle});

  @override
  State<_PostViewersSheet> createState() => _PostViewersSheetState();
}

class _PostViewersSheetState extends State<_PostViewersSheet> {
  bool _loading = true;
  bool _failed = false;
  int _viewers = 0;
  int _callers = 0;
  List<Map<String, dynamic>> _people = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final response = await ApiClient.get('/contact-views/my-post/${widget.postType}/${widget.postId}');
      final body = response.data;
      final data = body is Map ? body['data'] : null;
      if (response.statusCode != 200 || data is! Map) throw Exception('Unexpected response');
      final people = (data['people'] as List? ?? [])
          .whereType<Map>()
          .map((p) => Map<String, dynamic>.from(p))
          .toList();
      if (!mounted) return;
      setState(() {
        _people = people;
        _viewers = int.tryParse('${data['viewers']}') ?? people.length;
        _callers = int.tryParse('${data['callers']}') ?? 0;
        _loading = false;
      });
    } catch (e) {
      debugPrint('Error loading post viewers: $e');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _call(String phone) async {
    final clean = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (clean.isEmpty) return;
    try {
      await launchUrl(Uri.parse('tel:$clean'), mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open the dialer')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.75),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(2)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Who viewed this post', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 2),
                  Text(
                    widget.postTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: Colors.grey[600]),
                  ),
                  if (!_loading && !_failed) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        _countTile(Icons.visibility_outlined, '$_viewers', 'Viewed', AppColors.primary),
                        const SizedBox(width: 10),
                        _countTile(Icons.call_outlined, '$_callers', 'Called', Colors.green),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const Divider(height: 20),
            Flexible(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _countTile(IconData icon, String count, String label, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 8),
            Text(count, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: color)),
            const SizedBox(width: 6),
            Text(label, style: TextStyle(fontSize: 13, color: color)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(40),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_failed) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Could not load viewers', style: TextStyle(color: Colors.grey[600])),
            TextButton(onPressed: _load, child: const Text('Try again')),
          ],
        ),
      );
    }
    if (_people.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.visibility_off_outlined, size: 44, color: Colors.grey[300]),
            const SizedBox(height: 10),
            Text('No one has viewed this post yet', style: TextStyle(color: Colors.grey[600])),
          ],
        ),
      );
    }
    return ListView.separated(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 12),
      itemCount: _people.length,
      separatorBuilder: (_, __) => const Divider(height: 1, indent: 68),
      itemBuilder: (_, i) => _buildPerson(_people[i]),
    );
  }

  Widget _buildPerson(Map<String, dynamic> person) {
    final rawName = (person['viewerName'] ?? '').toString().trim();
    final name = rawName.isEmpty ? 'NammaOoru user' : rawName;
    final called = person['called'] == true;
    final phone = (person['viewerPhone'] ?? '').toString().trim();
    final when = _formatWhen(person['lastViewedAt']?.toString());

    return ListTile(
      leading: CircleAvatar(
        backgroundColor: (called ? Colors.green : AppColors.primary).withOpacity(0.12),
        child: Text(
          name.characters.first.toUpperCase(),
          style: TextStyle(fontWeight: FontWeight.bold, color: called ? Colors.green : AppColors.primary),
        ),
      ),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(
        [
          called ? 'Called you' : 'Viewed',
          if (when.isNotEmpty) when,
          if (called && phone.isNotEmpty) phone,
        ].join(' · '),
        style: TextStyle(fontSize: 12, color: Colors.grey[600]),
      ),
      trailing: called && phone.isNotEmpty
          ? IconButton(
              icon: const Icon(Icons.call, color: Colors.green),
              tooltip: 'Call back',
              onPressed: () => _call(phone),
            )
          : null,
    );
  }

  /// Server times are IST wall-clock without an offset; show them as sent.
  String _formatWhen(String? iso) {
    if (iso == null || iso.isEmpty) return '';
    try {
      final dt = DateTime.parse(iso);
      final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
      final minute = dt.minute.toString().padLeft(2, '0');
      return '${dt.day}/${dt.month}/${dt.year} $hour:$minute ${dt.hour < 12 ? 'AM' : 'PM'}';
    } catch (_) {
      return '';
    }
  }
}
