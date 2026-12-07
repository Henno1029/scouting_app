import 'package:flutter/material.dart';

import '../services/cloud/troop_cloud.dart';
import '../theme/app_theme.dart';

/// What [RelationPicker] has chosen so far.
typedef RelationChoice = ({MemberRelation? relation, List<String> scouts});

/// Chooses whether a member is a parent (and of which Scouts), a Scout (and
/// which one) or an adult leader.
class RelationPicker extends StatefulWidget {
  const RelationPicker({
    super.key,
    required this.scouts,
    required this.onChanged,
    this.relation,
    this.chosen = const [],
  });

  /// Every Scout in the troop, by name.
  final List<String> scouts;
  final MemberRelation? relation;
  final List<String> chosen;
  final ValueChanged<RelationChoice> onChanged;

  /// Whether [choice] says enough to save: who they are, and for parents
  /// and Scouts, which Scout.
  static bool complete(RelationChoice choice) => switch (choice.relation) {
    null => false,
    MemberRelation.leader => true,
    MemberRelation.scout => choice.scouts.length == 1,
    MemberRelation.parent =>
      choice.scouts.isNotEmpty && choice.scouts.length <= maxLinkedScouts,
  };

  @override
  State<RelationPicker> createState() => _RelationPickerState();
}

class _RelationPickerState extends State<RelationPicker> {
  late MemberRelation? _relation = widget.relation;
  late List<String> _chosen = [...widget.chosen];
  String _search = '';

  void _changed() =>
      widget.onChanged((relation: _relation, scouts: List.of(_chosen)));

  void _pickRelation(MemberRelation relation) {
    setState(() {
      if (relation == MemberRelation.scout && _chosen.length > 1) {
        _chosen = [_chosen.first];
      }
      if (relation == MemberRelation.leader) _chosen = [];
      _relation = relation;
    });
    _changed();
  }

  void _toggle(String scout) {
    setState(() {
      if (_relation == MemberRelation.scout) {
        _chosen = [scout];
      } else if (_chosen.contains(scout)) {
        _chosen.remove(scout);
      } else if (_chosen.length < maxLinkedScouts) {
        _chosen.add(scout);
      }
    });
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    final relation = _relation;
    final shown = [
      for (final scout in widget.scouts)
        if (_search.isEmpty ||
            scout.toLowerCase().contains(_search.toLowerCase()))
          scout,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SegmentedButton<MemberRelation>(
          emptySelectionAllowed: true,
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
              value: MemberRelation.parent,
              icon: Icon(Icons.family_restroom),
              label: Text('Parent'),
            ),
            ButtonSegment(
              value: MemberRelation.scout,
              icon: Icon(Icons.hiking),
              label: Text('Scout'),
            ),
            ButtonSegment(
              value: MemberRelation.leader,
              icon: Icon(Icons.badge_outlined),
              label: Text('Leader'),
            ),
          ],
          selected: {?relation},
          onSelectionChanged: (picked) {
            if (picked.isNotEmpty) _pickRelation(picked.first);
          },
        ),
        if (relation == MemberRelation.parent ||
            relation == MemberRelation.scout) ...[
          const SizedBox(height: 12),
          Text(
            relation == MemberRelation.parent
                ? 'Which Scouts are yours? Pick every one in the troop.'
                : 'Which Scout are you?',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          if (widget.scouts.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                "The troop hasn't added any Scouts yet. Ask a leader to add "
                'them, then come back.',
                style: TextStyle(color: AppTheme.scoutingRed),
              ),
            )
          else ...[
            if (widget.scouts.length > 8)
              TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search names',
                ),
                onChanged: (text) => setState(() => _search = text.trim()),
              ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: Material(
                type: MaterialType.transparency,
                child: RadioGroup<String>(
                  groupValue: _chosen.firstOrNull,
                  onChanged: (scout) {
                    if (scout != null) _toggle(scout);
                  },
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final scout in shown)
                        relation == MemberRelation.scout
                            ? RadioListTile<String>(
                                dense: true,
                                value: scout,
                                title: Text(scout),
                              )
                            : CheckboxListTile(
                                dense: true,
                                value: _chosen.contains(scout),
                                title: Text(scout),
                                onChanged: (_) => _toggle(scout),
                              ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
        if (relation == MemberRelation.leader)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text(
              'An Admin will set what you can do, such as making you an '
              'Editor.',
              style: TextStyle(color: AppTheme.scoutingWarmGray),
            ),
          ),
      ],
    );
  }
}
