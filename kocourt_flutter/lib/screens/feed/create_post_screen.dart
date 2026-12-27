import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:dio/dio.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../../core/lang.dart';

class CreatePostScreen extends StatefulWidget {
  const CreatePostScreen({super.key, this.initialText, this.courtId, this.bookingId});

  /// Game recap from the pass: prefilled text plus the venue and booking it is about.
  final String? initialText;
  final Object? courtId;
  final Object? bookingId;

  @override
  State<CreatePostScreen> createState() => _CreatePostScreenState();
}

class _CreatePostScreenState extends State<CreatePostScreen> {
  final _contentCtrl = TextEditingController();
  String? _imageUrl;
  bool _posting = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialText != null) _contentCtrl.text = widget.initialText!;
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final file = await picker.pickImage(source: ImageSource.gallery, maxWidth: 1200);
    if (file == null) return;
    try {
      final formData = FormData.fromMap({'image': await MultipartFile.fromFile(file.path)});
      final res = await Api().dio.post('${Api.baseUrl}/upload', data: formData);
      if (mounted) setState(() => _imageUrl = res.data['url']);
    } catch (error) {
      if (mounted) context.toastError(Api.failureMessage(error, fallback: tr('Photo could not be added.')));
    }
  }

  Future<void> _post() async {
    final text = _contentCtrl.text.trim();
    final photo = _imageUrl?.trim() ?? '';
    if (text.isEmpty && photo.isEmpty) return;
    setState(() => _posting = true);
    final auth = context.read<AuthProvider>();
    try {
      final res = await Api().post('/posts', data: {
        'user_id': auth.userId,
        'content': text,
        if (photo.isNotEmpty) 'images': [photo],
        if (photo.isNotEmpty) 'image_url': photo,
        if (widget.courtId != null) 'court_id': widget.courtId,
        if (widget.bookingId != null) 'booking_id': widget.bookingId,
      });
      if (!mounted) return;
      final data = res.data;
      Navigator.pop(context, data is Map ? Map<String, dynamic>.from(data) : true);
    } catch (error) {
      if (mounted) context.toastError(Api.failureMessage(error, fallback: tr('Failed to post')));
    }
    if (mounted) setState(() => _posting = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(tr('New Post'), style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          TextButton(
            onPressed: _posting ? null : _post,
            child: _posting
                ? const AppSpinner(size: 18)
                : Text(tr('Post'), style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.playerPrimary)),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            TextField(
              controller: _contentCtrl,
              maxLines: 6,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: "What's on your mind?",
                filled: false,
                border: InputBorder.none,
              ),
              style: const TextStyle(fontSize: 16),
            ),
            if (_imageUrl != null) ...[
              const SizedBox(height: 16),
              Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.network(_imageUrl!, height: 200, width: double.infinity, fit: BoxFit.cover),
                  ),
                  Positioned(
                    top: 8, right: 8,
                    child: GestureDetector(
                      onTap: () => setState(() => _imageUrl = null),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                        child: const Icon(Icons.close, size: 16, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            const Divider(),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(AppIcons.camera, color: AppColors.textSecondary),
              title: Text(tr('Add Photo'), style: TextStyle(fontWeight: FontWeight.w600)),
              onTap: _pickImage,
            ),
          ],
        ),
      ),
    );
  }
}
