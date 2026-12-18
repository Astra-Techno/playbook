import 'package:flutter/material.dart';
import '../app_loader.dart';
import '../app_feedback.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'dart:io';
import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../providers/auth_provider.dart';
import '../forms/app_sheet.dart';
import '../forms/app_text_field.dart';
import '../forms/form_gap.dart';

class ProfileEditSheet extends StatefulWidget {
  const ProfileEditSheet({super.key});

  static Future<bool?> show(BuildContext context) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const ProfileEditSheet(),
    );
  }

  @override
  State<ProfileEditSheet> createState() => _ProfileEditSheetState();
}

class _ProfileEditSheetState extends State<ProfileEditSheet> {
  final _nameController = TextEditingController();
  final _bioController = TextEditingController();
  String? _skillLevel;
  String? _nameError;
  bool _saving = false;

  static const _skillLevels = ['beginner', 'intermediate', 'advanced', 'pro'];

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    _nameController.text = auth.userName;
    // The server stores the bio HTML-escaped; editing the raw text would escape it again on save.
    _bioController.text = plainText(auth.userBio);
    _skillLevel = auth.skillLevel;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    final picker = ImagePicker();
    final file = await picker.pickImage(source: ImageSource.gallery, maxWidth: 600);
    if (file == null) return;

    try {
      final auth = context.read<AuthProvider>();
      final res = await Api().uploadFile('/upload', File(file.path));
      final url = res.data['url'] ?? res.data['file_url'];
      if (url != null) {
        // The upload only stores the file; the profile keeps the photo once it is saved here.
        await Api().put('/auth/profile', data: {'avatar_url': url});
        await auth.updateAvatar(url);
      }
    } catch (error) {
      if (mounted) context.toastError(Api.failureMessage(error, fallback: 'Photo not saved. Try again.'));
    }
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      // Saving used to do nothing at all here, with no hint why.
      setState(() => _nameError = 'Enter your name');
      return;
    }

    setState(() => _saving = true);
    try {
      final auth = context.read<AuthProvider>();
      await Api().put('/auth/profile', data: {
        'user_id': auth.userId,
        'name': name,
        'bio': _bioController.text.trim(),
        'skill_level': _skillLevel,
      });
      await auth.refreshUser();
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      context.toastError(Api.failureMessage(error, fallback: 'Profile not saved. Try again.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final brand = context.brand;

    return AppSheetScaffold(
      child: FormGap(
        children: [
          Text('Edit profile', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: brand.ink)),
          Center(
            child: GestureDetector(
              onTap: _pickAvatar,
              child: Stack(
                children: [
                  CircleAvatar(
                    radius: 40,
                    backgroundColor: AppColors.surface,
                    backgroundImage: auth.avatarUrl != null ? NetworkImage(auth.avatarUrl!) : null,
                    child: auth.avatarUrl == null
                        ? Text(
                            auth.userName.isNotEmpty ? auth.userName[0].toUpperCase() : '?',
                            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: brand.primary),
                          )
                        : null,
                  ),
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: brand.primary,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                      child: const Icon(Icons.camera_alt_rounded, size: 14, color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
          ),
          AppTextField(
            controller: _nameController,
            label: 'Name',
            errorText: _nameError,
            onChanged: (_) {
              if (_nameError != null) setState(() => _nameError = null);
            },
          ),
          AppTextField(
            controller: _bioController,
            label: 'Bio (optional)',
            maxLines: 2,
          ),
          DropdownButtonFormField<String>(
            borderRadius: BorderRadius.circular(AppRadius.md),
            value: _skillLevel,
            decoration: const InputDecoration(labelText: 'Skill level'),
            items: _skillLevels
                .map((s) => DropdownMenuItem(
                      value: s,
                      child: Text(s[0].toUpperCase() + s.substring(1)),
                    ))
                .toList(),
            onChanged: (v) => setState(() => _skillLevel = v),
          ),
          SizedBox(
            height: 52,
            child: ElevatedButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const AppSpinner(color: Colors.white)
                  : const Text('Save changes', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ),
          ),
        ],
      ),
    );
  }
}
