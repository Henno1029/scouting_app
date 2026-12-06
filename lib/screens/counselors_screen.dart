import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/counselor_service.dart';
import '../services/permission_service.dart';
import '../theme/app_theme.dart';
import '../widgets/logo_title.dart';

/// The troop's merit badge counselors and the badges each one counsels.
class CounselorsScreen extends StatefulWidget {
  const CounselorsScreen({super.key});

  @override
  State<CounselorsScreen> createState() => _CounselorsScreenState();
}

class _CounselorsScreenState extends State<CounselorsScreen> {
  List<Counselor> _counselors = [];
  bool _loading = true;
  String _search = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final counselors = await CounselorService.load();
    if (!mounted) return;
    setState(() {
      _counselors = counselors;
      _loading = false;
    });
  }

  Future<void> _edit([Counselor? counselor]) async {
    final saved = await showDialog<Counselor>(
      context: context,
      builder: (_) => CounselorDialog(counselor: counselor),
    );
    if (saved == null) return;
    await CounselorService.put(saved);
    await _load();
  }

  Future<void> _remove(Counselor counselor) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${counselor.name}?'),
        content: const Text('They come off the counselor list.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await CounselorService.remove(counselor.id);
    await _load();
  }

  List<Counselor> get _shown {
    final query = _search.trim().toLowerCase();
    if (query.isEmpty) return _counselors;
    return _counselors
        .where(
          (counselor) =>
              counselor.name.toLowerCase().contains(query) ||
              counselor.badges.any(
                (badge) => badge.toLowerCase().contains(query),
              ),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = PermissionService.state.value.canEdit;
    return Scaffold(
      appBar: AppBar(title: const LogoTitle('Merit Badge Counselors')),
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              onPressed: _edit,
              icon: const Icon(Icons.person_add_alt),
              label: const Text('Add counselor'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 88),
              children: [
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Find a counselor or a badge',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (value) => setState(() => _search = value),
                  ),
                ),
                if (_counselors.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No counselors yet. Add the adults who counsel merit '
                      'badges, and the Merit Badge Planner will show who to '
                      'ask for each badge.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                for (final counselor in _shown) _card(counselor, canEdit),
              ],
            ),
    );
  }

  Widget _card(Counselor counselor, bool canEdit) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    counselor.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.scoutingDarkBlue,
                    ),
                  ),
                ),
                if (counselor.phone.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.phone_outlined),
                    tooltip: 'Call ${counselor.phone}',
                    onPressed: () => launchUrl(
                      Uri(
                        scheme: 'tel',
                        path: counselor.phone.replaceAll(
                          RegExp(r'[^0-9+]'),
                          '',
                        ),
                      ),
                    ),
                  ),
                if (counselor.email.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.email_outlined),
                    tooltip: 'Email ${counselor.email}',
                    onPressed: () =>
                        launchUrl(Uri(scheme: 'mailto', path: counselor.email)),
                  ),
                if (canEdit) ...[
                  IconButton(
                    icon: const Icon(Icons.edit_outlined),
                    tooltip: 'Edit ${counselor.name}',
                    onPressed: () => _edit(counselor),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Remove ${counselor.name}',
                    onPressed: () => _remove(counselor),
                  ),
                ],
              ],
            ),
            if (counselor.badges.isEmpty)
              const Text(
                'No badges listed yet',
                style: TextStyle(color: AppTheme.scoutingWarmGray),
              )
            else
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final badge in counselor.badges)
                    Chip(
                      label: Text(badge),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Adds or edits one counselor.
class CounselorDialog extends StatefulWidget {
  const CounselorDialog({super.key, this.counselor});

  final Counselor? counselor;

  @override
  State<CounselorDialog> createState() => _CounselorDialogState();
}

class _CounselorDialogState extends State<CounselorDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.counselor?.name,
  );
  late final TextEditingController _phone = TextEditingController(
    text: widget.counselor?.phone,
  );
  late final TextEditingController _email = TextEditingController(
    text: widget.counselor?.email,
  );
  late final TextEditingController _badges = TextEditingController(
    text: widget.counselor?.badges.join('\n'),
  );

  @override
  void dispose() {
    for (final controller in [_name, _phone, _email, _badges]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(
      context,
      Counselor(
        id:
            widget.counselor?.id ??
            DateTime.now().microsecondsSinceEpoch.toString(),
        name: name,
        phone: _phone.text.trim(),
        email: _email.text.trim(),
        badges: CounselorService.parseBadges(_badges.text),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.counselor == null ? 'Add counselor' : 'Edit counselor',
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Name'),
                onChanged: (_) => setState(() {}),
              ),
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone'),
              ),
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _badges,
                minLines: 3,
                maxLines: 8,
                decoration: const InputDecoration(
                  labelText: 'Merit badges they counsel',
                  hintText: 'One per line or separated by commas',
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _name.text.trim().isEmpty ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
